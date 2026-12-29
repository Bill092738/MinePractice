# frozen_string_literal: true

require "json"
require "uri"
require_relative "errors"
require_relative "modrinth"
require_relative "zip_reader"

module MinePractice
  # A modpack can't be used: damaged, unsafe, or made for something else.
  class ModpackError < Error
    def code = "bad_modpack"
  end

  # Reads a Modrinth modpack (.mrpack): a ZIP with a list of files to download
  # and a folder of files to copy. A pack is a file from a stranger, so
  # everything in it is checked here, before anything is downloaded or
  # written; see docs/CONTENT.md. Downloads nothing itself.
  class Modpack
    INDEX = "modrinth.index.json"
    LOADERS = { "fabric-loader" => "fabric", "quilt-loader" => "quilt", "forge" => "forge", "neoforge" => "neoforge" }.freeze
    # Where Modrinth lets a pack download from.
    HOSTS = %w[cdn.modrinth.com github.com raw.githubusercontent.com gitlab.com].freeze
    # Later ones go over earlier ones.
    OVERRIDES = %w[overrides/ client-overrides/].freeze
    MAX_INDEX_BYTES = 16 * 1024 * 1024
    MAX_FILES = 10_000
    MAX_OVERRIDE_BYTES = 4 * 1024 * 1024 * 1024
    # A version becomes part of folder names and URLs.
    VERSION = /\A[A-Za-z0-9][A-Za-z0-9 ._+-]{0,99}\z/
    RESERVED = /\A(con|prn|aux|nul|com\d|lpt\d)(\.|\z)/i

    PackFile = Data.define(:path, :url, :sha1, :sha512, :size, :optional) do
      # The Modrinth project and version ids in the URL, or nil.
      def modrinth_ids = url.match(%r{\Ahttps://cdn\.modrinth\.com/data/(\w+)/versions/(\w+)/})&.captures
    end

    attr_reader :name, :number, :summary, :minecraft, :loader, :files

    # +windows+: also refuse names Windows can't have.
    def initialize(path, windows: Gem.win_platform?)
      @windows = windows
      @zip = ZipReader.new(path)
      read_index
      check_overrides
    end

    def required = files.reject(&:optional)
    def optional = files.select(&:optional)

    # How many of the files that come inside the pack are mods. They can't be
    # looked up on Modrinth.
    def override_jars = @overrides.count { |_, target| target.downcase.end_with?(".jar") }
    def override_bytes = @overrides.sum { |entry, _| entry.size }

    # Copies the files inside the pack into +dir+. Calls the block before each.
    def extract_overrides(dir)
      @overrides.each do |entry, target|
        yield if block_given?
        @zip.extract_entry(entry, File.join(dir, target))
      end
    end

    private

    def read_index
      index = JSON.parse(@zip.read(INDEX, max_bytes: MAX_INDEX_BYTES) || bad("it has no #{INDEX}"))
      bad("its #{INDEX} can't be read") unless index.is_a?(Hash)
      bad("it is for #{index['game'].inspect}, not Minecraft") unless index["game"] == "minecraft"
      bad("its format (#{index['formatVersion'].inspect}) is newer than this launcher") unless index["formatVersion"] == 1

      @name = text(index["name"]) || "Modpack"
      @number = text(index["versionId"])
      @summary = text(index["summary"])
      read_dependencies(index["dependencies"])
      read_files(index["files"])
    rescue JSON::ParserError, EncodingError
      bad("its #{INDEX} can't be read")
    end

    def read_dependencies(dependencies)
      bad("it doesn't say which Minecraft it needs") unless dependencies.is_a?(Hash) && dependencies["minecraft"]
      dependencies.each { |id, version| bad("its #{id} version can't be used") unless version.is_a?(String) && version.match?(VERSION) && !version.include?("..") }
      unknown = dependencies.keys - ["minecraft", *LOADERS.keys]
      bad("it needs #{unknown.join(', ')}, which this launcher can't install") if unknown.any?
      loaders = dependencies.slice(*LOADERS.keys)
      bad("it needs more than one mod loader") if loaders.size > 1

      @minecraft = dependencies["minecraft"]
      @loader = loaders.map { |id, version| { "type" => LOADERS.fetch(id), "version" => version } }.first
    end

    def read_files(files)
      bad("its list of files can't be read") unless files.is_a?(Array) && files.all?(Hash)
      bad("it has more than #{MAX_FILES} files") if files.size > MAX_FILES

      @files = files.filter_map { |file| read_file(file) }
      twice = @files.group_by { |f| f.path.downcase }.values.find { |same| same.size > 1 }
      bad("it lists #{twice.first.path} twice") if twice
    end

    def read_file(file)
      client = file["env"].is_a?(Hash) ? file["env"]["client"] : nil
      path = safe_path(file["path"])
      hashes = file["hashes"].is_a?(Hash) ? file["hashes"] : {}
      sha1 = Modrinth.hex(hashes["sha1"], 40)
      sha512 = Modrinth.hex(hashes["sha512"], 128)
      bad("#{path} has no checksums") unless sha1 && sha512
      size = file["fileSize"]
      bad("#{path} has no valid size") unless size.nil? || (size.is_a?(Integer) && !size.negative?)
      url = Array(file["downloads"]).find { |u| allowed?(u) }
      return nil if client == "unsupported"

      bad("#{path} doesn't come from a site modpacks may use") unless url
      PackFile.new(path: path, url: url, sha1: sha1, sha512: sha512, size: size, optional: client == "optional")
    end

    def allowed?(url)
      uri = URI(url)
      uri.is_a?(URI::HTTPS) && HOSTS.include?(uri.host&.downcase) && uri.port == 443 && uri.userinfo.nil?
    rescue URI::InvalidURIError, ArgumentError, TypeError
      false
    end

    # entry => target path, with entries of later folders replacing earlier ones.
    def check_overrides
      chosen = {}
      OVERRIDES.each do |folder|
        @zip.entries.each do |entry|
          next if entry.directory? || !entry.name.start_with?(folder)

          target = safe_path(entry.name.delete_prefix(folder))
          chosen[target.downcase] = [entry, target]
        end
      end
      bad("it has more than #{MAX_FILES} files") if chosen.size > MAX_FILES
      @overrides = chosen.values
      bad("its files are larger than #{MAX_OVERRIDE_BYTES / 1024**3} GB") if override_bytes > MAX_OVERRIDE_BYTES
    end

    # A path that stays inside the game folder on every system, or an error.
    def safe_path(path)
      parts = path.is_a?(String) && path.valid_encoding? ? path.split("/", -1) : []
      safe = parts.any? && !path.match?(/[\\:\x00-\x1f\x7f]/) && parts.none? { |part| ["", ".", ".."].include?(part) }
      safe &&= parts.none? { |part| part.match?(RESERVED) || part.end_with?(".", " ") || part.match?(/[<>"|?*]/) } if @windows
      bad("it has a file with an unsafe path: #{path.inspect}") unless safe

      path
    end

    def text(value)
      return nil unless value.is_a?(String)

      cleaned = value.gsub(/[[:cntrl:]]+/, " ").strip
      cleaned.empty? ? nil : cleaned
    end

    def bad(why) = raise(ModpackError, "This modpack can't be used: #{why}.")
  end
end
