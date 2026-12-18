# frozen_string_literal: true

require "json"
require_relative "errors"
require_relative "version"

module MinePractice
  # Serves the Api over JSON lines: one request per line on +input+, one message
  # per line on +output+. See docs/PROTOCOL.md for the message shapes.
  #
  # Each request runs in its own thread, so a slow download doesn't block a quick
  # request sent after it. Writes are serialized so lines never interleave.
  # Diagnostics go to +log+ (stderr), never to +output+.
  class Server
    def initialize(api:, input: $stdin, output: $stdout, log: $stderr)
      @api = api
      @input = input
      @output = output
      @log = log
      @write_lock = Mutex.new
    end

    # Runs until +input+ is closed, then waits for requests still in flight.
    def run
      emit(event: "ready", data: { version: VERSION, protocol: PROTOCOL_VERSION, protocol_minor: PROTOCOL_MINOR })
      workers = []
      @input.each_line do |line|
        next if line.strip.empty?

        workers.select!(&:alive?)
        workers << Thread.new(line) { |l| handle(l) }
      end
      workers.each(&:join)
    end

    # Writes one message as a line of JSON. Public so request contexts can use it.
    def emit(message)
      line = JSON.generate(message)
      @write_lock.synchronize do
        @output.write(line, "\n")
        @output.flush
      end
    end

    private

    # Sends events about one request.
    Context = Data.define(:server, :id) do
      def event(name, **data)
        server.emit(id: id, event: name, data: data)
      end

      def progress(**data) = event("progress", **data)
    end

    def handle(line)
      id = nil
      request = JSON.parse(line)
      raise InvalidRequestError, "a request must be a JSON object" unless request.is_a?(Hash)

      id = request["id"]
      method = request["method"]
      raise InvalidRequestError, "a request needs an \"id\"" if id.nil?
      raise InvalidRequestError, "\"method\" must be a string" unless method.is_a?(String)

      result = @api.call(method, request.fetch("params", {}), Context.new(server: self, id: id))
      emit(id: id, result: result)
    rescue JSON::ParserError => e
      emit(id: nil, error: { code: "parse_error", message: e.message })
    rescue Error => e
      emit(id: id, error: { code: e.code, message: e.message })
    rescue StandardError => e
      @log.puts("#{e.class}: #{e.message}", *e.backtrace)
      emit(id: id, error: { code: "internal_error", message: "#{e.class}: #{e.message}" })
    end
  end
end
