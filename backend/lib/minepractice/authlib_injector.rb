# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "downloader"
require_relative "errors"
require_relative "json_file"

module MinePractice
  # authlib-injector (https://github.com/yushijinhun/authlib-injector), the
  # Java agent that points the game at a skin server instead of Mojang's.
  #
  # It is downloaded the first time a skin-server account plays, from its
  # own site or, with the BMCLAPI download source, from BMCLAPI's mirror of
  # it, and checked against the SHA-256 its site publishes. Later launches
  # look for a newer version; offline, the one already there is used.
  #
  # License: AGPL 3.0 or later with the "AUTHLIB-INJECTOR" exception, which
  # allows loading the unmodified jar as a Java agent without the launcher
  # being covered by the AGPL. MinePractice doesn't ship it.
  class AuthlibInjector
    LATEST_URL = "https://authlib-injector.yushi.moe/artifact/latest.json"
    VERSION_PATTERN = /\A[0-9A-Za-z.\-+]{1,32}\z/
    SHA256_PATTERN = /\A\h{64}\z/

    # +http+ answers get_json (a SourcedHttp, so the mirror is used too).
    def initialize(layout:, http:, downloader:)
      @layout = layout
      @http = http
      @downloader = downloader
    end

    # The jar to use, downloaded if it isn't there or a newer one is out.
    # Calls +progress+ with stage "authlib_injector", then "downloading" with
    # file and byte counts, when it downloads.
    def jar(progress: ->(**) {})
      saved = installed
      begin
        latest = fetch_latest
      rescue HttpError, BadResponseError => e
        return saved if saved

        raise e.class, "authlib-injector, which skin-server accounts need, could not be downloaded: #{e.message}"
      end

      path = File.join(@layout.authlib_injector, "authlib-injector-#{latest[:version]}.jar")
      unless path == saved
        progress.call(stage: "authlib_injector")
        FileUtils.rm_f(path) # a file that is there but isn't installed failed its check
        @downloader.fetch_all([Download.new(url: latest[:url], path: path, sha256: latest[:sha256])],
                              progress: lambda { |p|
                                progress.call(stage: "downloading", files_done: p.files_done, files_total: p.files_total,
                                              bytes_done: p.bytes_done, bytes_total: p.bytes_total)
                              })
        JsonFile.write(info_file, { "version" => latest[:version], "file" => File.basename(path), "sha256" => latest[:sha256] })
        remove_others(path)
      end
      path
    end

    private

    def info_file = File.join(@layout.authlib_injector, "installed.json")

    # The installed jar, if it is still the file that was checked.
    def installed
      info = JsonFile.read(info_file)
      return nil unless info.is_a?(Hash) && info["file"].is_a?(String) && SHA256_PATTERN.match?(info["sha256"].to_s)

      path = File.join(@layout.authlib_injector, File.basename(info["file"]))
      File.file?(path) && Digest::SHA256.file(path).hexdigest == info["sha256"] ? path : nil
    end

    def fetch_latest
      data = @http.get_json(LATEST_URL)
      version = data.is_a?(Hash) ? data["version"] : nil
      url = data.is_a?(Hash) ? data["download_url"] : nil
      sha256 = data.is_a?(Hash) ? data.dig("checksums", "sha256") : nil
      unless VERSION_PATTERN.match?(version.to_s) && url.is_a?(String) && url.start_with?("https://") &&
             SHA256_PATTERN.match?(sha256.to_s)
        raise BadResponseError, "authlib-injector's download information can't be read"
      end

      { version: version, url: url, sha256: sha256.downcase }
    end

    def remove_others(keep)
      Dir.glob(File.join(@layout.authlib_injector, "authlib-injector-*.jar")).each do |file|
        File.delete(file) unless File.basename(file) == File.basename(keep)
      end
    end
  end
end
