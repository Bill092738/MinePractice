# frozen_string_literal: true

require_relative "errors"

module MinePractice
  # Where game files are downloaded from: Mojang's own servers, or the BMCLAPI
  # mirror (https://bmclapidoc.bangbang93.com), which is much faster in
  # mainland China. The mirror serves the same files under the same paths, so
  # a source only rewrites URLs. Every file is still checked against Mojang's
  # SHA-1 (or authlib-injector's SHA-256), so a mirror can't hand out a wrong file.
  class DownloadSource
    BMCLAPI_ROOT = "https://bmclapi2.bangbang93.com"

    # URL prefixes and what the mirror serves them as (the same mapping HMCL uses).
    BMCLAPI_RULES = {
      "https://piston-meta.mojang.com" => BMCLAPI_ROOT,
      "https://piston-data.mojang.com" => BMCLAPI_ROOT,
      "https://launchermeta.mojang.com" => BMCLAPI_ROOT,
      "https://launcher.mojang.com" => BMCLAPI_ROOT,
      "https://libraries.minecraft.net" => "#{BMCLAPI_ROOT}/maven",
      "https://resources.download.minecraft.net" => "#{BMCLAPI_ROOT}/assets",
      "https://authlib-injector.yushi.moe" => "#{BMCLAPI_ROOT}/mirrors/authlib-injector",
      # Fabric's meta server and maven (Quilt's aren't mirrored). The maven
      # holds intermediary, which Quilt uses too.
      "https://meta.fabricmc.net" => "#{BMCLAPI_ROOT}/fabric-meta",
      "https://maven.fabricmc.net" => "#{BMCLAPI_ROOT}/maven",
      "https://maven.minecraftforge.net" => "#{BMCLAPI_ROOT}/maven",
      "https://maven.neoforged.net/releases" => "#{BMCLAPI_ROOT}/maven",
    }.freeze

    attr_reader :name

    def initialize(name, rules = {})
      @name = name
      @rules = rules
    end

    MOJANG = new("mojang")
    BMCLAPI = new("bmclapi", BMCLAPI_RULES)
    ALL = [MOJANG, BMCLAPI].freeze
    NAMES = ALL.map(&:name).freeze

    def self.named(name)
      ALL.find { |s| s.name == name } or raise InvalidRequestError, "unknown download source #{name.inspect}"
    end

    # The URLs to try for +url+, best first. For a mirror that's the mirror's
    # copy, then Mojang's original as a fallback.
    def candidates(url)
      @rules.each do |from, to|
        return ["#{to}#{url.delete_prefix(from)}", url] if url.start_with?("#{from}/")
      end
      [url]
    end
  end

  # Wraps an Http so that get, get_json and fetch go through a DownloadSource:
  # each candidate URL is tried in turn, and the last error is raised if all
  # fail. (The Downloader handles file downloads itself, see Downloader#source.)
  class SourcedHttp
    def initialize(http, source)
      @http = http
      @source = source
    end

    def get(url) = first_success(url) { |u| @http.get(u) }
    def get_json(url) = first_success(url) { |u| @http.get_json(u) }

    # Like Http#fetch (GET only): the first successful Response. A mirror's
    # error status tries the next URL; the last URL's Response is returned
    # whatever its status.
    def fetch(url, **options)
      urls = @source.candidates(url)
      urls.each_with_index do |candidate, i|
        response = begin
          @http.fetch(candidate, **options)
        rescue HttpError, BadResponseError
          raise if i == urls.size - 1

          next
        end
        return response if response.success? || i == urls.size - 1
      end
    end

    private

    def first_success(url)
      urls = @source.candidates(url)
      urls.each_with_index do |candidate, i|
        return yield(candidate)
      rescue HttpError, BadResponseError
        raise if i == urls.size - 1
      end
    end
  end
end
