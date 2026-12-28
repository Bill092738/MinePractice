# frozen_string_literal: true

require_relative "errors"
require_relative "maven"
require_relative "rules"

module MinePractice
  # One version's JSON file (e.g. versions/1.21.4/1.21.4.json): what to
  # download and how to start it. Handles both the modern format ("arguments",
  # natives as ordinary libraries) and the old one ("minecraftArguments",
  # separate "natives" jars that have to be unpacked).
  #
  # A mod loader's version file (Fabric's or Quilt's profile) is a patch on
  # top of a vanilla one ("inheritsFrom"); VersionDetails.merge puts the two
  # together into one that launches like any other.
  class VersionDetails
    LIBRARIES_URL = "https://libraries.minecraft.net/"

    # A file with Mojang's checksum. +path+ is relative to its root folder.
    FileRef = Data.define(:path, :url, :sha1, :size)

    # A library that applies to this platform. +artifact+ goes on the classpath;
    # +natives+ (old versions only) is a jar to unpack into the natives folder,
    # skipping names that start with an entry of +exclude+.
    Library = Data.define(:name, :artifact, :natives, :exclude)

    attr_reader :data

    # +child+ (a loader's version file) on top of +parent+ (the vanilla one
    # it inherits from): the parent's data with the child's id and main
    # class, the parent's arguments followed by the child's, and the child's
    # libraries followed by the parent's (a parent library the child also has,
    # in any version, is left out: the loader's copy wins). Everything else
    # (client jar, assets, Java, logging) is the parent's; "jar" names the
    # parent, whose client jar is used.
    def self.merge(parent, child, allow_legacy: false)
      if !parent.modern_arguments? && !allow_legacy
        raise BadResponseError, "#{child.id} builds on #{parent.id}, whose version file is too old to add a mod loader to"
      end

      child_libraries = child.data.fetch("libraries", [])
      taken = child_libraries.map { |lib| library_key(lib) }.compact.to_h { |key| [key, true] }
      libraries = child_libraries + parent.data.fetch("libraries", []).reject { |lib| taken[library_key(lib)] }
      merged = parent.data.merge("id" => child.id, "inheritsFrom" => parent.id, "jar" => parent.jar_id,
                                 "mainClass" => child.main_class, "libraries" => libraries)
      if parent.modern_arguments?
        arguments = %w[game jvm].to_h do |kind|
          [kind, Array(parent.data.dig("arguments", kind)) + Array(child.data.dig("arguments", kind))]
        end
        merged["arguments"] = arguments
      else
        if child.legacy_arguments && !child.legacy_arguments.empty?
          merged["minecraftArguments"] = child.legacy_arguments
        else
          extra = Array(child.game_arguments).select { |a| a.is_a?(String) }
          merged["minecraftArguments"] = [parent.legacy_arguments, *extra].compact.join(" ")
        end
      end
      new(merged)
    end

    # "group:artifact[:classifier]" of a library entry, the part that names
    # the library whatever its version; nil for an entry without a name.
    def self.library_key(lib)
      name = lib.is_a?(Hash) ? lib["name"] : nil
      return nil unless name.is_a?(String)

      group, artifact, _version, classifier = name.split("@", 2).first.split(":")
      [group, artifact, classifier].compact.join(":")
    end

    def initialize(data)
      raise BadResponseError, "a version file must be a JSON object" unless data.is_a?(Hash)

      @data = data
      %w[id mainClass].each { |key| raise BadResponseError, "version file has no #{key.inspect}" unless data[key] }
    end

    def id = data.fetch("id")
    # The version whose client jar this one plays: its own, or for a loader
    # version, the vanilla version it builds on.
    def jar_id = data["jar"] || id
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
      FileRef.new(path: "#{jar_id}/#{jar_id}.jar", url: client.fetch("url"), sha1: client["sha1"], size: client["size"])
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
    # Versions 1.13 to 1.18 list LWJGL's jars twice, the second time with the
    # natives for each system; a duplicate's natives are kept.
    def libraries(platform)
      found = {}
      data.fetch("libraries", []).each do |lib|
        next unless Rules.allows?(lib["rules"], platform: platform)

        library = build_library(lib, platform)
        key = library.artifact&.path || library.natives&.path
        next if key.nil?

        earlier = found[key]
        if earlier.nil?
          found[key] = library
        elsif earlier.natives.nil? && library.natives
          found[key] = earlier.with(natives: library.natives, exclude: library.exclude)
        end
      end
      found.values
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
    # and the library's repository URL. Loaders' version files put the
    # checksum and size of such a library in the entry itself.
    def file_ref(download, maven_name, lib)
      if download && download["url"].is_a?(String) && !download["url"].empty?
        FileRef.new(path: download["path"] || Maven.path(maven_name), url: download["url"],
                    sha1: download["sha1"], size: download["size"])
      elsif download
        FileRef.new(path: download["path"] || Maven.path(maven_name), url: nil,
                    sha1: download["sha1"], size: download["size"])
      elsif lib["local"] == true
        FileRef.new(path: Maven.path(maven_name), url: nil, sha1: nil, size: nil)
      else
        path = Maven.path(maven_name)
        own = maven_name == lib["name"]
        FileRef.new(path: path, url: (lib["url"] || LIBRARIES_URL).chomp("/") + "/" + path,
                    sha1: own ? lib["sha1"] : nil, size: own ? lib["size"] : nil)
      end
    end
  end
end
