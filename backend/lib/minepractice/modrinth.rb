# frozen_string_literal: true

require "json"
require "uri"
require_relative "errors"

module MinePractice
  # A client for Modrinth's API v2 (https://docs.modrinth.com), which needs no
  # key: searching, projects, versions, and finding versions by file hash.
  # Answers are Modrinth's own Hashes; what they contain is checked where a
  # file is taken from them (Modrinth.file).
  class Modrinth
    API = "https://api.modrinth.com/v2"
    IRIS_ID = "YL57xq9U"
    SODIUM_ID = "AANobbMI"
    PROJECT_TYPES = %w[mod modpack].freeze
    # How many ids or hashes one request asks for.
    BATCH = 100
    MAX_RESULTS = 50
    TYPE_ORDER = %w[release beta alpha].freeze

    # A file to download: +sha512+ and +size+ may be nil.
    RemoteFile = Data.define(:filename, :url, :sha1, :sha512, :size)

    # The loaders whose mods run on +loader+, best first.
    def self.loaders_for(loader) = loader == "quilt" ? %w[quilt fabric] : [loader]

    # The version to install from +versions+ (newest first, as Modrinth lists
    # them): made for the earliest of +loaders+, then a release, else a beta,
    # else an alpha. nil if there is none.
    def self.pick(versions, loaders: [])
      versions.each_with_index.min_by do |version, index|
        rank = loaders.index { |l| Array(version["loaders"]).include?(l) } || loaders.size
        [rank, TYPE_ORDER.index(version["version_type"]) || TYPE_ORDER.size, index]
      end&.first
    end

    # The RemoteFile of +version+: its primary file, which must have a plain
    # name ending in +extension+ and a SHA-1.
    def self.file(version, label, extension: ".jar")
      files = Array(version["files"]).select { |f| f.is_a?(Hash) && f["url"].is_a?(String) && f["filename"].is_a?(String) }
      file = files.find { |f| f["primary"] == true } || files.first
      raise BadResponseError, "#{label} version #{version['version_number']} has no download file" unless file
      unless safe_filename?(file["filename"], extension)
        raise BadResponseError, "#{label} download file #{file['filename'].inspect} isn't a valid #{extension.delete('.')} name"
      end
      raise BadResponseError, "#{label} download isn't over https" unless file["url"].start_with?("https://")

      hashes = file["hashes"].is_a?(Hash) ? file["hashes"] : {}
      RemoteFile.new(filename: file["filename"], url: file["url"], sha1: hex(hashes["sha1"], 40),
                     sha512: hex(hashes["sha512"], 128), size: file["size"].is_a?(Integer) ? file["size"] : nil)
    end

    def self.safe_filename?(name, extension = ".jar")
      name.is_a?(String) && name == File.basename(name) && !name.match?(%r{[/\\\x00-\x1f]}) &&
        !name.start_with?(".") && name.end_with?(extension)
    end

    def self.hex(value, length)
      value.is_a?(String) && value.match?(/\A\h{#{length}}\z/) ? value.downcase : nil
    end

    # +http+: an Http or SourcedHttp (or a fake in tests).
    def initialize(http:)
      @http = http
    end

    # Projects of +type+ ("mod" or "modpack") that match +query+; an empty
    # query lists the most downloaded. Returns {"hits" => [...], "total_hits" =>}.
    def search(query, type:, minecraft: nil, loader: nil, offset: 0, limit: 20)
      facets = [["project_type:#{type}"]]
      facets << ["versions:#{minecraft}"] if minecraft
      facets << self.class.loaders_for(loader).map { |l| "categories:#{l}" } if loader
      index = query.strip.empty? ? "downloads" : "relevance"
      data = get("search", query: query.strip, facets: JSON.generate(facets), index: index, offset: offset, limit: limit)
      unless data.is_a?(Hash) && data["hits"].is_a?(Array) && data["total_hits"].is_a?(Integer)
        raise BadResponseError, "Modrinth's search answer isn't a list"
      end

      data
    end

    # The project with this id or slug.
    def project(id)
      data = found(id) { get("project/#{esc(id)}") }
      raise BadResponseError, "Modrinth's answer about #{id} isn't a project" unless data.is_a?(Hash) && data["id"].is_a?(String)

      data
    end

    # Newest first.
    def versions(project, minecraft: nil, loaders: nil)
      query = {}
      query[:game_versions] = JSON.generate([minecraft]) if minecraft
      query[:loaders] = JSON.generate(loaders) if loaders
      list(found(project) { get("project/#{esc(project)}/version", **query) }, "version list")
    end

    def version(id)
      data = found(id) { get("version/#{esc(id)}") }
      raise BadResponseError, "Modrinth's answer about #{id} isn't a version" unless data.is_a?(Hash) && data["files"].is_a?(Array)

      data
    end

    # Many at once: {id => project} and {id => version}. Unknown ids are left out.
    def projects_by_id(ids) = many("projects", ids, "project list")
    def versions_by_id(ids) = many("versions", ids, "version list")

    # The versions that files with these SHA-1 hashes belong to: {sha1 => version}.
    def versions_by_sha1(hashes)
      hashes.uniq.each_slice(BATCH).reduce({}) do |all, slice|
        response = @http.fetch("#{API}/version_files", method: :post, json: { "hashes" => slice, "algorithm" => "sha1" })
        raise HttpError, "Modrinth answered HTTP #{response.status}" unless response.success?
        raise BadResponseError, "Modrinth's answer about files can't be read" unless response.json.is_a?(Hash)

        all.merge(response.json.select { |_, v| v.is_a?(Hash) })
      end
    end

    private

    def many(path, ids, what)
      ids.uniq.each_slice(BATCH).flat_map { |slice| list(get(path, ids: JSON.generate(slice)), what) }
         .select { |item| item["id"].is_a?(String) }.to_h { |item| [item["id"], item] }
    end

    def list(data, what)
      raise BadResponseError, "Modrinth's #{what} isn't a list" unless data.is_a?(Array)

      data.select { |item| item.is_a?(Hash) }
    end

    def found(id)
      yield
    rescue HttpError => e
      raise unless e.message.end_with?("HTTP 404")

      raise InvalidRequestError.new("Modrinth has nothing called #{id.inspect}", code: "unknown_project")
    end

    def get(path, **query)
      url = "#{API}/#{path}"
      url += "?#{URI.encode_www_form(query)}" unless query.empty?
      @http.get_json(url)
    end

    def esc(part) = URI.encode_www_form_component(part).gsub("+", "%20")
  end
end
