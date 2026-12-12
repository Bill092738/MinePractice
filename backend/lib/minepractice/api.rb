# frozen_string_literal: true

require_relative "downloader"
require_relative "errors"
require_relative "game_process"
require_relative "http"
require_relative "installer"
require_relative "launch_command"
require_relative "offline_account"
require_relative "paths"
require_relative "platform"
require_relative "version"
require_relative "version_manifest"

module MinePractice
  # The operations the backend offers. The CLI and the JSON-lines server both go
  # through here, so they always behave the same.
  #
  # Every method takes the request's params (a Hash with String keys) and a
  # context that can report progress and other events, and returns a
  # JSON-serializable value.
  class Api
    METHODS = {
      "hello" => :hello,
      "paths" => :paths,
      "versions.list" => :versions_list,
      "version.install" => :version_install,
      "game.launch" => :game_launch,
    }.freeze

    DEFAULT_MEMORY_MB = 2048

    def initialize(http: Http.new, env: ENV, platform: Platform.current, downloader: Downloader.new,
                   game_runner: GameProcess)
      @http = http
      @env = env
      @platform = platform
      @downloader = downloader
      @game_runner = game_runner
    end

    def call(method, params = {}, context = NullContext)
      name = METHODS[method]
      raise InvalidRequestError.new("unknown method #{method.inspect}", code: "unknown_method") unless name
      raise InvalidRequestError, "params must be an object" unless params.is_a?(Hash)

      send(name, params, context)
    end

    def hello(_params, _context)
      { name: "minepractice", version: VERSION, protocol: PROTOCOL_VERSION }
    end

    def paths(_params, _context)
      { data_dir: layout.root }
    end

    # params: "type" => "release" | "snapshot" | "old_beta" | "old_alpha" (optional; all if absent)
    # Each version also says whether it is installed.
    def versions_list(params, context)
      context.progress(stage: "fetching_manifest")
      data = VersionManifest.fetch(http: @http).to_h(type: params["type"])
      dirs = layout
      data[:versions].each { |v| v[:installed] = File.file?(dirs.installed_marker(v[:id])) }
      data
    end

    # params: "id" => version id
    def version_install(params, context)
      installed = install(string_param(params, "id"), context)
      { id: installed.details.id, java: installed.java_path }
    end

    # params: "version", "player_name", "memory_mb" (optional)
    # Installs what's missing, starts the game and reports its log until it exits.
    def game_launch(params, context)
      account = OfflineAccount.new(string_param(params, "player_name"))
      memory = memory_param(params)
      installed = install(string_param(params, "version"), context)

      command = LaunchCommand.new(installed: installed, account: account, game_dir: layout.game_dir,
                                  memory_mb: memory, platform: @platform)
      log_path = File.join(layout.logs, "game-latest.log")
      context.progress(stage: "starting")
      status = @game_runner.run(
        command.argv, cwd: layout.game_dir, log_path: log_path,
        on_start: ->(pid) { context.event("started", pid: pid, log_file: log_path) },
        on_log: ->(entry) { context.event("log", **log_data(entry)) }
      )
      { exit_code: status.exitstatus, signal: status.termsig, log_file: log_path }
    end

    # Used when nobody listens for events.
    module NullContext
      def self.progress(**) = nil
      def self.event(_name, **) = nil
    end

    private

    def layout = Paths::Layout.new(root: Paths.data_dir(env: @env))

    def install(version_id, context)
      Installer.new(layout: layout, http: @http, platform: @platform, downloader: @downloader)
               .install(version_id, progress: ->(**data) { context.progress(**data) })
    end

    def string_param(params, name)
      value = params[name]
      raise InvalidRequestError, "#{name.inspect} must be a non-empty string" unless value.is_a?(String) && !value.empty?

      value
    end

    def memory_param(params)
      value = params.fetch("memory_mb", DEFAULT_MEMORY_MB)
      unless value.is_a?(Integer) && value.between?(512, 65_536)
        raise InvalidRequestError, "\"memory_mb\" must be a whole number of MB between 512 and 65536"
      end

      value
    end

    def log_data(entry)
      entry.merge(time: entry[:time]&.utc&.iso8601(3)).compact
    end
  end
end
