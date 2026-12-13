# frozen_string_literal: true

require "fileutils"
require "time"
require_relative "errors"
require_relative "json_file"

module MinePractice
  # An instance: a name, a Minecraft version, and the game folder it plays in.
  #
  # By default every instance plays in the shared game folder (Layout#game_dir),
  # so worlds and options carry over between versions, as in the official
  # launcher. An instance can instead get its own folder inside its instance
  # directory ("own"), or use any folder the player names ("custom"). It can
  # also name a Java executable to use instead of the one Mojang picks.
  Instance = Data.define(:id, :name, :version, :folder, :custom_folder, :java_path, :created_at, :last_played_at) do
    def self.from_file(id, data)
      new(id: id, name: data.fetch("name"), version: data.fetch("version"),
          folder: data.fetch("folder", "shared"), custom_folder: data["custom_folder"],
          java_path: data["java_path"], created_at: data["created_at"], last_played_at: data["last_played_at"])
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
    # Folder names Windows doesn't allow.
    RESERVED = /\A(con|prn|aux|nul|com\d|lpt\d)\z/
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
      ids.filter_map { |id| load(id) }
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
                              custom_folder: nil, java_path: nil, created_at: now, last_played_at: nil)
      save(instance)
    end

    # +changes+: any of "name", "version", "folder", "custom_folder",
    # "java_path". An empty or null java_path means "the Java Mojang picks".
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
        else raise InvalidRequestError, "instances can't change #{key.inspect}"
        end
      end
      updated = instance.with(**values)
      if updated.folder == "custom" && updated.custom_folder.nil?
        raise InvalidRequestError, "Type the game folder to use, e.g. #{EXAMPLES.fetch('custom_folder')}"
      end
      if updated.java_path && !File.file?(updated.java_path)
        raise InvalidRequestError, "There is no Java at #{updated.java_path}"
      end

      save(updated)
    end

    def played(instance) = save(instance.with(last_played_at: now))

    # Removes the instance and everything in its instance directory, which
    # includes its own game folder if it has one. The shared folder and custom
    # folders are never touched: they may hold other instances' worlds.
    def delete(id)
      instance = find(id)
      FileUtils.rm_rf(@layout.instance_dir(instance.id))
      instance
    end

    private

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
