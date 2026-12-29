# frozen_string_literal: true

require "rbconfig"

module MinePractice
  # Where the launcher keeps its data (versions, libraries, assets, settings).
  #
  # MINEPRACTICE_HOME overrides the default, which is:
  # - Windows: %APPDATA%\.minepractice
  # - macOS:   ~/Library/Application Support/minepractice
  # - other:   $XDG_DATA_HOME/minepractice, or ~/.local/share/minepractice
  module Paths
    module_function

    def data_dir(env: ENV, host_os: RbConfig::CONFIG["host_os"])
      return env["MINEPRACTICE_HOME"] unless blank?(env["MINEPRACTICE_HOME"])

      home = env["HOME"] || Dir.home
      case host_os
      when /mswin|mingw|cygwin/
        File.join(env["APPDATA"] || File.join(home, "AppData", "Roaming"), ".minepractice")
      when /darwin/
        File.join(home, "Library", "Application Support", "minepractice")
      else
        xdg = blank?(env["XDG_DATA_HOME"]) ? File.join(home, ".local", "share") : env["XDG_DATA_HOME"]
        File.join(xdg, "minepractice")
      end
    end

    def blank?(value)
      value.nil? || value.empty?
    end

    # The folders inside the data dir. Laid out like Mojang's .minecraft, so
    # anyone who knows that layout can find their way around.
    Layout = Data.define(:root) do
      def versions = File.join(root, "versions")
      # Our own id for a mod loader's version of a Minecraft version, e.g.
      # "1.21.4-fabric-0.16.9". Its profile is saved as that version's file.
      def loader_version_id(type, minecraft, loader) = "#{minecraft}-#{type}-#{loader}"
      # The loader versions a mod loader has, as last fetched.
      def loader_cache(type) = File.join(versions, "loaders-#{type}.json")
      # The shader loader versions last fetched (keyed by Minecraft version / loader).
      def shader_cache(type) = File.join(versions, "shaders-#{type}.json")
      def version_dir(id) = File.join(versions, id)
      def version_json(id) = File.join(version_dir(id), "#{id}.json")
      def client_jar(id) = File.join(version_dir(id), "#{id}.jar")
      def natives_dir(id) = File.join(version_dir(id), "natives")
      # Written last by a fully completed install; its absence means "not (fully) installed".
      def installed_marker(id) = File.join(version_dir(id), "installed.json")
      def libraries = File.join(root, "libraries")
      def assets = File.join(root, "assets")
      def asset_index(id) = File.join(assets, "indexes", "#{id}.json")
      def asset_object(hash) = File.join(assets, "objects", hash[0, 2], hash)
      def virtual_assets(id) = File.join(assets, "virtual", id)
      def log_config(id) = File.join(assets, "log_configs", id)
      def runtimes = File.join(root, "runtimes")
      def runtime_dir(component) = File.join(runtimes, component)
      # Mojang's version list as last fetched, so the list works offline.
      def version_manifest_cache = File.join(versions, "version_manifest_v2.json")
      # The game folder (saves, options, resource packs) every instance uses
      # unless it is given one of its own. Version 0.1 used it for everything.
      def game_dir = File.join(root, "game")
      def instances = File.join(root, "instances")
      def instance_dir(id) = File.join(instances, id)
      def instance_file(id) = File.join(instance_dir(id), "instance.json")
      # What is known about the instance's mods, and the modpack it came from.
      def content_file(id) = File.join(instance_dir(id), "content.json")
      # Modpacks between looking at one and importing it.
      def modpack_cache = File.join(root, "modpacks")
      # An instance's own game folder, when it doesn't share game_dir.
      def instance_game_dir(id) = File.join(instance_dir(id), "game")
      def settings_file = File.join(root, "settings.json")
      # What the command line remembers between runs (the PATH question's answer).
      def cli_file = File.join(root, "cli.json")
      # Skin-server accounts, with their tokens.
      def accounts_file = File.join(root, "accounts.json")
      # Each account's skin, and the picture of its face made from it.
      def skins = File.join(root, "skins")
      def skin_file(account_id) = File.join(skins, "#{account_id}.png")
      def face_file(account_id) = File.join(skins, "#{account_id}-face.png")
      # authlib-injector, which points the game at a skin server.
      def authlib_injector = File.join(root, "authlib-injector")
      def logs = File.join(root, "logs")
      # What the game of one instance printed in its last run.
      def game_log(instance_id) = File.join(logs, "#{instance_id}.log")
    end
  end
end
