# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "errors"
require_relative "json_file"
require_relative "loaders"
require_relative "modrinth"

module MinePractice
  # The mods of one instance. The mods/ folder is the truth, because players
  # put jars there by hand too; content.json next to instance.json remembers
  # where each came from. If that file is lost, everything but the pack and
  # who chose a mod is found again by the files' hashes.
  class Content
    FOLDER = "mods"
    DISABLED = ".disabled"
    FROM = %w[pack player dependency].freeze

    # +path+ is relative to the game folder, without ".disabled". +requires+
    # and +conflicts+ are project ids; +known+ is false until Modrinth was asked.
    Mod = Data.define(:path, :sha1, :size, :mtime, :project, :version, :number, :title, :from, :requires, :conflicts,
                      :known, :enabled) do
      def self.from_file(data)
        return nil unless data.is_a?(Hash) && data["path"].is_a?(String) && data["sha1"].is_a?(String)

        new(path: data["path"], sha1: data["sha1"], size: data["size"], mtime: data["mtime"], project: data["project"],
            version: data["version"], number: data["number"], title: data["title"],
            from: FROM.include?(data["from"]) ? data["from"] : nil, requires: Array(data["requires"]),
            conflicts: Array(data["conflicts"]), known: data["known"] == true, enabled: true)
      end

      def initialize(path:, sha1:, size: nil, mtime: nil, project: nil, version: nil, number: nil, title: nil, from: nil,
                     requires: [], conflicts: [], known: false, enabled: true)
        super
      end

      def filename = File.basename(path)
      def label = title || filename
      def to_file = to_h.except(:enabled).transform_keys(&:to_s)
    end

    attr_reader :pack

    # +file+: content.json; +game_dir+: the folder mods/ is in.
    def initialize(file, game_dir)
      @file = file
      @game_dir = game_dir
      data = JsonFile.read(file)
      data = {} unless data.is_a?(Hash)
      @pack = data["pack"].is_a?(Hash) ? data["pack"] : nil
      @recorded = Array(data["files"]).filter_map { |f| Mod.from_file(f) }.to_h { |mod| [mod.path, mod] }
    end

    def mods_dir = File.join(@game_dir, FOLDER)

    # Every jar in mods/, by title. A jar that didn't change since it was
    # recorded isn't read again.
    def mods
      names = File.directory?(mods_dir) ? Dir.children(mods_dir) : []
      jars = names.select { |n| Modrinth.safe_filename?(n.delete_suffix(DISABLED)) && File.file?(File.join(mods_dir, n)) }
      jars.sort.map { |name| mod_for(name) }.uniq(&:path).sort_by { |m| [m.label.downcase, m.path] }
    end

    # Asks Modrinth about the jars it wasn't asked about, and remembers the
    # answers. Returns #mods.
    def identify(modrinth)
      current = mods
      unknown = current.reject(&:known)
      return current if unknown.empty?

      versions = modrinth.versions_by_sha1(unknown.map(&:sha1))
      projects = modrinth.projects_by_id(versions.values.filter_map { |v| v["project_id"] })
      found = unknown.map { |mod| self.class.describe(mod, versions[mod.sha1], projects) }
      record((current - unknown) + found)
      mods
    end

    # +mod+ with what its Modrinth +version+ says (nil: not on Modrinth).
    def self.describe(mod, version, projects)
      return mod.with(known: true) unless version

      dependencies = Array(version["dependencies"]).select { |d| d.is_a?(Hash) && d["project_id"].is_a?(String) }
      ids = ->(type) { dependencies.select { |d| d["dependency_type"] == type }.map { |d| d["project_id"] }.uniq }
      mod.with(project: version["project_id"], version: version["id"], number: version["version_number"],
               title: projects.dig(version["project_id"], "title") || mod.title,
               requires: ids.call("required"), conflicts: ids.call("incompatible"), known: true)
    end

    # Remembers +mods+ (and nothing else), and the +pack+ they came with.
    def record(mods, pack: @pack)
      @pack = pack
      @recorded = mods.to_h { |mod| [mod.path, mod] }
      JsonFile.write(@file, { "format" => 1, "pack" => pack, "files" => mods.map(&:to_file) })
    end

    # Moves the jars of +added+ ([[Mod, path of the downloaded file]]) into
    # mods/, taking out the +replaced+ mods.
    def add(added, replaced: [])
      FileUtils.mkdir_p(mods_dir)
      kept = mods - replaced
      names = added.map { |mod, _| mod.path }
      clash = kept.find { |mod| names.include?(mod.path) }
      raise InvalidRequestError, "There is already a different #{clash.filename} in the mods folder" if clash

      replaced.each { |mod| delete_file(mod) }
      added.each { |mod, file| FileUtils.mv(file, File.join(@game_dir, mod.path)) }
      record(kept + added.map { |mod, _| stamped(mod) })
    end

    def remove(mod)
      delete_file(mod)
      record(mods)
    end

    def set_enabled(mod, enabled)
      from = file_of(mod)
      to = File.join(@game_dir, enabled ? mod.path : "#{mod.path}#{DISABLED}")
      File.rename(from, to) unless from == to
      record(mods)
    end

    # The mod called +name+: a project id, a file name, or a title in any case.
    def find(name)
      all = mods
      all.find { |m| [m.project, m.filename, m.path].include?(name) } ||
        all.find { |m| m.label.casecmp?(name) || m.filename.casecmp?(name) } or
        raise InvalidRequestError.new("There is no mod #{name.inspect} in this instance", code: "unknown_mod")
    end

    # The turned-on mods that need +mod+.
    def needed_by(mod) = mod.project ? mods.select { |m| m.enabled && m.path != mod.path && m.requires.include?(mod.project) } : []

    private

    def mod_for(name)
      enabled = !name.end_with?(DISABLED)
      path = "#{FOLDER}/#{name.delete_suffix(DISABLED)}"
      stat = File.stat(File.join(mods_dir, name))
      saved = @recorded[path]
      return saved.with(enabled: enabled) if saved && saved.size == stat.size && saved.mtime == stat.mtime.to_i

      sha1 = Digest::SHA1.file(File.join(mods_dir, name)).hexdigest
      base = saved&.sha1 == sha1 ? saved : Mod.new(path: path, sha1: sha1)
      base.with(size: stat.size, mtime: stat.mtime.to_i, enabled: enabled)
    end

    def stamped(mod)
      stat = File.stat(File.join(@game_dir, mod.path))
      mod.with(size: stat.size, mtime: stat.mtime.to_i)
    end

    def file_of(mod) = File.join(@game_dir, mod.enabled ? mod.path : "#{mod.path}#{DISABLED}")
    def delete_file(mod) = FileUtils.rm_f(file_of(mod))
  end

  # Works out what installing a mod brings with it. Changes nothing.
  class ContentPlan
    # +from+: "player" for the mod that was asked for, else "dependency".
    Addition = Data.define(:project, :title, :version, :file, :from, :needed_by)
    # +pinned+: something asked for exactly another version than the installed one.
    Kept = Data.define(:mod, :pinned)

    attr_reader :additions, :replaced, :kept, :optional

    # +installed+: the instance's Mods, already identified.
    def initialize(modrinth:, minecraft:, loader:, installed:)
      @modrinth = modrinth
      @minecraft = minecraft
      @loaders = Modrinth.loaders_for(loader)
      @loader_name = loader
      @installed = installed.select(&:project).to_h { |mod| [mod.project, mod] }
    end

    # Plans +project+ (an id or slug), at +version_id+ or the best version.
    def add(project, version_id = nil)
      @additions = []
      @replaced = []
      @kept = []
      optional = []
      wanted = @modrinth.project(project)
      queue = [[wanted["id"], version_id, nil]]
      seen = {}
      until queue.empty?
        id, pinned, parent = queue.shift
        next if seen[id]

        seen[id] = true
        if (mod = @installed[id])
          next @kept << Kept.new(mod: mod, pinned: !pinned.nil? && pinned != mod.version) if parent
        end

        version = version_for(id, pinned, parent)
        if mod
          next @kept << Kept.new(mod: mod, pinned: false) if mod.version == version["id"]

          @replaced << mod
        end
        dependencies(version).each do |dependency|
          case dependency["dependency_type"]
          when "required" then queue << [project_of(dependency), dependency["version_id"], id]
          when "optional" then optional << project_of(dependency)
          end
        end
        @additions << Addition.new(project: id, title: nil, version: version, from: parent ? "dependency" : "player",
                                   needed_by: parent, file: Modrinth.file(version, id))
      end
      name_everything(wanted, optional.compact.uniq - seen.keys - @installed.keys)
      refuse_conflicts
      self
    end

    def bytes = additions.sum { |a| a.file.size || 0 }

    # A Content::Mod for an addition, as it will be remembered.
    def mod_for(addition)
      mod = Content::Mod.new(path: "#{Content::FOLDER}/#{addition.file.filename}", sha1: addition.file.sha1, from: addition.from)
      Content.describe(mod, addition.version, @projects)
    end

    private

    def dependencies(version)
      Array(version["dependencies"]).select { |d| d.is_a?(Hash) && (d["project_id"].is_a?(String) || d["version_id"].is_a?(String)) }
    end

    # Some dependencies name only a version.
    def project_of(dependency) = dependency["project_id"] || @modrinth.version(dependency["version_id"])["project_id"]

    def version_for(id, pinned, parent)
      version = pinned && @modrinth.version(pinned)
      if version && version["project_id"] != id
        raise InvalidRequestError, "Version #{pinned} belongs to another project"
      end

      version ||= Modrinth.pick(@modrinth.versions(id, minecraft: @minecraft, loaders: @loaders), loaders: @loaders)
      return version if version && fits?(version, exact: parent.nil?)

      wanted_by = parent && title(parent)
      raise InvalidRequestError.new("#{title(id)} has no version for Minecraft #{@minecraft} with #{Loaders.name(@loader_name)}" \
                                    "#{", and #{wanted_by} needs it" if wanted_by}.", code: "no_fitting_version")
    end

    # A version another mod pinned is trusted about Minecraft, not about the loader.
    def fits?(version, exact:)
      (Array(version["loaders"]) & @loaders).any? && (!exact || Array(version["game_versions"]).include?(@minecraft))
    end

    def title(id) = @installed[id]&.title || @modrinth.project(id)["title"] || id

    def name_everything(wanted, optional)
      ids = additions.map(&:project) - [wanted["id"]] + optional
      @projects = { wanted["id"] => wanted }.merge(ids.empty? ? {} : @modrinth.projects_by_id(ids))
      name = ->(id) { @projects.dig(id, "title") || @installed[id]&.label || id }
      @additions = additions.map { |a| a.with(title: name.call(a.project), needed_by: a.needed_by && name.call(a.needed_by)) }
      @optional = optional.map { |id| { project: id, title: name.call(id) } }
    end

    def refuse_conflicts
      new_ids = additions.map(&:project)
      staying = @installed.values.select(&:enabled) - @replaced
      additions.each do |a|
        conflicts = dependencies(a.version).select { |d| d["dependency_type"] == "incompatible" && d["version_id"].nil? }
                                           .map { |d| d["project_id"] }
        other = additions.find { |b| conflicts.include?(b.project) }&.title || staying.find { |m| conflicts.include?(m.project) }&.label
        conflict(a.title, other) if other
      end
      mod = staying.find { |m| (m.conflicts & new_ids).any? }
      conflict(mod.label, additions.find { |a| mod.conflicts.include?(a.project) }.title) if mod
    end

    def conflict(one, other)
      raise InvalidRequestError.new("#{one} doesn't work together with #{other}.", code: "incompatible_mods")
    end
  end
end
