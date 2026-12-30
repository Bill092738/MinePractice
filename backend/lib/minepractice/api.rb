# frozen_string_literal: true

require "fileutils"
require "securerandom"
require "set"
require "time"
require_relative "accounts"
require_relative "authlib_injector"
require_relative "browser"
require_relative "bundled_java"
require_relative "content"
require_relative "cli/path_setup"
require_relative "download_source"
require_relative "downloader"
require_relative "errors"
require_relative "game_process"
require_relative "helper"
require_relative "http"
require_relative "installer"
require_relative "instances"
require_relative "launch_command"
require_relative "loaders"
require_relative "microsoft"
require_relative "modpack"
require_relative "modrinth"
require_relative "offline_account"
require_relative "paths"
require_relative "platform"
require_relative "settings"
require_relative "shaders"
require_relative "version"
require_relative "version_manifest"
require_relative "world_copy"
require_relative "yggdrasil"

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
      "instances.folder_plan" => :instances_folder_plan,
      "instances.change_folder" => :instances_change_folder,
      "instances.prepare_mods" => :instances_prepare_mods,
      "instances.prepare_shaders" => :instances_prepare_shaders,
      "instances.open_folder" => :instances_open_folder,
      "operations.cancel" => :operations_cancel,
      "loaders.list" => :loaders_list,
      "shaders.list" => :shaders_list,
      "content.search" => :content_search,
      "content.versions" => :content_versions,
      "content.list" => :content_list,
      "content.plan" => :content_plan,
      "content.install" => :content_install,
      "content.set_enabled" => :content_set_enabled,
      "content.remove" => :content_remove,
      "modpack.inspect" => :modpack_inspect,
      "modpack.import" => :modpack_import,
      "game.launch" => :game_launch,
      "features.list" => :features_list,
      "servers.list" => :servers_list,
      "server.ping" => :server_ping,
      "accounts.list" => :accounts_list,
      "accounts.check_server" => :accounts_check_server,
      "accounts.login" => :accounts_login,
      "accounts.login_browser" => :accounts_login_browser,
      "accounts.login_microsoft" => :accounts_login_microsoft,
      "accounts.cancel_login" => :accounts_cancel_login,
      "accounts.select" => :accounts_select,
      "accounts.remove" => :accounts_remove,
      "accounts.avatar" => :accounts_avatar,
      "browser.open" => :browser_open,
      "cli.path_status" => :cli_path_status,
      "cli.path_setup" => :cli_path_setup,
    }.freeze

    # The backend's own folder: backend/ in a checkout and in the MSI.
    BACKEND_DIR = File.expand_path("../..", __dir__)

    # The size of account pictures, in pixels: 12 per skin pixel, so they
    # stay sharp when shown at half or a third of it.
    AVATAR_SIZE = 96
    # Larger than any skin file.
    MAX_SKIN_BYTES = 4 * 1024 * 1024
    # How often a sign-in waiting for the browser checks for cancelling.
    CANCEL_CHECK_SECONDS = 0.25
    # A browser sign-in's access token is refreshed this long before it expires.
    TOKEN_MARGIN_SECONDS = 300

    # The folders instances.open_folder opens, inside the instance's game folder.
    OPEN_FOLDERS = { "game" => nil, "mods" => "mods", "shaderpacks" => "shaderpacks", "backups" => WorldCopy::BACKUPS }.freeze

    # +sleeper+ waits between polls of a browser sign-in; +opener+ opens a
    # web page, +folder_opener+ a folder. +windows_path+ stands in for the
    # per-user PATH in the Windows registry (tests).
    def initialize(http: Http.new, env: ENV, platform: Platform.current, downloader: Downloader.new,
                   game_runner: GameProcess, helper: nil, bundled_java: :locate,
                   sleeper: ->(seconds) { sleep(seconds) }, opener: nil, folder_opener: nil, windows_path: nil,
                   shader_patcher: nil, processor_runner: nil)
      @http = http
      @env = env
      @platform = platform
      @downloader = downloader
      @game_runner = game_runner
      @helper = helper || Helper.new(env: env)
      @bundled_java = bundled_java == :locate ? BundledJava.locate(env) : bundled_java
      @sleeper = sleeper
      @opener = opener || ->(url) { Browser.open(url, platform: platform, env: env) }
      @folder_opener = folder_opener || ->(path) { Browser.open_folder(path, platform: platform, env: env) }
      @windows_path = windows_path
      @shader_patcher = shader_patcher
      @processor_runner = processor_runner
      @lock = Mutex.new
      @account_lock = Mutex.new
      # Changes to an instance's content.json.
      @content_lock = Mutex.new
      @running = Set.new
      @logins = {}
      # Instances in the middle of a long operation (preparing for mods,
      # copying worlds), and the game folders being copied from or to: id or
      # folder => what is going on, for the message that refuses them.
      @busy = {}
      @busy_dirs = {}
      # Operations that can be cancelled: name => whether they were.
      @operations = {}
    end

    def call(method, params = {}, context = NullContext)
      name = METHODS[method]
      raise InvalidRequestError.new("unknown method #{method.inspect}", code: "unknown_method") unless name
      raise InvalidRequestError, "params must be an object" unless params.is_a?(Hash)

      send(name, params, context)
    end

    # params: "protocol", "protocol_minor" (optional): the version the caller
    # speaks. Today's backend speaks only one; the caller compares it with
    # the range in the answer, and "methods" says what it can call.
    def hello(params, _context)
      %w[protocol protocol_minor].each do |key|
        next if params[key].nil? || (params[key].is_a?(Integer) && !params[key].negative?)

        raise InvalidRequestError, "#{key.inspect} must be a whole number"
      end
      { name: "minepractice", version: VERSION, protocol: PROTOCOL_VERSION, protocol_minor: PROTOCOL_MINOR,
        protocol_oldest: PROTOCOL_OLDEST, methods: METHODS.keys }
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

    # params: "id", plus any of "name", "version", "folder", "custom_folder",
    # "java_path", "loader" (only null) and "shader" (only null).
    def instances_update(params, _context)
      id = string_param(params, "id")
      @lock.synchronize do
        before = instances.find(id)
        refuse_busy(before)
        updated = instances.update(id, params.except("id"))
        if before.shader&.dig("type") == "iris" && updated.shader.nil?
          remove_shader_jars(before, before.shader["files"])
        end
        instance_data(updated)
      end
    end

    # params: "id". Refused while the instance is running.
    def instances_delete(params, _context)
      id = string_param(params, "id")
      @lock.synchronize do
        instance = instances.find(id)
        if @running.include?(instance.id)
          raise InvalidRequestError.new("#{instance.name} is running; close the game first", code: "instance_running")
        end
        refuse_busy(instance)

        instances.delete(instance.id).to_h
      end
    end

    # params: "instance" (id or name), "account" (an account id, or
    # "offline"; defaults to the selected account), "player_name" (for
    # offline play) and "memory_mb" (both optional, defaulting to the settings).
    # Checks the account, installs what's missing, starts the game and
    # reports its log until it exits.
    def game_launch(params, context)
      config = settings
      skin_account = chosen_account(params)
      account = skin_account ? nil : OfflineAccount.new(params.fetch("player_name", config.player_name))
      memory = memory_param(params, config.memory_mb)
      instance = start_running(string_param(params, "instance"))
      begin
        account ||= playing_account(skin_account, context)
        game_dir = instance.game_dir(layout)
        installed = install(instance.version, context, game_dir: game_dir, java_path: instance.java_path,
                                                       loader: instance.loader, shader: instance.shader)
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

    # params: "minecraft", a Minecraft version. The mod loaders and their
    # versions for it; see Loaders#list.
    def loaders_list(params, context)
      minecraft = string_param(params, "minecraft")
      context.progress(stage: "fetching_loaders")
      data = Loaders.new(http: http, layout: layout).list(minecraft)
      loaders = data[:loaders].map do |l|
        l.merge(versions: l[:versions].map { |b| { version: b.version, stable: b.stable } })
      end
      { minecraft: minecraft, loaders: loaders, all: data[:all], cached: data[:cached] }
    end

    # params: "minecraft", a Minecraft version; "loader" (optional, e.g.
    # "fabric" or "quilt"). The shader loaders and their versions for it.
    def shaders_list(params, context)
      minecraft = string_param(params, "minecraft")
      loader = params["loader"]
      Loaders.type(loader) unless loader.nil?
      context.progress(stage: "fetching_shaders")
      data = Shaders.new(http: http, layout: layout, patcher: @shader_patcher).list(minecraft, loader: loader)
      shaders = data[:shaders].map do |s|
        s.merge(versions: s[:versions].map { |b| { version: b.version, stable: b.stable } })
      end
      { minecraft: minecraft, shaders: shaders, all: data[:all], cached: data[:cached] }
    end

    # params: "id", "folder" ("shared", "own" or "custom"), "custom_folder"
    # (for "custom"; defaults to the instance's). What moving the instance to
    # that folder would copy: its worlds, their sizes, and which names are
    # taken there. Nothing is changed.
    def instances_folder_plan(params, _context)
      instance = instances.find(string_param(params, "id"))
      plan = folder_plan(instance, folder_param(params), params["custom_folder"])
      mods = plan.from == plan.to ? 0 : content_of(instance).mods.size
      plan.to_h.merge(mods_left_behind: mods)
    end

    # params: "id", "folder" ("shared", "own" or "custom"), "custom_folder"
    # (for "custom"; defaults to the instance's), "resolutions" (world name
    # => "keep_both", "replace" or "skip", for every world whose name is
    # taken), "operation" (optional, a name for operations.cancel). Copies
    # the instance's worlds into the new folder, leaving the source intact,
    # then saves the folder.
    def instances_change_folder(params, context)
      folder = folder_param(params)
      custom_folder = folder == "custom" ? params["custom_folder"] : nil

      operation(params, "id", "'s worlds are being copied") do |instance, cancelled|
        raise InvalidRequestError, Instances::SHARED_WITH_MODS if instance.loader && folder == "shared"
        raise InvalidRequestError, Instances::SHARED_WITH_SHADERS if instance.shader && folder == "shared"

        plan = folder_plan(instance, folder, custom_folder)
        result = copy_worlds(instance, plan, params, context, cancelled)
        changes = { "folder" => folder }
        if folder == "custom"
          target = custom_folder.nil? || custom_folder == "" ? instance.custom_folder : custom_folder
          changes["custom_folder"] = target
        end
        updated = @lock.synchronize { instances.update(instance.id, changes) }
        { instance: instance_data(updated), backups: result[:backups], renamed: result[:renamed] }
      end
    end

    # params: "id", "loader" ("fabric" or "quilt"), "loader_version"
    # (optional: the latest), "resolutions" and "operation" (as for
    # instances.change_folder). Installs the loader, copies the worlds into
    # the instance's own folder if it used the shared one, then saves the
    # loader and the folder. A failure or cancel at any step leaves the
    # instance as it was.
    def instances_prepare_mods(params, context)
      type = string_param(params, "loader")
      Loaders.type(type)
      wanted = params["loader_version"]
      unless wanted.nil? || (wanted.is_a?(String) && !wanted.empty?)
        raise InvalidRequestError, "\"loader_version\" must be a loader version"
      end

      operation(params, "id", " is being prepared for mods") do |instance, cancelled|
        version = wanted || Loaders.new(http: http, layout: layout).latest(type, instance.version)
        loader = { "type" => type, "version" => version }
        folder = instance.folder == "shared" ? "own" : instance.folder
        install(instance.version, context, loader: loader, game_dir: instance.with(folder: folder).game_dir(layout),
                                           java_path: instance.java_path)
        raise CancelledError, "Preparing #{instance.name} for mods was cancelled. Nothing was changed." if cancelled.call

        result = { backups: [], renamed: {} }
        result = copy_worlds(instance, folder_plan(instance, folder, nil), params, context, cancelled) if folder != instance.folder
        updated = @lock.synchronize { instances.set_loader(instance.id, loader, folder: folder) }
        { instance: instance_data(updated), backups: result[:backups], renamed: result[:renamed] }
      end
    end

    # params: "id", "shader" ("iris" or "optifine"), "shader_version"
    # (optional: the latest, or the Iris the instance already has as a mod),
    # "resolutions" and "operation" (as for instances.change_folder).
    # Installs Iris (+ Sodium, adding Fabric if the instance has no mod loader yet) or OptiFine (vanilla only). Copies the
    # worlds into the instance's own folder if it used the shared one.
    def instances_prepare_shaders(params, context)
      type = string_param(params, "shader")
      Shaders.type(type)
      wanted = params["shader_version"]
      unless wanted.nil? || (wanted.is_a?(String) && !wanted.empty?)
        raise InvalidRequestError, "\"shader_version\" must be a shader version"
      end

      operation(params, "id", " is being prepared for shaders") do |instance, cancelled|
        if type == "iris"
          prepare_iris(instance, wanted, params, context, cancelled)
        else
          prepare_optifine(instance, wanted, params, context, cancelled)
        end
      end
    end

    # params: "id", "folder": "game" (the instance's game folder), "mods" or
    # "backups" (inside it). Makes the folder if needed and opens it in the
    # file manager. Returns {path}.
    def instances_open_folder(params, _context)
      instance = instances.find(string_param(params, "id"))
      which = params["folder"]
      unless OPEN_FOLDERS.key?(which)
        raise InvalidRequestError, "\"folder\" must be one of #{OPEN_FOLDERS.keys.join(', ')}"
      end

      path = [instance.game_dir(layout), OPEN_FOLDERS[which]].compact.then { |parts| File.join(*parts) }
      FileUtils.mkdir_p(path)
      @folder_opener.call(path)
      { path: path }
    end

    # params: "type" ("mod" or "modpack"), "query" (optional; without one, the
    # most downloaded), "instance" (optional: only what fits it), "offset"
    # and "limit" (optional).
    def content_search(params, _context)
      type = params["type"]
      raise InvalidRequestError, "\"type\" must be one of #{Modrinth::PROJECT_TYPES.join(', ')}" unless Modrinth::PROJECT_TYPES.include?(type)

      query = params.fetch("query", "")
      raise InvalidRequestError, "\"query\" must be a string" unless query.is_a?(String)

      offset = whole_number(params, "offset", 0, 0..100_000)
      instance = params["instance"] && modded_instance(params, "instance")
      data = modrinth.search(query, type: type, minecraft: instance&.version, loader: instance&.loader&.fetch("type"),
                                    offset: offset, limit: whole_number(params, "limit", 20, 1..Modrinth::MAX_RESULTS))
      installed = instance ? content_of(instance).mods.filter_map(&:project) : []
      hits = data["hits"].select { |h| h.is_a?(Hash) && h["project_id"].is_a?(String) }.map do |h|
        { project: h["project_id"], slug: h["slug"], title: h["title"], summary: h["description"], author: h["author"],
          downloads: h["downloads"], installed: installed.include?(h["project_id"]) }
      end
      { total: data["total_hits"], offset: offset, results: hits }
    end

    # params: "project" (an id or slug), "instance" (optional: only what fits it).
    def content_versions(params, _context)
      project = string_param(params, "project")
      instance = params["instance"] && modded_instance(params, "instance")
      loaders = instance && Modrinth.loaders_for(instance.loader["type"])
      versions = modrinth.versions(project, minecraft: instance&.version, loaders: loaders)
      best = Modrinth.pick(versions, loaders: loaders || [])
      { versions: versions.map do |v|
        { id: v["id"], number: v["version_number"], type: v["version_type"], minecraft: v["game_versions"],
          loaders: v["loaders"], date: v["date_published"], recommended: v.equal?(best) }
      end }
    end

    # params: "id". The mods in the instance's mods folder. "offline" is true
    # if Modrinth couldn't be asked about the ones it hasn't seen before.
    def content_list(params, _context)
      instance = instances.find(string_param(params, "id"))
      content = content_of(instance)
      offline = false
      mods = begin
        @content_lock.synchronize { content.identify(modrinth) }
      rescue HttpError, BadResponseError
        offline = true
        content.mods
      end
      { mods: mods.map { |m| mod_data(instance, m) }, pack: content.pack, offline: offline }
    end

    # params: "id", "project" (an id or slug), "version_id" (optional: the
    # best one). What installing it would add, replace and keep. Changes nothing.
    def content_plan(params, _context)
      instance = modded_instance(params, "id")
      plan_data(plan_content(instance, content_of(instance), params))
    end

    # params: as for content.plan, plus "operation" (optional). Makes the
    # plan again and carries it out: every file is downloaded and checked
    # before the mods folder changes.
    def content_install(params, context)
      operation(params, "id", "'s mods are being changed") do |instance, cancelled|
        need_loader(instance)
        content = content_of(instance)
        plan = plan_content(instance, content, params)
        with_staging do |staging|
          files = plan.additions.map { |a| [plan.mod_for(a), File.join(staging, a.file.filename)] }
          downloads = plan.additions.zip(files).map do |a, (_, path)|
            Download.new(url: a.file.url, path: path, sha1: a.file.sha1, sha512: a.file.sha512, size: a.file.size)
          end
          download(downloads, context, cancelled)
          @content_lock.synchronize { content.add(files, replaced: plan.replaced) }
        end
        plan_data(plan).merge(mods: content.mods.map { |m| mod_data(instance, m) })
      end
    end

    # params: "id", "mod" (a project id, file name or title), "enabled".
    def content_set_enabled(params, _context)
      enabled = params["enabled"]
      raise InvalidRequestError, "\"enabled\" must be true or false" unless [true, false].include?(enabled)

      operation(params, "id", "'s mods are being changed") do |instance, _cancelled|
        content = content_of(instance)
        mod = content.find(string_param(params, "mod"))
        refuse_shader_mod(instance, [mod])
        needed_by = enabled ? [] : content.needed_by(mod)
        @content_lock.synchronize { content.set_enabled(mod, enabled) }
        { mod: mod_data(instance, mod.with(enabled: enabled)), needed_by: needed_by.map(&:label) }
      end
    end

    # params: "id", "mod" (as for content.set_enabled). "needed_by" names the
    # mods that needed it; content.list says so beforehand.
    def content_remove(params, _context)
      operation(params, "id", "'s mods are being changed") do |instance, _cancelled|
        content = content_of(instance)
        mod = content.find(string_param(params, "mod"))
        refuse_shader_mod(instance, [mod])
        needed_by = content.needed_by(mod)
        @content_lock.synchronize { content.remove(mod) }
        if mod.project == Modrinth::IRIS_ID && instance.shader&.dig("type") == "iris"
          @lock.synchronize { instances.update(instance.id, { "shader" => nil }) }
        end
        { mod: mod_data(instance, mod), needed_by: needed_by.map(&:label) }
      end
    end

    # params: "file" (the full path of a .mrpack), or "project" (an id or
    # slug on Modrinth) with "version_id" (optional: the newest release).
    # What importing the modpack would install.
    def modpack_inspect(params, context)
      pack, source = open_modpack(params, context, -> { false })
      modpack_data(pack, source)
    end

    # params: as for modpack.inspect, plus "name" (optional: the pack's),
    # "optional" (optional: paths of optional files to install, or true for
    # all) and "operation" (optional). Makes a new instance from the pack. It
    # appears once everything is there; a failure or cancel leaves nothing.
    def modpack_import(params, context)
      instances.check_new_name(params["name"]) if params["name"]
      named_operation(params) do |cancelled|
        pack, source = open_modpack(params, context, cancelled)
        files = pack.required + chosen_optional(pack, params["optional"])
        staging = instances.staging_dir
        begin
          game_dir = File.join(staging, "game")
          FileUtils.mkdir_p(game_dir)
          install(pack.minecraft, context, cancelled: cancelled, loader: pack.loader, game_dir: game_dir)
          downloads = files.map do |f|
            Download.new(url: f.url, path: File.join(game_dir, f.path), sha1: f.sha1, sha512: f.sha512, size: f.size)
          end
          download(downloads, context, cancelled)
          context.progress(stage: "overrides")
          pack.extract_overrides(game_dir) { stop_if(cancelled) }
          remember_pack(File.join(staging, "content.json"), game_dir, pack, source, files)
          stop_if(cancelled)
          instance = @lock.synchronize do
            instances.adopt(staging, name: params["name"] || instances.free_name(pack.name), version: pack.minecraft,
                                     loader: pack.loader)
          end
          FileUtils.rm_f(source[:cached]) if source[:cached]
          { instance: instance_data(instance), pack: modpack_data(pack, source) }
        rescue SystemCallError => e
          raise DiskFullError, "There isn't enough space on the disk for this modpack." if e.is_a?(Errno::ENOSPC)

          raise ModpackError, "The modpack's files couldn't be written: #{e.message}"
        ensure
          FileUtils.rm_rf(staging)
        end
      end
    end

    # params: "operation", as given to instances.change_folder,
    # instances.prepare_mods, content.install or modpack.import. That operation stops and fails with
    # "cancelled". Returns {cancelled: false} if it isn't running.
    def operations_cancel(params, _context)
      name = string_param(params, "operation")
      @lock.synchronize do
        running = @operations.key?(name)
        @operations[name] = true if running
        { cancelled: running }
      end
    end

    # The features in the UI's "More features" menu that may not work
    # everywhere, and whether they do here. Server status and the pictures
    # of accounts' skins need mp-helper; accounts themselves don't.
    def features_list(_params, _context)
      helper = @helper.status
      { features: %w[server_status skin_avatars].map { |id| { id: id, available: helper[:available], reason: helper[:reason] } } + [microsoft_feature] }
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

    # The accounts, and which one plays (selected: null is offline).
    def accounts_list(_params, _context)
      list = accounts
      selected = list.selected_id
      { selected: selected, accounts: list.all.map { |a| account_data(a, selected) } }
    end

    # params: "server", a preset ("littleskin") or an address. Finds the
    # server's API and says how players can sign in there. Having a client id
    # isn't enough for the browser: the server may not allow the app (yet), and
    # only says so when asked for a code. So this asks for one, which then
    # expires unused.
    def accounts_check_server(params, _context)
      server = Yggdrasil::Server.resolve(@http, string_param(params, "server"))
      reason = begin
        Yggdrasil::Connect.for(@http, server).start
        nil
      rescue UnsupportedError, AuthError, HttpError, BadResponseError => e
        e.message
      end
      { server: server.api_root, name: server.name, register_url: server.register_url,
        browser_login: reason.nil?, browser_reason: reason }
    end

    # params: "server", "username", "password", and "profile" (a player's id,
    # optional). Signs in with the password, which is used once and never
    # kept. Returns {account:}, the new account, which now plays; or, if the
    # account has several players and "profile" doesn't pick one,
    # {profiles: [{id, name}]} to call again with one of them.
    def accounts_login(params, _context)
      server = Yggdrasil::Server.resolve(@http, string_param(params, "server"))
      username = string_param(params, "username")
      password = string_param(params, "password")
      wanted = params["profile"]
      raise InvalidRequestError, "\"profile\" must be a player's id" unless wanted.nil? || wanted.is_a?(String)

      client = Yggdrasil::Client.new(@http, server.api_root)
      auth = client.authenticate(username, password, SecureRandom.hex(16))
      token = auth["accessToken"].to_s
      client_token = auth["clientToken"].to_s
      raise BadResponseError, "#{server.name} sent no token" if token.empty? || client_token.empty?

      selected = profile_of(auth["selectedProfile"])
      unless selected
        profiles = Array(auth["availableProfiles"]).filter_map { |p| profile_of(p) }
        choice = wanted ? profiles.find { |p| p["id"] == wanted } : (profiles.first if profiles.size == 1)
        unless choice
          client.invalidate(token, client_token)
          raise AuthError, "#{username} has no player on #{server.name} yet: make one on its website first" if profiles.empty?
          raise InvalidRequestError, "#{username} has no player #{wanted.inspect} on #{server.name}" if wanted

          return { profiles: profiles }
        end

        auth = client.refresh(token, client_token, profile: choice)
        token = auth["accessToken"].to_s
        selected = profile_of(auth["selectedProfile"]) || choice
      end

      { account: add_account(new_account(server, "password", username, selected, access_token: token,
                                                                                 client_token: client_token)) }
    end

    # params: "server", and "login" (optional): a name for this sign-in, to
    # cancel it with accounts.cancel_login. Signs in through the browser
    # (Yggdrasil Connect): sends a "device_code" event with the code and the
    # page to show, then waits until the player has signed in there.
    # Returns {account:}, like accounts.login.
    def accounts_login_browser(params, context)
      server = Yggdrasil::Server.resolve(@http, string_param(params, "server"))
      connect = Yggdrasil::Connect.for(@http, server)
      browser_sign_in(connect, params, context) do |tokens|
        profile = connect.profile(tokens["id_token"])
        account = if connect.minecraft_token?
                    minecraft = Yggdrasil::Client.new(@http, server.api_root).oauth_token(tokens["access_token"], profile["id"])
                    unless minecraft["accessToken"].is_a?(String) && minecraft["clientToken"].is_a?(String)
                      raise BadResponseError, "#{server.name} sent no Minecraft token"
                    end

                    new_account(server, "browser", nil, profile_of(minecraft["selectedProfile"]) || profile,
                                access_token: minecraft["accessToken"], client_token: minecraft["clientToken"])
                  else
                    new_account(server, "browser", nil, profile,
                                access_token: tokens["access_token"], refresh_token: tokens["refresh_token"],
                                expires_at: tokens["expires_at"], client_id: connect.client_id,
                                issuer: connect.issuer, token_endpoint: connect.token_endpoint)
                  end
        { account: add_account(account) }
      end
    end

    # params: "login" (optional), as for accounts.login_browser. Signs in with
    # a Microsoft account, the same way. Fails with "unsupported" while
    # features.list says microsoft_accounts isn't available.
    # Returns {account:}, like accounts.login.
    def accounts_login_microsoft(params, context)
      client_id = Microsoft.client_id(@env) or raise UnsupportedError, Microsoft::NOT_READY
      browser_sign_in(Microsoft::Login.new(@http, client_id), params, context) do |tokens|
        minecraft = Microsoft::Minecraft.new(@http)
        token = minecraft.token(tokens["access_token"])
        profile = minecraft.profile(token["access_token"])
        { account: add_account(Account.new(
          id: Account.id_for(Microsoft::SERVER, nil, profile["id"]), server: Microsoft::SERVER, server_name: Microsoft::SERVER_NAME,
          method: Microsoft::METHOD, username: nil, profile_id: profile["id"], profile_name: profile["name"],
          access_token: token["access_token"], client_token: nil, refresh_token: tokens["refresh_token"],
          expires_at: token["expires_at"], client_id: client_id, issuer: nil, token_endpoint: nil, metadata: nil,
          added_at: Time.now.utc.iso8601
        )) }
      end
    end

    # params: "login", as given to accounts.login_browser or accounts.login_microsoft. That sign-in stops
    # and fails with "cancelled". Returns {cancelled: false} if it wasn't waiting.
    def accounts_cancel_login(params, _context)
      login = string_param(params, "login")
      @lock.synchronize do
        waiting = @logins.key?(login)
        @logins[login] = true if waiting
        { cancelled: waiting }
      end
    end

    # params: "id", an account id, or null or "offline" to play offline.
    # Returns the accounts like accounts.list.
    def accounts_select(params, context)
      id = params["id"]
      raise InvalidRequestError, "\"id\" must be an account id or \"offline\"" unless id.nil? || id.is_a?(String)

      @lock.synchronize { accounts.select(id) }
      accounts_list(params, context)
    end

    # params: "id". Signs the account out at its server (if it can be
    # reached) and forgets it here, with its pictures. Returns the accounts
    # like accounts.list.
    def accounts_remove(params, context)
      account = @lock.synchronize { accounts.remove(string_param(params, "id")) }
      if account.client_token
        Yggdrasil::Client.new(@http, account.server).invalidate(account.access_token, account.client_token)
      end
      dirs = layout
      FileUtils.rm_f([dirs.skin_file(account.id), dirs.face_file(account.id)])
      accounts_list(params, context)
    end

    # params: "id", and "cached" (optional, default false). The picture of
    # the account's face, made from its skin by mp-helper: {id, path}, with
    # path null if the player has the default skin. With "cached", only the
    # picture made before is returned, without going online. Fails with
    # helper_unavailable when mp-helper can't make it; the UI then shows a
    # stand-in.
    def accounts_avatar(params, _context)
      account = accounts.find(string_param(params, "id"))
      dirs = layout
      face = dirs.face_file(account.id)
      return { id: account.id, path: File.file?(face) ? face : nil } if params["cached"] == true

      skin = dirs.skin_file(account.id)
      begin
        found = download_skin(account, skin)
      rescue HttpError
        raise unless File.file?(face)

        return { id: account.id, path: face } # offline: the picture from last time
      end
      unless found
        FileUtils.rm_f([skin, face])
        return { id: account.id, path: nil }
      end

      JsonFile.write_file(face, face_png(skin))
      { id: account.id, path: face }
    end

    # params: "url", a web page. Opens it in the player's browser.
    def browser_open(params, _context)
      @opener.call(string_param(params, "url"))
      {}
    end

    # Whether typing `mp` in a new terminal works, for Advanced options.
    # => "available" (false in a source checkout: there's nothing to set up),
    # "dir", "shim", "ready", "blocked" (see CLI::PathSetup#status).
    def cli_path_status(_params, _context) = path_setup.status

    # Sets `mp` up for new terminals, as the terminal's own offer does.
    # => the status, and "added_to" or "manual" (see CLI::PathSetup#set_up).
    def cli_path_setup(_params, _context) = @lock.synchronize { path_setup.set_up }

    # Used when nobody listens for events.
    module NullContext
      def self.progress(**) = nil
      def self.event(_name, **) = nil
    end

    private

    def path_setup
      env = CLI::PathSetup.package_env(@env, backend_dir: BACKEND_DIR, windows: @platform.windows?)
      CLI::PathSetup.new(env: env, layout: layout, windows: @platform.windows?,
                         macos: @platform.os == "osx", windows_path: @windows_path)
    end

    def layout = Paths::Layout.new(root: Paths.data_dir(env: @env))
    def settings = Settings.load(layout.settings_file)
    def instances = Instances.new(layout)
    def accounts = Accounts.new(layout.accounts_file)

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

    # With +cancelled+, downloads stop when it returns true.
    def install(version_id, context, cancelled: nil, **options)
      Installer.new(layout: layout, http: http, platform: @platform,
                    downloader: @downloader.with_source(settings.download_source).with_cancel(cancelled), bundled_java: @bundled_java,
                    shader_patcher: @shader_patcher, processor_runner: @processor_runner)
               .install(version_id, **options, progress: ->(**data) { context.progress(**data) })
    end

    def account_data(account, selected)
      face = layout.face_file(account.id)
      account.to_public.merge(selected: account.id == selected, avatar: File.file?(face) ? face : nil)
    end

    def profile_of(value)
      return nil unless value.is_a?(Hash) && value["id"].is_a?(String) && value["name"].is_a?(String)

      { "id" => value["id"], "name" => value["name"] }
    end

    def new_account(server, method, username, profile, **tokens)
      Account.new(id: Account.id_for(server.api_root, username, profile["id"]), server: server.api_root,
                  server_name: server.name, method: method, username: username, profile_id: profile["id"],
                  profile_name: profile["name"], access_token: tokens[:access_token], client_token: tokens[:client_token],
                  refresh_token: tokens[:refresh_token], expires_at: tokens[:expires_at], client_id: tokens[:client_id],
                  issuer: tokens[:issuer], token_endpoint: tokens[:token_endpoint], metadata: server.metadata,
                  added_at: Time.now.utc.iso8601)
    end

    # Saves a newly signed-in account (replacing an earlier sign-in of the
    # same one) and plays with it from now on.
    def add_account(account)
      @lock.synchronize do
        list = accounts
        earlier = list.all.find { |a| a.id == account.id }
        account = account.with(added_at: earlier.added_at) if earlier&.added_at
        list.save(account)
        list.select(account.id)
        account_data(account, account.id)
      end
    end

    # A sign-in where the player enters a code on a web page: sends the
    # "device_code" event, waits, and returns what the block makes of the tokens.
    # +connect+: a Yggdrasil::Connect or Microsoft::Login.
    def browser_sign_in(connect, params, context)
      login = params.fetch("login") { SecureRandom.hex(8) }
      raise InvalidRequestError, "\"login\" must be a string" unless login.is_a?(String)

      @lock.synchronize do
        raise InvalidRequestError, "a sign-in named #{login.inspect} is already waiting" if @logins.key?(login)

        @logins[login] = false
      end
      begin
        code = connect.start
        context.event("device_code", login: login, user_code: code["user_code"], verification_uri: code["verification_uri"],
                                     verification_uri_complete: code["verification_uri_complete"],
                                     expires_in: code["expires_in"])
        yield wait_for_browser(connect, code, login)
      ensure
        @lock.synchronize { @logins.delete(login) }
      end
    end

    def microsoft_feature
      ready = !Microsoft.client_id(@env).nil?
      { id: "microsoft_accounts", available: ready, reason: ready ? nil : Microsoft::NOT_READY }
    end

    # Polls until the player has signed in in the browser. Raises
    # CancelledError if accounts.cancel_login says so, AuthError if the code
    # expires first.
    def wait_for_browser(connect, code, login)
      interval = code["interval"]
      waited = 0
      loop do
        (interval / CANCEL_CHECK_SECONDS).ceil.times do
          raise CancelledError, "the sign-in was cancelled" if @lock.synchronize { @logins[login] }

          @sleeper.call(CANCEL_CHECK_SECONDS)
        end
        waited += interval
        raise AuthError, "the code expired before you signed in; try again" if waited > code["expires_in"]

        case (result = connect.poll(code["device_code"]))
        when :pending then next
        when :slow_down then interval += 5
        else return result
        end
      end
    end

    # The account params ask for: nil to play offline.
    def chosen_account(params)
      id = params.key?("account") ? params["account"] : accounts.selected_id
      return nil if id.nil? || id == Accounts::OFFLINE
      raise InvalidRequestError, "\"account\" must be an account id or \"offline\"" unless id.is_a?(String)

      accounts.find(id)
    end

    # Makes +account+ ready to play: its sign-in checked (and refreshed if
    # needed), the server's metadata fetched again and authlib-injector
    # downloaded. Without a connection, plays with what was saved.
    def playing_account(account, context)
      context.progress(stage: "account")
      account = @account_lock.synchronize { fresh(account) }
      return MicrosoftAccount.for(account) if account.microsoft?

      source = settings.download_source
      jar = AuthlibInjector.new(layout: layout, http: SourcedHttp.new(@http, source), downloader: @downloader.with_source(source))
                           .jar(progress: ->(**data) { context.progress(**data) })
      SkinServerAccount.for(account, jar)
    end

    def fresh(account)
      return remember(account, fresh_microsoft_sign_in(account)) if account.microsoft?

      # A Yggdrasil token (from a password, or LittleSkin's browser sign-in)
      # has a client token; an OAuth token that plays itself doesn't.
      updated = account.client_token ? fresh_yggdrasil_sign_in(account) : fresh_oauth_sign_in(account)
      metadata = begin
        response = @http.fetch(account.server)
        response.success? && response.json.is_a?(Hash) ? response.json : nil
      rescue Error
        nil
      end
      updated = updated.with(metadata: metadata) if metadata
      remember(account, updated)
    end

    def remember(account, updated)
      return updated if updated == account

      @lock.synchronize do
        list = accounts
        list.save(updated) if list.all.any? { |a| a.id == updated.id } # unless it was removed meanwhile
      end
      updated
    end

    def fresh_yggdrasil_sign_in(account)
      client = Yggdrasil::Client.new(@http, account.server)
      return account if client.valid?(account.access_token, account.client_token)

      auth = client.refresh(account.access_token, account.client_token)
      token = auth["accessToken"]
      raise BadResponseError, "#{account.server_name} sent no token" unless token.is_a?(String) && !token.empty?

      account.with(access_token: token, profile_name: profile_of(auth["selectedProfile"])&.dig("name") || account.profile_name)
    rescue AuthError
      raise expired(account)
    rescue HttpError
      account # offline: the saved sign-in still works in singleplayer
    end

    def fresh_oauth_sign_in(account)
      return account if account.expires_at.is_a?(Integer) && account.expires_at > Time.now.to_i + TOKEN_MARGIN_SECONDS
      raise expired(account) unless account.refresh_token && account.client_id && account.token_endpoint

      connect = Yggdrasil::Connect.new(@http, issuer: account.issuer, client_id: account.client_id,
                                              device_endpoint: nil, token_endpoint: account.token_endpoint)
      tokens = connect.refresh(account.refresh_token)
      account.with(access_token: tokens["access_token"], refresh_token: tokens["refresh_token"] || account.refresh_token,
                   expires_at: tokens["expires_at"])
    rescue AccountExpiredError, AuthError
      raise expired(account)
    rescue HttpError
      account
    end

    # A Minecraft token lasts a day; a new one takes the whole way again,
    # from Microsoft's refresh token. That works until it wasn't used for months.
    def fresh_microsoft_sign_in(account)
      return account if account.expires_at.is_a?(Integer) && account.expires_at > Time.now.to_i + TOKEN_MARGIN_SECONDS
      raise expired(account) unless account.refresh_token && account.client_id

      tokens = Microsoft::Login.new(@http, account.client_id).refresh(account.refresh_token)
      minecraft = Microsoft::Minecraft.new(@http)
      token = minecraft.token(tokens["access_token"])
      name = minecraft.profile(token["access_token"])["name"]
      account.with(access_token: token["access_token"], expires_at: token["expires_at"], profile_name: name,
                   refresh_token: tokens["refresh_token"] || account.refresh_token)
    rescue AccountExpiredError
      raise expired(account)
    rescue HttpError
      account # offline: the saved sign-in still works in singleplayer
    end

    def expired(account)
      AccountExpiredError.new("#{account.profile_name}'s sign-in to #{account.server_name} has expired: " \
                              "sign in again in Accounts (More features)")
    end

    # Downloads the account's skin to +path+. Returns false if the player
    # has the default skin.
    def download_skin(account, path)
      url = if account.microsoft?
              Microsoft.skin_url(@http, account.profile_id)
            else
              Yggdrasil::Client.skin_url(Yggdrasil::Client.new(@http, account.server).profile(account.profile_id))
            end
      return false unless url
      unless account.microsoft? || account.yggdrasil_server.skin_allowed?(url)
        raise BadResponseError, "#{account.server_name} sent a skin from #{URI(url).host}, which isn't one of its skin domains"
      end

      response = @http.fetch(url, max_bytes: MAX_SKIN_BYTES)
      raise HttpError, "could not download the skin: HTTP #{response.status}" unless response.success?

      JsonFile.write_file(path, response.body)
      true
    end

    # mp-helper's picture of the face of the skin at +skin+, as PNG bytes.
    def face_png(skin)
      @helper.call("skin.head", { path: skin, size: AVATAR_SIZE })["png"].to_s.unpack1("m0")
    rescue ArgumentError
      raise HelperError.new("mp-helper sent a picture that can't be read", code: "internal_error")
    end

    def start_running(id)
      @lock.synchronize do
        instance = instances.find(id)
        if @running.include?(instance.id)
          raise InvalidRequestError.new("#{instance.name} is already running", code: "instance_running")
        end
        refuse_busy(instance)
        if (what = @busy_dirs[File.expand_path(instance.game_dir(layout))])
          raise InvalidRequestError.new("#{what}, in the game folder #{instance.name} plays in; wait until that's done",
                                        code: "instance_running")
        end

        @running << instance.id
        instance
      end
    end

    def refuse_busy(instance)
      what = @busy[instance.id] or return

      raise InvalidRequestError.new("#{what}; wait until that's done", code: "instance_running")
    end

    # Runs a long operation on the instance params[+key+] names: refused
    # while the instance runs or is busy, which it is until the block
    # returns. The block gets the instance and a lambda that says whether
    # operations.cancel was called for params["operation"].
    def operation(params, key, doing)
      id = string_param(params, key)
      name = params.fetch("operation") { SecureRandom.hex(8) }
      raise InvalidRequestError, "\"operation\" must be a string" unless name.is_a?(String) && !name.empty?

      instance = @lock.synchronize do
        found = instances.find(id)
        if @running.include?(found.id)
          raise InvalidRequestError.new("#{found.name} is running; close the game first", code: "instance_running")
        end
        refuse_busy(found)
        raise InvalidRequestError, "an operation named #{name.inspect} is already running" if @operations.key?(name)

        @busy[found.id] = "#{found.name}#{doing}"
        @operations[name] = false
        found
      end
      begin
        yield instance, -> { @lock.synchronize { @operations[name] } }
      ensure
        @lock.synchronize do
          @busy.delete(instance.id)
          @operations.delete(name)
        end
      end
    end

    # Runs an operation that can be cancelled but belongs to no instance yet.
    def named_operation(params)
      name = params.fetch("operation") { SecureRandom.hex(8) }
      raise InvalidRequestError, "\"operation\" must be a string" unless name.is_a?(String) && !name.empty?

      @lock.synchronize do
        raise InvalidRequestError, "an operation named #{name.inspect} is already running" if @operations.key?(name)

        @operations[name] = false
      end
      begin
        yield -> { @lock.synchronize { @operations[name] } }
      ensure
        @lock.synchronize { @operations.delete(name) }
      end
    end

    def stop_if(cancelled)
      raise CancelledError, "Cancelled. Nothing was changed." if cancelled.call
    end

    def modrinth = Modrinth.new(http: http)
    def content_of(instance) = Content.new(layout.content_file(instance.id), instance.game_dir(layout))

    def modded_instance(params, key) = instances.find(string_param(params, key)).tap { |i| need_loader(i) }

    def need_loader(instance)
      return if instance.loader

      raise InvalidRequestError.new("#{instance.name} has no mod loader yet. Prepare it for mods first.", code: "no_loader")
    end

    def whole_number(params, key, default, range)
      value = params.fetch(key, default)
      return value if value.is_a?(Integer) && range.cover?(value)

      raise InvalidRequestError, "#{key.inspect} must be a whole number from #{range.min} to #{range.max}"
    end

    # A new folder for downloads, on the same disk as the data, gone afterwards.
    def with_staging
      staging = File.join(layout.versions, "content-tmp-#{SecureRandom.hex(6)}")
      FileUtils.mkdir_p(staging)
      yield staging
    ensure
      FileUtils.rm_rf(staging)
    end

    def download(downloads, context, cancelled)
      stop_if(cancelled)
      @downloader.with_source(settings.download_source).with_cancel(cancelled).fetch_all(downloads, progress: lambda { |p|
        context.progress(stage: "downloading", files_done: p.files_done, files_total: p.files_total,
                         bytes_done: p.bytes_done, bytes_total: p.bytes_total)
      })
    end

    def plan_content(instance, content, params)
      version_id = params["version_id"]
      raise InvalidRequestError, "\"version_id\" must be a string" unless version_id.nil? || version_id.is_a?(String)

      installed = @content_lock.synchronize { content.identify(modrinth) }
      plan = ContentPlan.new(modrinth: modrinth, minecraft: instance.version, loader: instance.loader["type"], installed: installed)
      plan.add(string_param(params, "project"), version_id)
      refuse_shader_mod(instance, plan.replaced)
      plan
    end

    def plan_data(plan)
      { additions: plan.additions.map do |a|
          { project: a.project, title: a.title, number: a.version["version_number"], type: a.version["version_type"],
            filename: a.file.filename, bytes: a.file.size, from: a.from, needed_by: a.needed_by }
        end,
        replaced: plan.replaced.map { |m| { project: m.project, title: m.label, number: m.number } },
        kept: plan.kept.map { |k| { project: k.mod.project, title: k.mod.label, number: k.mod.number, enabled: k.mod.enabled, other_version_wanted: k.pinned } },
        optional: plan.optional, bytes: plan.bytes }
    end

    def mod_data(instance, mod)
      { project: mod.project, title: mod.label, number: mod.number, filename: mod.filename, bytes: mod.size, from: mod.from,
        enabled: mod.enabled, managed_by_shader: shader_mod?(instance, mod),
        needed_by: content_of(instance).needed_by(mod).map(&:label) }
    end

    def shader_mod?(instance, mod) = Array(instance.shader&.dig("files")).include?(mod.filename)

    # Iris and its Sodium belong to the shader setting, which would lose track of them.
    def refuse_shader_mod(instance, mods)
      mod = mods.find { |m| shader_mod?(instance, m) } or return

      raise InvalidRequestError.new("#{mod.label} was installed by Prepare for shaders. Remove the shader loader there instead.",
                                    code: "managed_by_shader")
    end

    # The Modpack params name, and where it's from: {project:, version:,
    # cached:}, all nil for a file.
    def open_modpack(params, context, cancelled)
      if params["file"]
        file = string_param(params, "file")
        raise InvalidRequestError, "There is no file #{file}" unless File.absolute_path?(file) && File.file?(file)

        return [Modpack.new(file, windows: @platform.windows?), { project: nil, version: nil, cached: nil }]
      end

      project = modrinth.project(string_param(params, "project"))
      raise InvalidRequestError, "#{project['title']} isn't a modpack" unless project["project_type"] == "modpack"

      version = params["version_id"] ? modrinth.version(string_param(params, "version_id")) : Modrinth.pick(modrinth.versions(project["id"]))
      unless version && version["project_id"] == project["id"]
        raise InvalidRequestError.new("#{project['title']} has no such version", code: "no_fitting_version")
      end

      cached = download_modpack(project, version, context, cancelled)
      [Modpack.new(cached, windows: @platform.windows?), { project: project["id"], version: version["id"], cached: cached }]
    end

    # Kept between looking at a pack and importing it, and for a day if it isn't.
    def download_modpack(project, version, context, cancelled)
      file = Modrinth.file(version, project["title"], extension: ".mrpack")
      raise BadResponseError, "Modrinth gives no checksum for #{project['title']}" unless file.sha1

      Dir.glob(File.join(layout.modpack_cache, "*")).each { |old| FileUtils.rm_f(old) if File.mtime(old) < Time.now - 86_400 }
      path = File.join(layout.modpack_cache, "#{file.sha1}.mrpack")
      download([Download.new(url: file.url, path: path, sha1: file.sha1, sha512: file.sha512, size: file.size)], context, cancelled)
      path
    end

    def modpack_data(pack, source)
      { name: pack.name, number: pack.number, summary: pack.summary, minecraft: pack.minecraft,
        loader: pack.loader&.merge("name" => "#{Loaders.name(pack.loader['type'])} #{pack.loader['version']}"),
        files: pack.required.size, bytes: pack.required.sum { |f| f.size || 0 } + pack.override_bytes,
        optional: pack.optional.map { |f| { path: f.path, bytes: f.size } }, override_jars: pack.override_jars,
        project: source[:project], version_id: source[:version] }
    end

    def chosen_optional(pack, wanted)
      return [] if wanted.nil? || wanted == false
      return pack.optional if wanted == true
      raise InvalidRequestError, "\"optional\" must be a list of paths, or true" unless wanted.is_a?(Array)

      wanted.map do |path|
        pack.optional.find { |f| f.path == path } or raise InvalidRequestError, "The modpack has no optional file #{path.inspect}"
      end
    end

    # Writes the new instance's content.json. The names of the mods are nice to
    # have: without Modrinth, content.list finds them later.
    def remember_pack(path, game_dir, pack, source, files)
      content = Content.new(path, game_dir)
      ids = files.to_h { |f| [f.path, f.modrinth_ids] }
      mods = content.mods.map { |m| ids[m.path] ? m.with(from: "pack", project: ids[m.path][0], version: ids[m.path][1]) : m.with(from: "pack") }
      about = { "name" => pack.name, "number" => pack.number, "project" => source[:project], "version" => source[:version] }
      content.record(mods, pack: about)
      content.identify(modrinth)
    rescue HttpError, BadResponseError
      nil
    end

    # The game folder +instance+ would play in with +folder+ ("custom":
    # +custom_folder+, or the one it has), and what copying its worlds there takes.
    def folder_plan(instance, folder, custom_folder)
      custom = custom_folder.nil? || custom_folder == "" ? instance.custom_folder : custom_folder
      if folder == "custom" && !(custom.is_a?(String) && File.absolute_path?(custom))
        raise InvalidRequestError, "Type the game folder to use, e.g. #{Instances::EXAMPLES.fetch('custom_folder')}"
      end

      target = instance.with(folder: folder, custom_folder: custom).game_dir(layout)
      WorldCopy.plan(instance.game_dir(layout), target,
                     played_with_mods: instance.played_with_mods && instance.folder != "shared")
    rescue SystemCallError => e
      raise CopyError, "The worlds in #{instance.game_dir(layout)} can't be read (#{e.message})"
    end

    # Copies the worlds of +plan+ for +instance+. Refused while a game plays
    # in either folder; while copying, no game can start in them.
    def copy_worlds(instance, plan, params, context, cancelled)
      resolutions = params.fetch("resolutions", {})
      raise InvalidRequestError, "\"resolutions\" must be an object" unless resolutions.is_a?(Hash)
      return { backups: [], renamed: {} } if plan.worlds.empty?

      dirs = [plan.from, plan.to]
      @lock.synchronize do
        playing = instances.all.find { |i| @running.include?(i.id) && dirs.include?(File.expand_path(i.game_dir(layout))) }
        if playing
          raise InvalidRequestError.new("#{playing.name} is playing in #{File.expand_path(playing.game_dir(layout))}; " \
                                        "close the game first", code: "instance_running")
        end

        dirs.each { |d| @busy_dirs[d] = "#{instance.name}'s worlds are being copied" }
      end
      begin
        WorldCopy.new.run(plan, resolutions: resolutions, progress: ->(**data) { context.progress(**data) },
                                cancelled: cancelled)
      ensure
        @lock.synchronize { dirs.each { |d| @busy_dirs.delete(d) } }
      end
    end

    def folder_param(params)
      folder = params["folder"]
      return folder if Instances::FOLDERS.include?(folder)

      raise InvalidRequestError, "\"folder\" must be one of #{Instances::FOLDERS.join(', ')}"
    end

    def prepare_iris(instance, wanted, params, context, cancelled)
      shaders_client = Shaders.new(http: http, layout: layout, patcher: @shader_patcher)
      loader_type = instance.loader ? instance.loader["type"] : Shaders::DEFAULT_IRIS_LOADER
      present = instance.loader && instance.folder != "shared" ? iris_mods(instance) : {}
      return adopt_iris(instance, present) if wanted.nil? && present[Modrinth::IRIS_ID] && present[Modrinth::SODIUM_ID]

      iris_plan = shaders_client.iris_downloads(instance.version, loader_type, wanted, sodium: present[Modrinth::SODIUM_ID]&.version)
      loader = instance.loader || { "type" => loader_type,
                                    "version" => Loaders.new(http: http, layout: layout).latest(loader_type, instance.version) }
      folder = instance.folder == "shared" ? "own" : instance.folder
      target_game_dir = instance.with(folder: folder).game_dir(layout)

      install(instance.version, context, loader: loader, game_dir: target_game_dir, java_path: instance.java_path)
      raise CancelledError, "Preparing #{instance.name} for shaders was cancelled. Nothing was changed." if cancelled.call

      staging = File.join(layout.versions, "shader-tmp-#{SecureRandom.hex(6)}")
      begin
        FileUtils.mkdir_p(staging)
        context.progress(stage: "shader")
        downloads = iris_plan[:files].map do |f|
          Download.new(url: f[:url], path: File.join(staging, f[:filename]), sha1: f[:sha1], size: f[:size])
        end
        @downloader.with_source(settings.download_source).fetch_all(downloads, progress: lambda { |p|
          context.progress(stage: "downloading", files_done: p.files_done, files_total: p.files_total,
                           bytes_done: p.bytes_done, bytes_total: p.bytes_total)
        })
        raise CancelledError, "Preparing #{instance.name} for shaders was cancelled. Nothing was changed." if cancelled.call

        result = { backups: [], renamed: {} }
        result = copy_worlds(instance, folder_plan(instance, folder, nil), params, context, cancelled) if folder != instance.folder

        remove_other_iris(instance, target_game_dir, iris_plan)
        mods_dir = File.join(target_game_dir, "mods")
        FileUtils.mkdir_p(mods_dir)
        new_files = iris_plan[:files].map { |f| f[:filename] }
        new_files.each { |name| FileUtils.mv(File.join(staging, name), File.join(mods_dir, name)) }
        if instance.shader&.dig("type") == "iris"
          stale = Array(instance.shader["files"]) - new_files
          remove_shader_jars(instance.with(folder: folder), stale)
        end
        FileUtils.mkdir_p(File.join(target_game_dir, "shaderpacks"))

        shader = { "type" => "iris", "version" => iris_plan[:version], "files" => new_files }
        updated = @lock.synchronize { instances.set_shader(instance.id, shader, folder: folder, loader: loader) }
        { instance: instance_data(updated), backups: result[:backups], renamed: result[:renamed] }
      ensure
        FileUtils.rm_rf(staging)
      end
    end

    # The turned-on Iris and Sodium that came another way (a modpack, the
    # player) than the shader setting: {project id => Mod}.
    def iris_mods(instance)
      content = content_of(instance)
      mods = begin
        @content_lock.synchronize { content.identify(modrinth) }
      rescue HttpError, BadResponseError
        content.mods
      end
      mods.select { |m| m.enabled && [Modrinth::IRIS_ID, Modrinth::SODIUM_ID].include?(m.project) && !shader_mod?(instance, m) }
          .to_h { |m| [m.project, m] }
    end

    # A modpack's Iris and Sodium fit its other mods; newer ones may not. So
    # they are used as they are, and stay the pack's: no "files" of ours.
    def adopt_iris(instance, present)
      FileUtils.mkdir_p(File.join(instance.game_dir(layout), "shaderpacks"))
      shader = { "type" => "iris", "version" => present[Modrinth::IRIS_ID].number, "files" => [] }
      updated = @lock.synchronize { instances.set_shader(instance.id, shader, folder: instance.folder) }
      { instance: instance_data(updated), backups: [], renamed: {} }
    end

    # Takes out other copies of what +plan+ installs: the game doesn't start
    # with two.
    def remove_other_iris(instance, game_dir, plan)
      content = Content.new(layout.content_file(instance.id), game_dir)
      names = plan[:files].map { |f| f[:filename] }
      projects = plan[:keeps_sodium] ? [Modrinth::IRIS_ID] : [Modrinth::IRIS_ID, Modrinth::SODIUM_ID]
      @content_lock.synchronize do
        content.mods.each { |mod| content.remove(mod) if projects.include?(mod.project) && !names.include?(mod.filename) }
      end
    end

    def prepare_optifine(instance, wanted, params, context, cancelled)
      if instance.loader
        raise InvalidRequestError.new("OptiFine doesn't work with #{Loaders.name(instance.loader['type'])}. " \
                                      "Use Iris instead, or remove the mod loader first.", code: "incompatible_loader")
      end

      version = wanted || Shaders.new(http: http, layout: layout, patcher: @shader_patcher).latest("optifine", instance.version)
      shader = { "type" => "optifine", "version" => version }
      folder = instance.folder == "shared" ? "own" : instance.folder
      target_game_dir = instance.with(folder: folder).game_dir(layout)

      install(instance.version, context, shader: shader, game_dir: target_game_dir, java_path: instance.java_path)
      raise CancelledError, "Preparing #{instance.name} for shaders was cancelled. Nothing was changed." if cancelled.call

      result = { backups: [], renamed: {} }
      result = copy_worlds(instance, folder_plan(instance, folder, nil), params, context, cancelled) if folder != instance.folder
      FileUtils.mkdir_p(File.join(target_game_dir, "shaderpacks"))

      updated = @lock.synchronize { instances.set_shader(instance.id, shader, folder: folder) }
      { instance: instance_data(updated), backups: result[:backups], renamed: result[:renamed] }
    end

    def remove_shader_jars(instance, files)
      mods_dir = File.join(instance.game_dir(layout), "mods")
      Array(files).each do |name|
        next unless Shaders.safe_filename?(name)

        path = File.join(mods_dir, name)
        FileUtils.rm_f(path)
      end
    end

    def instance_data(instance)
      dirs = layout
      loader = instance.loader&.merge("name" => "#{Loaders.name(instance.loader['type'])} #{instance.loader['version']}")
      shader = instance.shader&.merge("name" => "#{Shaders.name(instance.shader['type'])} #{instance.shader['version']}")
      instance.to_h.merge(game_dir: instance.game_dir(dirs), loader: loader, shader: shader,
                          installed: File.file?(dirs.installed_marker(instance.launch_version_id(dirs))),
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
