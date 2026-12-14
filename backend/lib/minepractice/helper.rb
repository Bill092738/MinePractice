# frozen_string_literal: true

require "json"
require "open3"
require_relative "errors"
require_relative "version"

module MinePractice
  # The helper isn't there, doesn't start, or doesn't match this backend.
  # Features that need it are shown as unavailable; nothing else depends on it.
  class HelperUnavailableError < Error
    def code = "helper_unavailable"
  end

  # An error the helper reported, with the helper's own code (see docs/PROTOCOL.md).
  class HelperError < Error
    def initialize(message, code:)
      super(message)
      @code = code
    end

    attr_reader :code
  end

  # Runs mp-helper, the native helper written in D (helpers/d), for the work
  # it does: reading the game's server list and pinging servers.
  #
  # Each call starts the helper, sends one request, reads the answer and lets
  # the helper exit, which it does when its stdin closes. A helper that crashes
  # or hangs only loses that one request, and there is no long-lived process
  # to look after. Starting it takes a few milliseconds.
  #
  # The helper is optional: if it can't be found or started, or its version
  # isn't this backend's, calls raise HelperUnavailableError and #status says why.
  class Helper
    NAME = Gem.win_platform? ? "mp-helper.exe" : "mp-helper"
    # A Windows process that can't load a DLL exits with STATUS_DLL_NOT_FOUND.
    DLL_NOT_FOUND = 0xC0000135
    # How long a request may take beyond its own timeout before it's killed.
    GRACE_SECONDS = 5

    # +command+: the helper to run, as an argv Array. If nil, Helper.locate
    # looks for it on every call, so a helper built while the backend runs
    # is picked up.
    def initialize(command: nil, env: ENV, grace: GRACE_SECONDS)
      @command = command
      @env = env
      @grace = grace
    end

    # Where the helper is, as an argv, or nil:
    # 1. MINEPRACTICE_HELPER
    # 2. backend/helper/mp-helper(.exe): the packages put it there
    # 3. helpers/d/bin/mp-helper(.exe) in the source tree, after `dub build`
    def self.locate(env = ENV, backend: File.expand_path("../..", __dir__))
      override = env["MINEPRACTICE_HELPER"]
      return [override] unless override.nil? || override.empty?

      [File.join(backend, "helper", NAME), File.join(backend, "..", "helpers", "d", "bin", NAME)]
        .find { |path| File.file?(path) }&.then { |path| [File.expand_path(path)] }
    end

    # { available: true/false, version:, reason: } without raising.
    def status
      ready = run("hello", {}, timeout: 5)[:ready]
      { available: true, version: ready["version"], reason: nil }
    rescue Error => e
      { available: false, version: nil, reason: e.message }
    end

    # Sends one request and returns its result (a Hash with String keys).
    # Raises HelperUnavailableError, or HelperError with the helper's code.
    def call(method, params = {}, timeout: 10)
      run(method, params, timeout: timeout)[:result]
    end

    private

    def run(method, params, timeout:)
      command = @command || Helper.locate(@env)
      raise HelperUnavailableError, "mp-helper was not found" unless command

      stdout, stderr, status = execute(command, JSON.generate(id: 1, method: method, params: params),
                                       timeout + @grace)
      lines = stdout.lines.filter_map { |line| parse(line) }
      ready = lines.first
      unless ready && ready["event"] == "ready" && ready["data"].is_a?(Hash)
        raise HelperUnavailableError, "mp-helper did not start#{exit_reason(status, stderr)}"
      end

      version = ready["data"]["version"]
      if version != VERSION
        raise HelperUnavailableError, "mp-helper is version #{version.inspect}, but the backend is #{VERSION}"
      end

      answer = lines.find { |m| m["id"] == 1 && (m.key?("result") || m.key?("error")) }
      raise HelperError.new("mp-helper exited without answering#{exit_reason(status, stderr)}", code: "internal_error") unless answer

      if (error = answer["error"])
        raise HelperError.new(error["message"].to_s, code: error["code"].to_s)
      end

      { ready: ready["data"], result: answer["result"] }
    end

    # Runs the helper with +input+ on stdin. Returns stdout, stderr and the exit status.
    def execute(command, input, timeout)
      Open3.popen3(*command) do |stdin, stdout, stderr, waiter|
        # The helper speaks UTF-8, whatever the locale (LANG=C, or a Windows
        # code page) makes Ruby expect of a pipe.
        [stdin, stdout, stderr].each(&:binmode)
        out = Thread.new { utf8(stdout.read) }
        err = Thread.new { utf8(stderr.read) }
        begin
          stdin.puts(input)
          stdin.close
        rescue IOError, SystemCallError
          # It exited before reading; its output says why.
        end
        unless waiter.join(timeout)
          kill(waiter.pid)
          [waiter, out, err].each(&:join) # its pipes close as it dies
          raise HelperError.new("mp-helper took longer than #{timeout.round(1)} seconds", code: "internal_error")
        end
        [out.value, err.value, waiter.value]
      end
    rescue SystemCallError => e
      raise HelperUnavailableError, "mp-helper could not be started: #{e.message}"
    end

    def utf8(bytes) = bytes.force_encoding(Encoding::UTF_8).scrub

    def kill(pid)
      Process.kill(Gem.win_platform? ? "KILL" : "TERM", pid)
    rescue SystemCallError
      nil
    end

    def parse(line)
      message = JSON.parse(line)
      message.is_a?(Hash) ? message : nil
    rescue JSON::ParserError
      nil
    end

    def exit_reason(status, stderr)
      if status.exitstatus && (status.exitstatus & 0xFFFFFFFF) == DLL_NOT_FOUND
        return " (a DLL is missing; installing the Microsoft Visual C++ Redistributable 2015 or newer provides it)"
      end

      detail = stderr.to_s.lines.last&.strip
      how = status.signaled? ? "was killed by signal #{status.termsig}" : "exited with code #{status.exitstatus}"
      detail.nil? || detail.empty? ? " (it #{how})" : " (it #{how}: #{detail})"
    end
  end
end
