# frozen_string_literal: true

require "fileutils"
require "securerandom"
require "time"
require_relative "errors"
require_relative "json_file"
require_relative "loaders"
require_relative "shaders"

module MinePractice
  # An instance: a name, a Minecraft version, and the game folder it plays in.
  #
  # By default every instance plays in the shared game folder (Layout#game_dir),
  # so worlds and options carry over between versions, as in the official
  # launcher. An instance can instead get its own folder inside its instance
  # directory ("own"), or use any folder the player names ("custom"). It can
  # also name a Java executable to use instead of the one Mojang picks.
  #
  # An instance prepared for mods has a +loader+ ({"type" => "fabric",
  # "version" => "0.16.9"}) and never plays in the shared folder.
  # +played_with_mods+ is set the first time it plays with a loader and
  # never cleared: its worlds may need mods from then on.
  Instance = Data.define(:id, :name, :version, :folder, :custom_folder, :java_path, :created_at, :last_played_at,
                         :loader, :played_with_mods, :shader) do
    def self.from_file(id, data)
      new(id: id, name: data.fetch("name"), version: data.fetch("version"),
          folder: data.fetch("folder", "shared"), custom_folder: data["custom_folder"],
          java_path: data["java_path"], created_at: data["created_at"], last_played_at: data["last_played_at"],
          loader: Instance.loader_from(data["loader"]), played_with_mods: data["played_with_mods"] == true,
          shader: Instance.shader_from(data["shader"]))
    end

    # A saved loader, or nil if there is none or it can't be read.
    def self.loader_from(value)
      return nil unless value.is_a?(Hash) && Loaders::IDS.include?(value["type"]) &&
                        value["version"].is_a?(String) && !value["version"].empty?

      { "type" => value["type"], "version" => value["version"] }
    end

    # A saved shader loader, or nil if there is none or it can't be read.
    def self.shader_from(value)
      return nil unless value.is_a?(Hash) && Shaders::IDS.include?(value["type"]) &&
                        value["version"].is_a?(String) && !value["version"].empty?

      result = { "type" => value["type"], "version" => value["version"] }
      if value["type"] == "iris"
        result["files"] = Array(value["files"]).select { |f| Shaders.safe_filename?(f) }
      end
      result
    end

    # The id of the version this instance launches: the Minecraft version,
    # or with a mod loader / OptiFine, our id for that version of it.
    def launch_version_id(layout)
      if loader
        layout.loader_version_id(loader["type"], version, loader["version"])
      elsif shader && shader["type"] == "optifine"
        layout.loader_version_id("optifine", version, shader["version"])
      else
        version
      end
    end

    def game_dir(layout)
      case folder
      when "own" then layout.instance_game_dir(id)
      when "custom" then custom_folder
      else layout.game_dir
      end
    end

    def to_file = to_h.except(:id).transform_keys(&:to_s)
  end

  # The instances in the data dir: instances/<id>/instance.json each. Not
  # thread-safe; the Api serializes changes.
  class Instances
    FOLDERS = %w[shared own custom].freeze
    MAX_NAME = 40
    STAGING_PREFIX = ".importing-"
    STAGING_MAX_AGE = 24 * 60 * 60
    # Folder names Windows doesn't allow.
    RESERVED = /\A(con|prn|aux|nul|com\d|lpt\d)\z/
    SHARED_WITH_MODS = "Instances with mods need a game folder of their own"
    SHARED_WITH_SHADERS = "Instances with shaders need a game folder of their own"
    LABELS = { "java_path" => "Java path", "custom_folder" => "game folder" }.freeze
    EXAMPLES = if Gem.win_platform?
                 { "java_path" => 'C:\Program Files\Java\jdk-21\bin\javaw.exe', "custom_folder" => 'D:\Minecraft' }
               else
                 { "java_path" => "/usr/lib/jvm/java-21-openjdk/bin/java", "custom_folder" => "/home/you/minecraft" }
               end.freeze

    def initialize(layout)
      @layout = layout
    end

    # Every instance, most recently played first, then newest first. Ties
    # (times only have whole seconds) go by id, so the order never changes.
    def all
      ids = Dir.exist?(@layout.instances) ? Dir.children(@layout.instances) : []
      ids.reject { |id| id.start_with?(STAGING_PREFIX) }.filter_map { |id| load(id) }
         .sort { |a, b| [b.last_played_at || "", b.created_at || "", a.id] <=> [a.last_played_at || "", a.created_at || "", b.id] }
    end

    # The instance with this id, or else with this name (names are unique).
    # Raises InvalidRequestError if there is none.
    def find(id_or_name)
      list = all
      list.find { |i| i.id == id_or_name } || list.find { |i| i.name == id_or_name } or
        raise InvalidRequestError, "there is no instance #{id_or_name.inspect}"
    end

    def create(name:, version:)
      name = check_unique_name(name)
      instance = Instance.new(id: unique_id(name), name: name, version: version, folder: "shared",
                              custom_folder: nil, java_path: nil, created_at: now, last_played_at: nil,
                              loader: nil, played_with_mods: false, shader: nil)
      save(instance)
    end

    # Raises InvalidRequestError if a new instance can't be called +name+.
    def check_new_name(name) = check_unique_name(name)

    # +name+, or as much of it as fits, with a number if it's taken.
    def free_name(name)
      base = name.gsub(/[[:cntrl:]]+/, " ").strip
      base = "Modpack" if base.empty?
      taken = all.map(&:name)
      (1..).each do |n|
        suffix = n == 1 ? "" : " #{n}"
        candidate = base[0, MAX_NAME - suffix.length].strip + suffix
        return candidate unless taken.include?(candidate)
      end
    end

    # A folder to build a new instance in, which #adopt turns into one. Old
    # ones, left by a crash, are removed; a recent one may belong to another
    # copy of the launcher that is still at work.
    def staging_dir
      Dir.glob(File.join(@layout.instances, "#{STAGING_PREFIX}*"), File::FNM_DOTMATCH).each do |dir|
        FileUtils.rm_rf(dir) if File.mtime(dir) < Time.now - STAGING_MAX_AGE
      end
      File.join(@layout.instances, "#{STAGING_PREFIX}#{SecureRandom.hex(6)}").tap { |dir| FileUtils.mkdir_p(dir) }
    end

    # Makes the instance built in +staging+ (its game folder is game/ in
    # there) real, all at once.
    def adopt(staging, name:, version:, loader:)
      name = check_unique_name(name)
      saved_loader = loader && (Instance.loader_from(loader) || raise(ArgumentError, "bad loader"))
      instance = Instance.new(id: unique_id(name), name: name, version: version, folder: "own", custom_folder: nil,
                              java_path: nil, created_at: now, last_played_at: nil, loader: saved_loader,
                              played_with_mods: false, shader: nil)
      JsonFile.write(File.join(staging, "instance.json"), instance.to_file)
      File.rename(staging, @layout.instance_dir(instance.id))
      instance
    end

    # +changes+: any of "name", "version", "folder", "custom_folder",
    # "java_path", and "loader" (only null: removes the loader; a loader is
    # added by Api#instances_prepare_mods). An empty or null java_path means
    # "the Java Mojang picks". With a loader, the shared folder and another
    # Minecraft version are refused.
    def update(id, changes)
      instance = find(id)
      values = {}
      changes.each do |key, value|
        case key
        when "name" then values[:name] = check_unique_name(value, except: instance.id)
        when "version" then values[:version] = check_string(key, value)
        when "folder"
          raise InvalidRequestError, "\"folder\" must be one of #{FOLDERS.join(', ')}" unless FOLDERS.include?(value)

          values[:folder] = value
        when "custom_folder" then values[:custom_folder] = optional_path(key, value)
        when "java_path" then values[:java_path] = optional_path(key, value)
        when "loader"
          raise InvalidRequestError, "A mod loader is added by preparing the instance for mods" unless value.nil?

          values[:loader] = nil
          values[:shader] = nil if instance.shader&.dig("type") == "iris"
        when "shader"
          raise InvalidRequestError, "A shader loader is added by preparing the instance for shaders" unless value.nil?

          values[:shader] = nil
        else raise InvalidRequestError, "instances can't change #{key.inspect}"
        end
      end
      updated = instance.with(**values)
      check_loader_rules(instance, updated)
      if updated.folder == "custom" && updated.custom_folder.nil?
        raise InvalidRequestError, "Type the game folder to use, e.g. #{EXAMPLES.fetch('custom_folder')}"
      end
      if updated.java_path && !File.file?(updated.java_path)
        raise InvalidRequestError, "There is no Java at #{updated.java_path}"
      end

      save(updated)
    end

    def played(instance)
      save(instance.with(last_played_at: now,
                         played_with_mods: instance.played_with_mods || !instance.loader.nil? || !instance.shader.nil?))
    end

    # Saves the instance with a mod loader, and plays it in +folder+ (never
    # the shared one).
    def set_loader(id, loader, folder:)
      raise InvalidRequestError, SHARED_WITH_MODS if folder == "shared"

      instance = find(id)
      saved_loader = Instance.loader_from(loader) || raise(ArgumentError, "bad loader")
      if instance.shader&.dig("type") == "optifine"
        raise InvalidRequestError.new("OptiFine doesn't work with #{Loaders.name(saved_loader['type'])}. " \
                                      "Remove OptiFine first, or use Iris instead.", code: "incompatible_loader")
      end

      save(instance.with(loader: saved_loader, folder: folder))
    end

    # Saves the instance with a shader loader, and plays it in +folder+ (never
    # the shared one). +loader+ keeps the current mod loader when :keep.
    def set_shader(id, shader, folder:, loader: :keep)
      raise InvalidRequestError, SHARED_WITH_SHADERS if folder == "shared"

      instance = find(id)
      saved_shader = Instance.shader_from(shader) || raise(ArgumentError, "bad shader")
      next_loader = loader == :keep ? instance.loader : (loader && (Instance.loader_from(loader) || raise(ArgumentError, "bad loader")))
      if saved_shader["type"] == "optifine" && next_loader
        raise InvalidRequestError.new("OptiFine doesn't work with #{Loaders.name(next_loader['type'])}. " \
                                      "Use Iris instead, or remove the mod loader first.", code: "incompatible_loader")
      end

      save(instance.with(loader: next_loader, shader: saved_shader, folder: folder))
    end

    # Removes the instance and everything in its instance directory, which
    # includes its own game folder if it has one. The shared folder and custom
    # folders are never touched: they may hold other instances' worlds.
    def delete(id)
      instance = find(id)
      FileUtils.rm_rf(@layout.instance_dir(instance.id))
      instance
    end

    private

    def check_loader_rules(before, after)
      if after.loader
        raise InvalidRequestError, SHARED_WITH_MODS if after.folder == "shared"
        if after.version != before.version
          raise InvalidRequestError, "Remove the mod loader first, or prepare the instance again for the new version: " \
                                     "mods are made for one Minecraft version"
        end
      end
      return unless after.shader

      raise InvalidRequestError, SHARED_WITH_SHADERS if after.folder == "shared"
      if after.version != before.version
        raise InvalidRequestError, "Remove the shader loader first, or prepare the instance again for the new version: " \
                                   "shaders are made for one Minecraft version"
      end
      if after.shader["type"] == "optifine" && after.loader
        raise InvalidRequestError.new("OptiFine doesn't work with #{Loaders.name(after.loader['type'])}. " \
                                      "Use Iris instead, or remove the mod loader first.", code: "incompatible_loader")
      end
    end

    def load(id)
      data = JsonFile.read(@layout.instance_file(id))
      return nil unless data.is_a?(Hash)

      Instance.from_file(id, data)
    rescue KeyError
      nil
    end

    def save(instance)
      JsonFile.write(@layout.instance_file(instance.id), instance.to_file)
      instance
    end

    def now = Time.now.utc.iso8601

    def check_string(key, value)
      raise InvalidRequestError, "#{key.inspect} must be a non-empty string" unless value.is_a?(String) && !value.empty?

      value
    end

    def check_name(value)
      name = value.is_a?(String) ? value.strip : ""
      if name.empty? || name.length > MAX_NAME || name.match?(/[[:cntrl:]]/)
        raise InvalidRequestError, "an instance name is 1 to #{MAX_NAME} characters"
      end

      name
    end

    def check_unique_name(value, except: nil)
      name = check_name(value)
      if all.any? { |i| i.name == name && i.id != except }
        raise InvalidRequestError, "You already have an instance called #{name}. Pick another name."
      end

      name
    end

    def optional_path(key, value)
      return nil if value.nil? || value == ""
      raise InvalidRequestError, "#{key.inspect} must be a string" unless value.is_a?(String)
      unless File.absolute_path?(value)
        raise InvalidRequestError, "The #{LABELS.fetch(key)} must be a full path, e.g. #{EXAMPLES.fetch(key)}"
      end

      value
    end

    # A folder name from the instance name: lowercase letters, digits, dots,
    # dashes and underscores; "-2", "-3", ... if it's taken.
    def unique_id(name)
      base = name.downcase.gsub(/[^a-z0-9._-]+/, "-").gsub(/\A[-.]+|[-.]+\z/, "")[0, MAX_NAME]
      base = "instance" if base.empty?
      base = "#{base}-instance" if base.match?(RESERVED)
      id = base
      n = 1
      id = "#{base}-#{n += 1}" while File.exist?(@layout.instance_dir(id))
      id
    end
  end
end
