# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "uri"
require_relative "downloader"
require_relative "errors"
require_relative "json_file"
require_relative "loaders"
require_relative "zip_reader"

module MinePractice
  # The shader loaders MinePractice can install:
  # - Iris (+ Sodium) through Modrinth's API v2, running on Fabric or Quilt.
  # - OptiFine through BMCLAPI, patching the vanilla profile with launchwrapper
  #   and optifine.Patcher (no ad-redirect download pages).
  class Shaders
    Build = Data.define(:type, :version, :stable)
    Type = Data.define(:id, :name)

    TYPES = [
      Type.new(id: "iris", name: "Iris"),
      Type.new(id: "optifine", name: "OptiFine"),
    ].freeze
    IDS = TYPES.map(&:id).freeze

    MODRINTH_API = "https://api.modrinth.com/v2"
    MODRINTH_SODIUM_ID = "AANobbMI"
    OPTIFINE_API = "https://bmclapi2.bangbang93.com/optifine"
    DEFAULT_IRIS_LOADER = "fabric"

    def self.type(id)
      TYPES.find { |t| t.id == id } or
        raise InvalidRequestError, "\"shader\" must be one of #{IDS.join(', ')}"
    end

    def self.name(id) = type(id).name

    # Safe single file name check for managed mod jars.
    def self.safe_filename?(name)
      name.is_a?(String) && !name.empty? && name == File.basename(name) &&
        !name.include?("/") && !name.include?("\\") && name.end_with?(".jar")
    end

    # +http+: a Http/SourcedHttp (or fake in tests).
    # +layout+: where the lists are saved for offline use; nil saves nothing.
    # +patcher+: callable (java_path, installer_jar, vanilla_jar, output_jar) for OptiFine Patcher.
    def initialize(http:, layout: nil, patcher: nil)
      @http = http
      @layout = layout
      @patcher = patcher || method(:run_optifine_patcher)
    end

    # Every shader loader and its versions for Minecraft +minecraft+ (and an
    # optional active mod +loader+ type such as "fabric" or "quilt"):
    #
    #   {shaders: [{type:, name:, available:, reason:, reason_code:, latest:, versions: [Build]}],
    #    all: [{type:, name:, version:, stable:, rank:}], cached:}
    #
    # Raises HttpError if every reachable shader loader failed and nothing was saved.
    def list(minecraft, loader: nil)
      errors = []
      attempted = 0
      cached = false
      shaders = TYPES.map do |type|
        if type.id == "optifine" && loader
          { type: type.id, name: type.name, available: false, latest: nil, versions: [],
            reason: incompatible_reason(loader), reason_code: "incompatible_loader" }
        else
          attempted += 1
          entry = shader_entry(type, minecraft, loader: loader)
          cached ||= entry.delete(:cached)
          entry
        end
      rescue HttpError => e
        errors << e
        { type: type.id, name: type.name, available: false, latest: nil, versions: [],
          reason: "#{type.name}'s server can't be reached: #{e.message}", reason_code: "unreachable" }
      end
      raise errors.first if attempted.positive? && errors.size == attempted

      { shaders: shaders, all: taking_turns(shaders), cached: cached }
    end

    # The latest stable version of +type+ for +minecraft+ (and optional +loader+).
    # Raises InvalidRequestError (no_shader_build or incompatible_loader) if unavailable.
    def latest(type, minecraft, loader: nil)
      kind = self.class.type(type)
      if kind.id == "optifine" && loader
        raise InvalidRequestError.new(incompatible_reason(loader), code: "incompatible_loader")
      end

      entry = shader_entry(kind, minecraft, loader: loader)
      raise no_build(entry[:reason]) unless entry[:available] && entry[:latest]

      entry[:latest]
    end

    # Resolves the Modrinth download descriptors for Iris and its companion
    # Sodium jar on +minecraft+ and +loader_type+ ("fabric" or "quilt").
    # Returns { version:, files: [{ filename:, url:, sha1:, size: }] }.
    def iris_downloads(minecraft, loader_type, version = nil)
      entries = fetch_iris_entries(minecraft, loader_type)
      iris = pick_iris_entry(entries, minecraft, loader_type, version)
      iris_file = primary_file(iris, "Iris")
      sodium = resolve_sodium_entry(iris, minecraft, loader_type)
      sodium_file = primary_file(sodium, "Sodium")
      { version: iris.fetch("version_number"), files: [iris_file, sodium_file] }
    end

    # Download URL for an OptiFine installer jar via BMCLAPI.
    def optifine_download_url(minecraft, version)
      of_type, patch = split_optifine_version(version)
      "#{OPTIFINE_API}/#{esc(minecraft)}/#{esc(of_type)}/#{esc(patch)}"
    end

    # Builds (or reuses) an OptiFine version profile JSON under +id+ using an
    # already-downloaded +installer_jar+ and +vanilla_jar+.
    def build_optifine_profile(installer_jar:, vanilla_jar:, java_path:, minecraft:, version:, id:, layout:)
      profile_path = layout.version_json(id)
      saved = JsonFile.read(profile_path)
      return saved if saved.is_a?(Hash) && saved["id"] == id

      zip = ZipReader.new(installer_jar)
      entry_names = zip.entries.map(&:name)
      libraries = [optifine_launchwrapper_library(zip, entry_names, layout)]

      out_dir = File.join(layout.libraries, "optifine", "OptiFine", "#{minecraft}_#{version}")
      FileUtils.mkdir_p(out_dir)
      output_jar = File.join(out_dir, "OptiFine-#{minecraft}_#{version}.jar")
      if entry_names.include?("optifine/Patcher.class")
        @patcher.call(java_path, installer_jar, vanilla_jar, output_jar)
      else
        FileUtils.cp(installer_jar, output_jar)
      end
      libraries << { "name" => "optifine:OptiFine:#{minecraft}_#{version}", "local" => true }

      profile = {
        "id" => id,
        "inheritsFrom" => minecraft,
        "mainClass" => "net.minecraft.launchwrapper.Launch",
        "libraries" => libraries,
        "arguments" => { "game" => ["--tweakClass", "optifine.OptiFineTweaker"] },
      }
      JsonFile.write(profile_path, profile)
      profile
    end

    private

    def shader_entry(type, minecraft, loader: nil)
      builds, cached = fetch_or_saved(type, minecraft, loader: loader)
      latest = (builds.find(&:stable) || builds.first)&.version
      reason = builds.empty? ? "#{type.name} has no build for #{minecraft} yet." : nil
      { type: type.id, name: type.name, available: !builds.empty?, reason: reason,
        reason_code: builds.empty? ? "no_build" : nil, latest: latest, versions: builds, cached: cached }
    end

    def fetch_or_saved(type, minecraft, loader: nil)
      key = type.id == "iris" ? "#{minecraft}:#{loader || DEFAULT_IRIS_LOADER}" : minecraft
      begin
        builds = type.id == "iris" ? fetch_iris_builds(minecraft, loader || DEFAULT_IRIS_LOADER) : fetch_optifine_builds(minecraft)
      rescue HttpError
        saved = @layout && JsonFile.read(@layout.shader_cache(type.id))
        list = saved.is_a?(Hash) ? saved[key] : nil
        raise unless list.is_a?(Array)

        return [list.filter_map { |e| saved_build(type, e) }, true]
      end
      if @layout
        cache = JsonFile.read(@layout.shader_cache(type.id))
        cache = {} unless cache.is_a?(Hash)
        cache[key] = builds.map { |b| { "version" => b.version, "stable" => b.stable } }
        JsonFile.write(@layout.shader_cache(type.id), cache)
      end
      [builds, false]
    end

    def fetch_iris_builds(minecraft, loader_type)
      fetch_iris_entries(minecraft, loader_type).filter_map do |entry|
        next unless entry.is_a?(Hash) && entry["version_number"].is_a?(String)

        Build.new(type: "iris", version: entry["version_number"], stable: entry["version_type"] == "release")
      end
    end

    def fetch_iris_entries(minecraft, loader_type)
      query = URI.encode_www_form(game_versions: JSON.generate([minecraft]), loaders: JSON.generate([loader_type]))
      data = @http.get_json("#{MODRINTH_API}/project/iris/version?#{query}")
      raise BadResponseError, "Modrinth's Iris version list isn't a list" unless data.is_a?(Array)

      data
    end

    def fetch_sodium_entries(minecraft, loader_type)
      query = URI.encode_www_form(game_versions: JSON.generate([minecraft]), loaders: JSON.generate([loader_type]))
      data = @http.get_json("#{MODRINTH_API}/project/sodium/version?#{query}")
      raise BadResponseError, "Modrinth's Sodium version list isn't a list" unless data.is_a?(Array)

      data
    end

    def fetch_optifine_builds(minecraft)
      data = @http.get_json("#{OPTIFINE_API}/#{esc(minecraft)}")
      raise BadResponseError, "OptiFine's version list isn't a list" unless data.is_a?(Array)

      data.filter_map do |entry|
        next unless entry.is_a?(Hash) && entry["type"].is_a?(String) && entry["patch"].is_a?(String)

        version = "#{entry['type']}_#{entry['patch']}"
        stable = !entry["patch"].downcase.include?("pre")
        Build.new(type: "optifine", version: version, stable: stable)
      end.reverse
    end

    def pick_iris_entry(entries, minecraft, loader_type, version)
      valid = entries.select { |e| e.is_a?(Hash) && e["version_number"].is_a?(String) }
      entry = if version
                valid.find { |e| e["version_number"] == version }
              else
                valid.find { |e| e["version_type"] == "release" } || valid.first
              end
      return entry if entry

      if version
        raise no_build("Iris has no version #{version} for Minecraft #{minecraft} (#{loader_type}).")
      end

      raise no_build("Iris has no build for Minecraft #{minecraft} (#{loader_type}) yet.")
    end

    def resolve_sodium_entry(iris_entry, minecraft, loader_type)
      dep = Array(iris_entry["dependencies"]).find do |d|
        d.is_a?(Hash) && d["project_id"] == MODRINTH_SODIUM_ID && d["dependency_type"] != "incompatible"
      end
      if dep && dep["version_id"].is_a?(String) && !dep["version_id"].empty?
        pinned = @http.get_json("#{MODRINTH_API}/version/#{esc(dep['version_id'])}")
        return pinned if pinned.is_a?(Hash) && pinned["files"].is_a?(Array)
      end

      candidates = fetch_sodium_entries(minecraft, loader_type).select { |e| e.is_a?(Hash) && e["files"].is_a?(Array) }
      entry = candidates.find { |e| e["version_type"] == "release" } || candidates.first
      entry or raise no_build("Sodium has no build for Minecraft #{minecraft} (#{loader_type}) yet.")
    end

    def primary_file(entry, label)
      files = Array(entry["files"]).select { |f| f.is_a?(Hash) && f["url"].is_a?(String) && f["filename"].is_a?(String) }
      file = files.find { |f| f["primary"] == true } || files.first
      raise BadResponseError, "#{label} version #{entry['version_number']} has no download file" unless file

      filename = file["filename"]
      raise BadResponseError, "#{label} download file #{filename.inspect} isn't a valid jar name" unless self.class.safe_filename?(filename)

      hashes = file["hashes"].is_a?(Hash) ? file["hashes"] : {}
      sha1 = hashes["sha1"]
      sha1 = nil unless sha1.is_a?(String) && sha1.match?(/\A\h{40}\z/i)
      { filename: filename, url: file["url"], sha1: sha1&.downcase, size: file["size"].is_a?(Integer) ? file["size"] : nil }
    end

    def optifine_launchwrapper_library(zip, entry_names, layout)
      if entry_names.include?("launchwrapper-of.txt")
        lw_version = nil
        zip.each_file do |entry, data|
          lw_version = data.force_encoding(Encoding::UTF_8).strip if entry.name == "launchwrapper-of.txt"
        end
        bundled = "launchwrapper-of-#{lw_version}.jar"
        if lw_version && !lw_version.empty? && entry_names.include?(bundled)
          dest = File.join(layout.libraries, "optifine", "launchwrapper-of", lw_version, bundled)
          FileUtils.mkdir_p(File.dirname(dest))
          zip.each_file do |entry, data|
            File.binwrite(dest, data) if entry.name == bundled
          end
          return { "name" => "optifine:launchwrapper-of:#{lw_version}", "local" => true }
        end
      end

      { "name" => "net.minecraft:launchwrapper:1.12" }
    end

    def run_optifine_patcher(java_path, installer_jar, vanilla_jar, output_jar)
      output, status = Open3.capture2e(java_path, "-cp", installer_jar, "optifine.Patcher",
                                       vanilla_jar, installer_jar, output_jar)
      unless status.success? && File.file?(output_jar) && File.size(output_jar).positive?
        detail = output.force_encoding(Encoding::UTF_8).encode(Encoding::UTF_8, invalid: :replace, undef: :replace).strip
        detail = detail.lines.last(5).join.strip
        raise Error, "OptiFine patcher failed (exit #{status.exitstatus})#{detail.empty? ? '' : ": #{detail}"}"
      end
    end

    def split_optifine_version(version)
      str = version.to_s
      match = str.match(/\A([A-Z]+(?:_[A-Z])+)_([A-Z]\d.*|pre\d.*)\z/) || str.match(/\A(.+)_([^_]+)\z/)
      raise InvalidRequestError, "Invalid OptiFine version #{version.inspect}" unless match

      [match[1], match[2]]
    end

    def saved_build(type, entry)
      return nil unless entry.is_a?(Hash) && entry["version"].is_a?(String)

      Build.new(type: type.id, version: entry["version"], stable: entry["stable"] == true)
    end

    def taking_turns(shaders)
      lists = shaders.select { |s| s[:available] }.sort_by { |s| s[:name] }
      longest = lists.map { |s| s[:versions].size }.max || 0
      (0...longest).flat_map do |i|
        lists.filter_map do |s|
          build = s[:versions][i] or next
          { type: s[:type], name: s[:name], version: build.version, stable: build.stable, rank: i + 1 }
        end
      end
    end

    def incompatible_reason(loader)
      "OptiFine doesn't work with #{Loaders.name(loader)}. Use Iris instead, or remove the mod loader first."
    end

    def no_build(message) = InvalidRequestError.new(message, code: "no_shader_build")
    def esc(part) = URI.encode_www_form_component(part).gsub("+", "%20")
  end
end
