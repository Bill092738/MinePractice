# frozen_string_literal: true

require "uri"
require_relative "errors"
require_relative "json_file"
require_relative "maven"

module MinePractice
  # The mod loaders MinePractice can install:
  # - Fabric and Quilt through their meta servers (meta.fabricmc.net, meta.quiltmc.org).
  # - NeoForge through its Maven repository (maven.neoforged.net), installed
  #   with ForgeInstaller.
  class Loaders
    # One loader version. +stable+ is false for test versions.
    Build = Data.define(:type, :version, :stable)

    Type = Data.define(:id, :name, :meta)

    FORGE_MAVEN = "https://maven.minecraftforge.net"
    FORGE_METADATA_URL = "#{FORGE_MAVEN}/net/minecraftforge/forge/maven-metadata.xml"
    FORGE_PROMOTIONS_URL = "https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json"
    NEOFORGE_MAVEN = "https://maven.neoforged.net/releases"
    NEOFORGE_METADATA_URL = "#{NEOFORGE_MAVEN}/net/neoforged/neoforge/maven-metadata.xml"

    TYPES = [
      Type.new(id: "fabric", name: "Fabric", meta: "https://meta.fabricmc.net/v2"),
      Type.new(id: "forge", name: "Forge", meta: FORGE_MAVEN),
      Type.new(id: "neoforge", name: "NeoForge", meta: NEOFORGE_MAVEN),
      Type.new(id: "quilt", name: "Quilt", meta: "https://meta.quiltmc.org/v3"),
    ].freeze
    IDS = TYPES.map(&:id).freeze

    def self.installer_based?(type) = %w[forge neoforge].include?(type)

    # NeoForge version prefix matching a Minecraft version:
    # - 1.20.4 -> "20.4."
    # - 1.21   -> "21.0."
    # - 26.4   -> "26.4.0."
    # - 26.4.1 -> "26.4.1."
    def self.neoforge_prefix(minecraft)
      parts = minecraft.to_s.split(".")
      return nil unless parts.size >= 2 && parts.all? { |p| p.match?(/\A\d+\z/) }

      if parts[0] == "1"
        "#{parts[1]}.#{parts[2] || '0'}."
      else
        "#{parts[0]}.#{parts[1]}.#{parts[2] || '0'}."
      end
    end

    def self.version_sort_key(version)
      nums = version.to_s.split(/[^0-9]+/).reject(&:empty?).map(&:to_i)
      stable = version.to_s.include?("-") ? 0 : 1
      [nums, stable, version.to_s]
    end

    # Checksums are asked for in parallel, this many at once.
    SHA1_THREADS = 4

    def self.type(id)
      TYPES.find { |t| t.id == id } or
        raise InvalidRequestError, "\"loader\" must be one of #{IDS.join(', ')}"
    end

    def self.name(id) = type(id).name

    # +http+: a SourcedHttp (or anything with get_json and fetch).
    # +layout+: where the lists are saved for offline use; nil saves nothing.
    def initialize(http:, layout: nil)
      @http = http
      @layout = layout
    end

    # Every loader and its versions for Minecraft +minecraft+:
    #
    #   {loaders: [{type:, name:, available:, reason:, reason_code:, latest:, versions: [Build]}],
    #    all: [{type:, name:, version:, stable:, rank:}], cached:}
    #
    # +available+ is false when the loader has no build for that version
    # (+reason+ says so, +reason_code+ "no_build") or its server can't be
    # reached and nothing was saved ("unreachable").
    # +all+ is the "more versions" list in its final order: the available
    # loaders take turns, in alphabetical order of their names, one version
    # each, newest first, until every list runs out. +rank+ is a version's
    # place in its own loader's list, 1 for the newest. +cached+ is true if a
    # saved list was used because a server couldn't be reached.
    #
    # Raises HttpError if no loader's server could be reached and nothing was
    # saved.
    def list(minecraft)
      errors = []
      cached = false
      loaders = TYPES.map do |type|
        entry = loader_entry(type, minecraft)
        cached ||= entry.delete(:cached)
        entry
      rescue HttpError => e
        errors << e
        { type: type.id, name: type.name, available: false, latest: nil, versions: [],
          reason: "#{type.name}'s server can't be reached: #{e.message}", reason_code: "unreachable" }
      end
      raise errors.first if errors.size == TYPES.size

      { loaders: loaders, all: taking_turns(loaders), cached: cached }
    end

    # The latest stable version of +type+ for +minecraft+. Raises
    # InvalidRequestError (no_loader_build) if there is none.
    def latest(type, minecraft)
      entry = loader_entry(self.class.type(type), minecraft)
      raise no_build(entry[:reason]) unless entry[:available] && entry[:latest]

      entry[:latest]
    end

    # The loader's version file for +loader+ on +minecraft+, with a "sha1" for
    # every library (fetched from the maven next to the jar where the file
    # has none). Raises InvalidRequestError (no_loader_build) if the server
    # has no such combination.
    def profile(type, minecraft, loader)
      kind = self.class.type(type)
      url = "#{kind.meta}/versions/loader/#{esc(minecraft)}/#{esc(loader)}/profile/json"
      response = @http.fetch(url)
      if [400, 404].include?(response.status)
        raise no_build("#{kind.name} has no version #{loader} for Minecraft #{minecraft}.")
      end
      raise HttpError, "GET #{url} failed: HTTP #{response.status}" unless response.success?

      profile = response.json
      check_profile(profile, kind, minecraft)
      fill_in_checksums(profile["libraries"])
      profile
    end

    def installer_url(type, minecraft, loader)
      case type
      when "neoforge"
        "#{NEOFORGE_MAVEN}/net/neoforged/neoforge/#{esc(loader)}/neoforge-#{esc(loader)}-installer.jar"
      when "forge"
        coord = loader.start_with?("#{minecraft}-") ? loader : "#{minecraft}-#{loader}"
        "#{FORGE_MAVEN}/net/minecraftforge/forge/#{esc(coord)}/forge-#{esc(coord)}-installer.jar"
      else
        raise ArgumentError, "#{type} does not use an installer jar"
      end
    end

    private

    def loader_entry(type, minecraft)
      return forge_entry(type, minecraft) if type.id == "forge"
      return neoforge_entry(type, minecraft) if type.id == "neoforge"

      builds, has_build, cached = fetch_or_saved(type, minecraft)
      versions = has_build ? builds : []
      latest = (versions.find(&:stable) || versions.first)&.version
      reason = has_build ? nil : "#{type.name} has no build for #{minecraft} yet."
      { type: type.id, name: type.name, available: has_build, reason: reason,
        reason_code: has_build ? nil : "no_build", latest: latest, versions: versions, cached: cached }
    end

    def neoforge_entry(type, minecraft)
      prefix = self.class.neoforge_prefix(minecraft)
      if prefix.nil?
        return { type: type.id, name: type.name, available: false, reason: "#{type.name} has no build for #{minecraft} yet.",
                 reason_code: "no_build", latest: nil, versions: [], cached: false }
      end

      all_versions, cached = fetch_or_saved_neoforge(type)
      builds = all_versions.select { |v| v.start_with?(prefix) }
                           .sort_by { |v| self.class.version_sort_key(v) }
                           .reverse
                           .map { |v| Build.new(type: type.id, version: v, stable: !v.include?("-")) }
      latest = (builds.find(&:stable) || builds.first)&.version
      reason = builds.empty? ? "#{type.name} has no build for #{minecraft} yet." : nil
      { type: type.id, name: type.name, available: !builds.empty?, reason: reason,
        reason_code: builds.empty? ? "no_build" : nil, latest: latest, versions: builds, cached: cached }
    end

    def fetch_or_saved_neoforge(type)
      begin
        xml = @http.get(NEOFORGE_METADATA_URL)
        versions = xml.scan(%r{<version>([^<]+)</version>}).flatten.map(&:strip).reject(&:empty?).uniq
        raise BadResponseError, "NeoForge's version list isn't valid metadata" if versions.empty?
      rescue HttpError
        saved = @layout && JsonFile.read(@layout.loader_cache(type.id))
        raise unless saved.is_a?(Hash) && saved["raw_versions"].is_a?(Array)

        return [saved["raw_versions"].select { |v| v.is_a?(String) }, true]
      end
      JsonFile.write(@layout.loader_cache(type.id), { "raw_versions" => versions }) if @layout
      [versions, false]
    end

    def forge_entry(type, minecraft)
      all_versions, promos, cached = fetch_or_saved_forge(type)
      prefix = "#{minecraft}-"
      recommended = promos["#{minecraft}-recommended"]
      builds = all_versions.select { |v| v.start_with?(prefix) }
                           .map { |v| v.delete_prefix(prefix) }
                           .sort_by { |v| self.class.version_sort_key(v) }
                           .reverse
                           .map { |v| Build.new(type: type.id, version: v, stable: true) }
      latest = if recommended && builds.any? { |b| b.version == recommended || b.version.start_with?("#{recommended}-") }
                 builds.find { |b| b.version == recommended || b.version.start_with?("#{recommended}-") }.version
               else
                 builds.first&.version
               end
      reason = builds.empty? ? "#{type.name} has no build for #{minecraft} yet." : nil
      { type: type.id, name: type.name, available: !builds.empty?, reason: reason,
        reason_code: builds.empty? ? "no_build" : nil, latest: latest, versions: builds, cached: cached }
    end

    def fetch_or_saved_forge(type)
      begin
        xml = @http.get(FORGE_METADATA_URL)
        versions = xml.scan(%r{<version>([^<]+)</version>}).flatten.map(&:strip).reject(&:empty?).uniq
        raise BadResponseError, "Forge's version list isn't valid metadata" if versions.empty?

        promos = begin
          data = @http.get_json(FORGE_PROMOTIONS_URL)
          data.is_a?(Hash) && data["promos"].is_a?(Hash) ? data["promos"] : {}
        rescue HttpError, BadResponseError
          {}
        end
      rescue HttpError
        saved = @layout && JsonFile.read(@layout.loader_cache(type.id))
        raise unless saved.is_a?(Hash) && saved["raw_versions"].is_a?(Array)

        return [saved["raw_versions"].select { |v| v.is_a?(String) },
                saved["promos"].is_a?(Hash) ? saved["promos"] : {}, true]
      end
      JsonFile.write(@layout.loader_cache(type.id), { "raw_versions" => versions, "promos" => promos }) if @layout
      [versions, promos, false]
    end

    # [builds, whether there's one for +minecraft+, cached]. Online, both
    # lists come from the server and are saved; offline, from what was saved.
    def fetch_or_saved(type, minecraft)
      begin
        builds = fetch_builds(type)
        games = fetch_games(type)
      rescue HttpError
        saved = @layout && JsonFile.read(@layout.loader_cache(type.id))
        raise unless saved.is_a?(Hash) && saved["versions"].is_a?(Array) && saved["minecraft"].is_a?(Array)

        return [parse_builds(type, saved["versions"]), saved["minecraft"].include?(minecraft), true]
      end
      if @layout
        JsonFile.write(@layout.loader_cache(type.id),
                       { "versions" => builds.map { |b| { "version" => b.version, "stable" => b.stable } },
                         "minecraft" => games })
      end
      [builds, games.include?(minecraft), false]
    end

    # The light list of every loader version, which doesn't depend on the
    # Minecraft version.
    def fetch_builds(type)
      data = @http.get_json("#{type.meta}/versions/loader")
      raise BadResponseError, "#{type.name}'s loader list isn't a list" unless data.is_a?(Array)

      parse_builds(type, data, from_server: true)
    end

    # Fabric marks only its latest release "stable" (older releases lose the
    # mark), so a Fabric version is stable if it is that one or older. Quilt
    # has no mark; its test versions have "-beta" or "-pre" in them.
    def parse_builds(type, entries, from_server: false)
      return entries.filter_map { |e| saved_build(type, e) } unless from_server

      entries = entries.select { |e| e.is_a?(Hash) && e["version"].is_a?(String) }
      versions = entries.map { |e| e["version"] }
      if type.id == "fabric"
        first_stable = entries.index { |e| e["stable"] == true } || versions.size
        versions.each_with_index.map { |v, i| Build.new(type: type.id, version: v, stable: i >= first_stable) }
      else
        versions.map { |v| Build.new(type: type.id, version: v, stable: !v.include?("-")) }
      end
    end

    def saved_build(type, entry)
      return nil unless entry.is_a?(Hash) && entry["version"].is_a?(String)

      Build.new(type: type.id, version: entry["version"], stable: entry["stable"] == true)
    end

    # The Minecraft versions the loader has a build for: the ones it has
    # mappings for. (The list of builds for one Minecraft version says the
    # same, but Quilt's is hundreds of KB even when asked for one.)
    def fetch_games(type)
      data = @http.get_json("#{type.meta}/versions/game")
      raise BadResponseError, "#{type.name}'s list of Minecraft versions isn't a list" unless data.is_a?(Array)

      data.filter_map { |e| e["version"] if e.is_a?(Hash) && e["version"].is_a?(String) }
    end

    def taking_turns(loaders)
      lists = loaders.select { |l| l[:available] }.sort_by { |l| l[:name] }
      longest = lists.map { |l| l[:versions].size }.max || 0
      (0...longest).flat_map do |i|
        lists.filter_map do |l|
          build = l[:versions][i] or next
          { type: l[:type], name: l[:name], version: build.version, stable: build.stable, rank: i + 1 }
        end
      end
    end

    def check_profile(profile, kind, minecraft)
      problem = if !profile.is_a?(Hash) then "isn't a JSON object"
                elsif !profile["id"].is_a?(String) then "has no id"
                elsif profile["inheritsFrom"] != minecraft then "is for #{profile['inheritsFrom'].inspect}, not #{minecraft}"
                elsif !profile["mainClass"].is_a?(String) then "has no main class"
                elsif !profile["libraries"].is_a?(Array) then "has no libraries"
                elsif profile["libraries"].any? { |l| !l.is_a?(Hash) || !l["name"].is_a?(String) }
                  "has a library without a name"
                end
      raise BadResponseError, "#{kind.name}'s version file #{problem}" if problem
    end

    # Libraries without a checksum get the one their maven keeps next to the
    # jar ("<jar>.sha1"). If the maven has none, the library is downloaded
    # without one, as the official launcher does.
    def fill_in_checksums(libraries)
      missing = libraries.select { |lib| lib["sha1"].nil? && lib["downloads"].nil? && lib["url"].is_a?(String) }
      queue = Queue.new
      missing.each { |lib| queue << lib }
      queue.close
      threads = Array.new([SHA1_THREADS, missing.size].min) do
        Thread.new do
          Thread.current.report_on_exception = false # join raises it here
          while (lib = queue.pop)
            sha1 = maven_sha1(lib)
            lib["sha1"] = sha1 if sha1
          end
        end
      end
      threads.each(&:join)
    end

    def maven_sha1(lib)
      url = "#{lib['url'].chomp('/')}/#{Maven.path(lib['name'])}.sha1"
      response = @http.fetch(url)
      return nil unless response.success?

      sha1 = response.body.strip[0, 40].to_s.downcase
      sha1.match?(/\A\h{40}\z/) ? sha1 : nil
    rescue ArgumentError
      raise BadResponseError, "#{lib['name'].inspect} isn't a library name"
    end

    def no_build(message) = InvalidRequestError.new(message, code: "no_loader_build")

    def esc(part) = URI.encode_www_form_component(part).gsub("+", "%20")
  end
end
