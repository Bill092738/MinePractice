# frozen_string_literal: true

require_relative "errors"
require_relative "maven"
require_relative "rules"

module MinePractice
  # One version's JSON file (e.g. versions/1.21.4/1.21.4.json): what to
  # download and how to start it. Handles both the modern format ("arguments",
  # natives as ordinary libraries) and the old one ("minecraftArguments",
  # separate "natives" jars that have to be unpacked).
  class VersionDetails
    LIBRARIES_URL = "https://libraries.minecraft.net/"

    # A file with Mojang's checksum. +path+ is relative to its root folder.
    FileRef = Data.define(:path, :url, :sha1, :size)

    # A library that applies to this platform. +artifact+ goes on the classpath;
    # +natives+ (old versions only) is a jar to unpack into the natives folder,
    # skipping names that start with an entry of +exclude+.
    Library = Data.define(:name, :artifact, :natives, :exclude)

    attr_reader :data

    def initialize(data)
      raise BadResponseError, "a version file must be a JSON object" unless data.is_a?(Hash)

      @data = data
      %w[id mainClass].each { |key| raise BadResponseError, "version file has no #{key.inspect}" unless data[key] }
    end

    def id = data.fetch("id")
    def type = data["type"] || "release"
    def main_class = data.fetch("mainClass")
    def modern_arguments? = data.key?("arguments")
    def jvm_arguments = data.dig("arguments", "jvm")
    def game_arguments = data.dig("arguments", "game")
    def legacy_arguments = data["minecraftArguments"]

    # The Java this version was built for, e.g. { component: "java-runtime-delta", major: 21 }.
    # Very old version files don't say; they all ran on Java 8.
    def java
      java = data["javaVersion"] || { "component" => "jre-legacy", "majorVersion" => 8 }
      { component: java.fetch("component"), major: java.fetch("majorVersion") }
    end

    def client_jar
      client = data.dig("downloads", "client") or raise BadResponseError, "version #{id} has no client download"
      FileRef.new(path: "#{id}/#{id}.jar", url: client.fetch("url"), sha1: client["sha1"], size: client["size"])
    end

    def asset_index
      index = data.fetch("assetIndex") { raise BadResponseError, "version #{id} has no asset index" }
      FileRef.new(path: "#{index.fetch('id')}.json", url: index.fetch("url"), sha1: index["sha1"], size: index["size"])
    end

    def asset_index_id = data.dig("assetIndex", "id")

    # The log4j configuration Mojang ships with each version. It also guards
    # against Log4Shell on versions with an old log4j, so it must be used.
    # Returns [argument template, FileRef] or nil.
    def logging
      client = data.dig("logging", "client") or return nil
      file = client.fetch("file")
      [client.fetch("argument"),
       FileRef.new(path: file.fetch("id"), url: file.fetch("url"), sha1: file["sha1"], size: file["size"])]
    end

    # The libraries that apply on +platform+, in file order, without duplicates.
    def libraries(platform)
      seen = {}
      data.fetch("libraries", []).filter_map do |lib|
        next unless Rules.allows?(lib["rules"], platform: platform)

        library = build_library(lib, platform)
        key = library.artifact&.path || library.natives&.path
        next if key.nil? || seen[key]

        seen[key] = true
        library
      end
    end

    private

    def build_library(lib, platform)
      name = lib.fetch("name")
      downloads = lib["downloads"] || {}

      natives = nil
      if (classifier = lib.dig("natives", platform.os))
        classifier = classifier.gsub("${arch}", platform.bits)
        natives = file_ref(downloads.dig("classifiers", classifier), "#{name}:#{classifier}", lib)
      end

      # Old-style natives entries usually have no main artifact of their own.
      artifact = downloads["artifact"] ? file_ref(downloads["artifact"], name, lib) : nil
      artifact ||= file_ref(nil, name, lib) if natives.nil? && downloads.empty?

      Library.new(name: name, artifact: artifact, natives: natives, exclude: lib.dig("extract", "exclude") || [])
    end

    # From a "downloads" entry when there is one, otherwise from the Maven name
    # and the library's repository URL.
    def file_ref(download, maven_name, lib)
      if download
        FileRef.new(path: download["path"] || Maven.path(maven_name), url: download.fetch("url"),
                    sha1: download["sha1"], size: download["size"])
      else
        path = Maven.path(maven_name)
        FileRef.new(path: path, url: (lib["url"] || LIBRARIES_URL).chomp("/") + "/" + path, sha1: nil, size: nil)
      end
    end
  end
end
