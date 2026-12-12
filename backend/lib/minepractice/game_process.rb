# frozen_string_literal: true

require "fileutils"
require "time"

module MinePractice
  # Runs the game and reports what it logs.
  #
  # The game writes to a log file rather than a pipe, and gets its own process
  # group. That way it keeps running if the launcher closes, and a crash always
  # leaves a log behind. The launcher follows the file as it grows.
  class GameProcess
    POLL_SECONDS = 0.1

    # Runs +argv+ in +cwd+, logging to +log_path+. Calls +on_start+ with the
    # pid, then +on_log+ with each log entry (see Log4jXml). Returns the exit
    # status once the game has quit.
    def self.run(argv, cwd:, log_path:, on_start: ->(_pid) {}, on_log: ->(_entry) {})
      FileUtils.mkdir_p(cwd)
      FileUtils.mkdir_p(File.dirname(log_path))
      group = Gem.win_platform? ? { new_pgroup: true } : { pgroup: true }
      pid = File.open(log_path, "w") do |log|
        Process.spawn(game_environment, *argv, chdir: cwd, in: File::NULL, out: log, err: log, **group)
      end
      waiter = Process.detach(pid)
      on_start.call(pid)

      parser = Log4jXml.new(&on_log)
      follow(log_path, waiter) { |line| parser.feed(line) }
      parser.flush
      waiter.value
    end

    # The AppImage points LD_LIBRARY_PATH at its bundled libraries (GTK and
    # friends) and saves the original value in MINEPRACTICE_ORIG_LD_LIBRARY_PATH.
    # The game must see the original, or it could load our libraries instead of
    # the system's. Empty means it wasn't set.
    def self.game_environment(env = ENV)
      return {} unless env.key?("MINEPRACTICE_ORIG_LD_LIBRARY_PATH")

      original = env["MINEPRACTICE_ORIG_LD_LIBRARY_PATH"]
      { "LD_LIBRARY_PATH" => original.empty? ? nil : original, "MINEPRACTICE_ORIG_LD_LIBRARY_PATH" => nil }
    end

    # Yields each line of +path+ as it is written, until the process is gone
    # and the file has been read to the end.
    def self.follow(path, waiter)
      # Read bytes and decode whole lines: a chunk can end in the middle of a
      # multi-byte character.
      pending = "".b
      File.open(path, "rb") do |file|
        loop do
          alive = waiter.alive?
          chunk = file.read
          if chunk.empty?
            break unless alive

            sleep POLL_SECONDS
            next
          end

          pending << chunk
          while (newline = pending.index("\n"))
            yield utf8(pending.slice!(0..newline))
          end
        end
      end
      yield utf8(pending) unless pending.empty?
    end

    def self.utf8(bytes) = bytes.force_encoding(Encoding::UTF_8).scrub
  end

  # Turns the game's console output into log entries.
  #
  # Mojang's log4j configuration (which the launcher must use: it also guards
  # against Log4Shell) prints each message as an XML event:
  #
  #   <log4j:Event logger="net.minecraft.client.Minecraft" timestamp="1733220000000" level="INFO" thread="Render thread">
  #     <log4j:Message><![CDATA[Setting user: Steve]]></log4j:Message>
  #   </log4j:Event>
  #
  # Each entry is a Hash with :message, :level, :logger, :thread and :time
  # (a Time). Lines that aren't events, e.g. from the JVM itself, become entries
  # with only a :message.
  class Log4jXml
    ENTITIES = { "&lt;" => "<", "&gt;" => ">", "&quot;" => '"', "&apos;" => "'", "&amp;" => "&" }.freeze

    def initialize(&emit)
      @emit = emit
      @event = nil
    end

    def feed(line)
      if @event.nil? && !line.lstrip.start_with?("<log4j:Event")
        text = line.chomp
        @emit.call({ message: text }) unless text.strip.empty?
        return
      end

      (@event ||= +"") << line
      return unless @event.include?("</log4j:Event>")

      @emit.call(parse(@event))
      @event = nil
    end

    # Emits a half-received event as plain text, e.g. if the game died mid-line.
    def flush
      @emit.call({ message: @event.strip }) if @event && !@event.strip.empty?
      @event = nil
    end

    private

    def parse(xml)
      attributes = xml[/<log4j:Event\b([^>]*)>/, 1].to_s.scan(/(\w+)="([^"]*)"/).to_h { |k, v| [k, unescape(v)] }
      message = cdata(xml[%r{<log4j:Message>(.*?)</log4j:Message>}m, 1])
      throwable = cdata(xml[%r{<log4j:Throwable>(.*?)</log4j:Throwable>}m, 1])
      message = [message, throwable].compact.join("\n") if throwable

      timestamp = attributes["timestamp"]&.to_i
      { message: message.to_s, level: attributes["level"], logger: attributes["logger"],
        thread: attributes["thread"], time: timestamp && Time.at(timestamp / 1000.0) }
    end

    # A message's text, from one or more CDATA sections (log4j splits a message
    # containing "]]>" across several).
    def cdata(content)
      return nil if content.nil?

      sections = content.scan(/<!\[CDATA\[(.*?)\]\]>/m)
      sections.empty? ? unescape(content) : sections.join
    end

    def unescape(text) = text.gsub(/&(lt|gt|quot|apos|amp);/) { ENTITIES.fetch(Regexp.last_match(0)) }
  end
end
