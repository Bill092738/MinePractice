# frozen_string_literal: true

require "time"
require_relative "errors"
require_relative "http"

module MinePractice
  # Mojang's list of every Minecraft version, from version_manifest_v2.json.
  class VersionManifest
    URL = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"

    # The version types Mojang uses, newest kind first.
    TYPES = %w[release snapshot old_beta old_alpha].freeze

    # One entry of the manifest. +url+ points at the version's own JSON, which
    # lists its client jar, libraries and assets.
    Version = Data.define(:id, :type, :url, :sha1, :release_time) do
      def to_h
        { id: id, type: type, url: url, sha1: sha1, release_time: release_time.utc.iso8601 }
      end
    end

    attr_reader :latest_release, :latest_snapshot, :versions

    def self.fetch(http: Http.new)
      parse(http.get_json(URL))
    end

    def self.parse(data)
      latest = data.fetch("latest")
      versions = data.fetch("versions").map do |v|
        Version.new(id: v.fetch("id"), type: v.fetch("type"), url: v.fetch("url"),
                    sha1: v.fetch("sha1"), release_time: Time.iso8601(v.fetch("releaseTime")))
      end
      new(latest_release: latest.fetch("release"), latest_snapshot: latest.fetch("snapshot"),
          versions: versions)
    rescue KeyError, TypeError, NoMethodError, ArgumentError => e
      raise BadResponseError, "unexpected version manifest format: #{e.message}"
    end

    def initialize(latest_release:, latest_snapshot:, versions:)
      @latest_release = latest_release
      @latest_snapshot = latest_snapshot
      @versions = versions.sort_by(&:release_time).reverse.freeze
    end

    # Versions of the given type ("release", "snapshot", ...), or all if +type+ is nil.
    def of_type(type)
      return versions if type.nil?
      raise InvalidRequestError, "unknown version type #{type.inspect}" unless TYPES.include?(type)

      versions.select { |v| v.type == type }
    end

    def find(id)
      versions.find { |v| v.id == id }
    end

    def to_h(type: nil)
      { latest: { release: latest_release, snapshot: latest_snapshot },
        versions: of_type(type).map(&:to_h) }
    end
  end
end
