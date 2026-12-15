# frozen_string_literal: true

require "set"
require_relative "bundled_java"
require_relative "download_source"
require_relative "downloader"
require_relative "errors"
require_relative "game_process"
require_relative "helper"
require_relative "http"
require_relative "installer"
require_relative "instances"
require_relative "launch_command"
require_relative "offline_account"
require_relative "paths"
require_relative "platform"
require_relative "settings"
require_relative "version"
require_relative "version_manifest"

module MinePractice
  # The operations the backend offers. The CLI and the JSON-lines server both go
  # through here, so they always behave the same.
  #
  # Every method takes the request's params (a Hash with String keys) and a
  # context that can report progress and other events, and returns a
  # JSON-serializable value.
  #
  # Requests run on several threads at once (see Server). Changes to settings
  # and instances are serialized with one lock.
  class Api
    METHODS = {
      "hello" => :hello,
      "paths" => :paths,
      "versions.list" => :versions_list,
      "version.install" => :version_install,
      "settings.get" => :settings_get,
      "settings.set" => :settings_set,
      "instances.list" => :instances_list,
      "instances.create" => :instances_create,
      "instances.update" => :instances_update,
      "instances.delete" => :instances_delete,
      "game.launch" => :game_launch,
      "features.list" => :features_list,
      "servers.list" => :servers_list,
      "server.ping" => :server_ping,
    }.freeze

    def initialize(http: Http.new, env: ENV, platform: Platform.current, downloader: Downloader.new,
                   game_runner: GameProcess, helper: nil, bundled_java: :locate)
      @http = http
      @env = env
      @platform = platform
      @downloader = downloader
      @game_runner = game_runner
      @helper = helper || Helper.new(env: env)
      @bundled_java = bundled_java == :locate ? BundledJava.locate(env) : bundled_java
      @lock = Mutex.new
      @running = Set.new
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
      { data_dir: layout.root, game_dir: layout.game_dir }
    end

    # params: "type" => "release" | "snapshot" | "old_beta" | "old_alpha" (optional; all if absent)
    # Each version also says whether it is installed.
    def versions_list(params, context)
      context.progress(stage: "fetching_manifest")
      data = manifest.to_h(type: params["type"])
      dirs = layout
      data[:versions].each { |v| v[:installed] = File.file?(dirs.installed_marker(v[:id])) }
      data
    end

    # params: "id" => version id
    def version_install(params, context)
      installed = install(string_param(params, "id"), context)
      { id: installed.details.id, java: installed.java_path }
    end

    def settings_get(_params, _context) = settings.to_h

    # params: any settings to change. Returns all settings.
    def settings_set(params, _context)
      @lock.synchronize do
        updated = settings.update(params)
        updated.save(layout.settings_file)
        updated.to_h
      end
    end

    def instances_list(_params, _context)
      { instances: instances.all.map { |i| instance_data(i) } }
    end

    # params: "version", "name" (optional, defaults to the version)
    def instances_create(params, _context)
      version = string_param(params, "version")
      known = File.file?(layout.version_json(version)) || saved_manifest&.find(version) || manifest.find(version)
      raise InvalidRequestError, "Minecraft has no version #{version.inspect}" unless known

      @lock.synchronize { instance_data(instances.create(name: params.fetch("name", version), version: version)) }
    end

    # params: "id", plus any of "name", "version", "folder", "custom_folder", "java_path"
    def instances_update(params, _context)
      id = string_param(params, "id")
      @lock.synchronize { instance_data(instances.update(id, params.except("id"))) }
    end

    # params: "id". Refused while the instance is running.
    def instances_delete(params, _context)
      id = string_param(params, "id")
      @lock.synchronize do
        instance = instances.find(id)
        if @running.include?(instance.id)
          raise InvalidRequestError.new("#{instance.name} is running; close the game first", code: "instance_running")
        end

        instances.delete(instance.id).to_h
      end
    end

    # params: "instance" (id or name), "player_name" and "memory_mb" (both
    # optional, defaulting to the settings).
    # Installs what's missing, starts the game and reports its log until it exits.
    def game_launch(params, context)
      config = settings
      account = OfflineAccount.new(params.fetch("player_name", config.player_name))
      memory = memory_param(params, config.memory_mb)
      instance = start_running(string_param(params, "instance"))
      begin
        game_dir = instance.game_dir(layout)
        installed = install(instance.version, context, game_dir: game_dir, java_path: instance.java_path)
        command = LaunchCommand.new(installed: installed, account: account, game_dir: game_dir, memory_mb: memory,
                                    extra_jvm_args: config.jvm_argument_list, platform: @platform)
        log_path = layout.game_log(instance.id)
        context.progress(stage: "starting")
        @lock.synchronize { instances.played(instance) }
        status = @game_runner.run(
          command.argv, cwd: game_dir, log_path: log_path,
          on_start: ->(pid) { context.event("started", pid: pid, log_file: log_path) },
          on_log: ->(entry) { context.event("log", **log_data(entry)) }
        )
        { exit_code: status.exitstatus, signal: status.termsig, log_file: log_path }
      ensure
        @lock.synchronize { @running.delete(instance.id) }
      end
    end

    # The features in the UI's "More features" menu that may not work
    # everywhere, and whether they do here. Server status needs mp-helper.
    def features_list(_params, _context)
      helper = @helper.status
      { features: [{ id: "server_status", available: helper[:available], reason: helper[:reason] }] }
    end

    # params: "instance" (id or name). The servers in the multiplayer list of
    # the instance's game folder (the game's servers.dat), in the game's order.
    def servers_list(params, _context)
      instance = instances.find(string_param(params, "instance"))
      file = File.join(instance.game_dir(layout), "servers.dat")
      servers = File.file?(file) ? @helper.call("servers.read", { path: file })["servers"] : []
      { instance: instance.id, file: file, servers: servers }
    end

    # params: "address" as a player would type it ("host", "host:port"),
    # "timeout_ms" (optional). The server's status, as the game's
    # multiplayer screen shows it.
    def server_ping(params, _context)
      request = { address: string_param(params, "address") }
      request[:timeout_ms] = params["timeout_ms"] if params.key?("timeout_ms")
      timeout = params["timeout_ms"].is_a?(Integer) ? params["timeout_ms"] / 1000.0 : 5
      @helper.call("server.ping", request, timeout: timeout).merge("address" => request[:address])
    end

    # Used when nobody listens for events.
    module NullContext
      def self.progress(**) = nil
      def self.event(_name, **) = nil
    end

    private

    def layout = Paths::Layout.new(root: Paths.data_dir(env: @env))
    def settings = Settings.load(layout.settings_file)
    def instances = Instances.new(layout)

    # HTTP and downloads go through the download source the player chose.
    def http = SourcedHttp.new(@http, settings.download_source)

    def manifest = VersionManifest.fetch(http: http, cache_path: layout.version_manifest_cache)

    # The version list saved by the last fetch, without going online; nil if none.
    def saved_manifest
      data = JsonFile.read(layout.version_manifest_cache)
      data && VersionManifest.parse(data, cached: true)
    rescue BadResponseError
      nil
    end

    def install(version_id, context, **options)
      Installer.new(layout: layout, http: http, platform: @platform,
                    downloader: @downloader.with_source(settings.download_source), bundled_java: @bundled_java)
               .install(version_id, **options, progress: ->(**data) { context.progress(**data) })
    end

    def start_running(id)
      @lock.synchronize do
        instance = instances.find(id)
        if @running.include?(instance.id)
          raise InvalidRequestError.new("#{instance.name} is already running", code: "instance_running")
        end

        @running << instance.id
        instance
      end
    end

    def instance_data(instance)
      dirs = layout
      instance.to_h.merge(game_dir: instance.game_dir(dirs),
                          installed: File.file?(dirs.installed_marker(instance.version)),
                          has_own_folder: File.directory?(dirs.instance_game_dir(instance.id)),
                          running: @running.include?(instance.id))
    end

    def string_param(params, name)
      value = params[name]
      raise InvalidRequestError, "#{name.inspect} must be a non-empty string" unless value.is_a?(String) && !value.empty?

      value
    end

    def memory_param(params, default)
      value = params.fetch("memory_mb", default)
      unless value.is_a?(Integer) && Settings::MEMORY_RANGE.cover?(value)
        raise InvalidRequestError, "\"memory_mb\" must be a whole number of MB between 512 and 65536"
      end

      value
    end

    def log_data(entry)
      entry.merge(time: entry[:time]&.utc&.iso8601(3)).compact
    end
  end
end
