# frozen_string_literal: true

require "fileutils"
require "json"
require "time"
require_relative "asset_index"
require_relative "bundled_java"
require_relative "downloader"
require_relative "errors"
require_relative "forge_installer"
require_relative "http"
require_relative "java_runtime"
require_relative "json_file"
require_relative "loaders"
require_relative "platform"
require_relative "shaders"
require_relative "version_details"
require_relative "version_manifest"
require_relative "zip_reader"

module MinePractice
  # Makes a version ready to launch: its version file, client jar, libraries,
  # natives, assets, log configuration and Java runtime (the bundled one when
  # it's the version's Java, else Mojang's). Running it again only
  # fetches what's missing. Once a version is installed it can be launched
  # offline: the version file and Java runtime are reused when Mojang can't be
  # reached.
  class Installer
    # Everything LaunchCommand needs about an installed version.
    Installed = Data.define(:details, :libraries, :asset_index, :java_path, :layout)

    # +bundled_java+: the BundledJava that comes with the launcher, or nil.
    # +shader_patcher+: optional callable for OptiFine Patcher (tests).
    # +processor_runner+: optional callable for Forge/NeoForge processors (tests).
    def initialize(layout:, http: Http.new, platform: Platform.current, downloader: Downloader.new,
                   bundled_java: nil, shader_patcher: nil, processor_runner: nil)
      @layout = layout
      @http = http
      @platform = platform
      @downloader = downloader
      @bundled_java = bundled_java
      @shader_patcher = shader_patcher
      @processor_runner = processor_runner
    end

    # +progress+ is called with keyword arguments: always +stage+ ("version",
    # "loader", "shader", "java", "assets", "downloading", "natives", "done"),
    # plus file and byte counts while downloading. +game_dir+ is where very old
    # versions get their resources/ copied. With +java_path+, that Java is used
    # and no Java runtime is downloaded; so is the bundled Java, if it has the
    # major version the version file asks for.
    #
    # With +loader+ ({"type" => "fabric", "version" => "0.16.9"}), the mod
    # loader's version of +version_id+ is installed too, and is what the
    # result launches. Its version file is fetched once and kept.
    #
    # With +shader+ ({"type" => "optifine", "version" => "HD_U_J2"}) and no
    # +loader+, OptiFine's profile is built on top of vanilla and launched.
    def install(version_id, game_dir: @layout.game_dir, java_path: nil, loader: nil, shader: nil, progress: ->(**) {})
      progress.call(stage: "version")
      vanilla = details = version_details(version_id)
      optifine = loader.nil? && shader && shader["type"] == "optifine"
      installer_loader = loader && Loaders.installer_based?(loader["type"])
      if loader && !installer_loader
        progress.call(stage: "loader")
        details = VersionDetails.merge(vanilla, VersionDetails.new(loader_profile(loader, version_id)))
      end

      progress.call(stage: "java")
      java = JavaRuntime.new(layout: @layout, http: @http, platform: @platform)
      java_path ||= bundled_java_path(details)
      runtime = java_path ? nil : java_plan(java, details.java[:component])
      resolved_java = java_path || java.java_path(details.java[:component])

      if optifine || installer_loader
        progress.call(stage: optifine ? "shader" : "loader")
        client = vanilla.client_jar
        vanilla_jar = @layout.client_jar(vanilla.jar_id)
        needed = [Download.new(url: client.url, path: vanilla_jar, sha1: client.sha1, size: client.size)]
        needed.concat(runtime.downloads) if runtime
        @downloader.fetch_all(needed, progress: lambda { |p|
          progress.call(stage: "downloading", files_done: p.files_done, files_total: p.files_total,
                        bytes_done: p.bytes_done, bytes_total: p.bytes_total)
        })
        if runtime
          java.finish(runtime)
          runtime = nil
        end
        if optifine
          profile = optifine_profile(shader, version_id, vanilla_jar: vanilla_jar, java_path: resolved_java)
          details = VersionDetails.merge(vanilla, VersionDetails.new(profile), allow_legacy: true)
        else
          profile = installer_loader_profile(loader, version_id, vanilla_jar: vanilla_jar, java_path: resolved_java,
                                                                 progress: progress)
          details = VersionDetails.merge(vanilla, VersionDetails.new(profile), allow_legacy: loader["type"] == "forge")
        end
      end

      progress.call(stage: "assets")
      index = asset_index(details)
      libraries = details.libraries(@platform)

      downloads = [*game_downloads(details, libraries), *index.downloads(@layout), *runtime&.downloads]
      @downloader.fetch_all(downloads, progress: lambda { |p|
        progress.call(stage: "downloading", files_done: p.files_done, files_total: p.files_total,
                      bytes_done: p.bytes_done, bytes_total: p.bytes_total)
      })
      java.finish(runtime) if runtime

      progress.call(stage: "natives")
      extract_natives(details, libraries)
      index.place_legacy_files(@layout, game_dir)

      write_marker(vanilla)
      write_marker(details) if loader || optifine
      progress.call(stage: "done")
      Installed.new(details: details, libraries: libraries, asset_index: index,
                    java_path: resolved_java, layout: @layout)
    end

    private

    # The version file, fetched through Mojang's manifest (or its saved copy).
    # If Mojang can't be reached, a previously downloaded copy is used.
    def version_details(id)
      path = @layout.version_json(id)
      begin
        entry = VersionManifest.fetch(http: @http, cache_path: @layout.version_manifest_cache).find(id)
      rescue HttpError
        raise unless File.file?(path)

        return VersionDetails.new(JSON.parse(File.read(path)))
      end
      raise InvalidRequestError, "Minecraft has no version #{id.inspect}" unless entry

      @downloader.fetch_all([Download.new(url: entry.url, path: path, sha1: entry.sha1)])
      VersionDetails.new(JSON.parse(File.read(path)))
    end

    # The loader's version file for +minecraft+, saved under our own id
    # (Layout#loader_version_id) the first time. A given loader version for a
    # given Minecraft version never changes, so a saved one is used as it is.
    def loader_profile(loader, minecraft)
      type = loader.fetch("type")
      version = loader.fetch("version")
      id = @layout.loader_version_id(type, minecraft, version)
      path = @layout.version_json(id)
      saved = JsonFile.read(path)
      return saved if saved.is_a?(Hash) && saved["id"] == id

      profile = Loaders.new(http: @http).profile(type, minecraft, version).merge("id" => id)
      JsonFile.write(path, profile)
      profile
    end

    def installer_loader_profile(loader, minecraft, vanilla_jar:, java_path:, progress:)
      type = loader.fetch("type")
      version = loader.fetch("version")
      id = @layout.loader_version_id(type, minecraft, version)
      path = @layout.version_json(id)
      saved = JsonFile.read(path)
      return saved if saved.is_a?(Hash) && saved["id"] == id

      url = Loaders.new(http: @http).installer_url(type, minecraft, version)
      installer_jar = File.join(@layout.version_dir(id), "#{type}-#{version}-installer.jar")
      @downloader.fetch_all([Download.new(url: url, path: installer_jar)])
      ForgeInstaller.new(downloader: @downloader, platform: @platform, processor_runner: @processor_runner)
                    .install(installer_jar: installer_jar, vanilla_jar: vanilla_jar, java_path: java_path,
                             id: id, layout: @layout, progress: progress)
    end

    def optifine_profile(shader, minecraft, vanilla_jar:, java_path:)
      version = shader.fetch("version")
      id = @layout.loader_version_id("optifine", minecraft, version)
      path = @layout.version_json(id)
      saved = JsonFile.read(path)
      return saved if saved.is_a?(Hash) && saved["id"] == id

      shaders = Shaders.new(http: @http, layout: @layout, patcher: @shader_patcher)
      installer_jar = File.join(@layout.version_dir(id), "OptiFine_#{minecraft}_#{version}.jar")
      @downloader.fetch_all([Download.new(url: shaders.optifine_download_url(minecraft, version), path: installer_jar)])
      shaders.build_optifine_profile(installer_jar: installer_jar, vanilla_jar: vanilla_jar, java_path: java_path,
                                     minecraft: minecraft, version: version, id: id, layout: @layout)
    end

    # The bundled Java, copied into the data dir, if this version wants its
    # major version; nil otherwise.
    def bundled_java_path(details)
      return nil unless @bundled_java && @bundled_java.major == details.java[:major]

      @bundled_java.install(@layout, @platform)
    rescue SystemCallError => e
      raise Error, "could not set up the bundled Java (#{@bundled_java.description}): #{e.message}"
    end

    def java_plan(java, component)
      java.plan(component)
    rescue HttpError
      raise unless File.file?(java.java_path(component))

      # Offline, with the runtime already installed: use it as it is.
      JavaRuntime::Plan.new(component: component, dir: @layout.runtime_dir(component), manifest_sha1: nil,
                            downloads: [], executables: [], links: [], up_to_date: true)
    end

    def asset_index(details)
      ref = details.asset_index
      path = @layout.asset_index(details.asset_index_id)
      @downloader.fetch_all([Download.new(url: ref.url, path: path, sha1: ref.sha1, size: ref.size)])
      AssetIndex.new(details.asset_index_id, JSON.parse(File.read(path)))
    end

    def game_downloads(details, libraries)
      client = details.client_jar
      downloads = [Download.new(url: client.url, path: @layout.client_jar(details.jar_id), sha1: client.sha1,
                                size: client.size)]
      libraries.each do |lib|
        [lib.artifact, lib.natives].compact.each do |ref|
          next unless ref.url

          downloads << Download.new(url: ref.url, path: File.join(@layout.libraries, ref.path), sha1: ref.sha1,
                                    size: ref.size)
        end
      end
      if (logging = details.logging)
        ref = logging[1]
        downloads << Download.new(url: ref.url, path: @layout.log_config(ref.path), sha1: ref.sha1, size: ref.size)
      end
      downloads
    end

    # Marks the version as completely installed, so the UI can show it.
    def write_marker(details)
      FileUtils.mkdir_p(@layout.version_dir(details.id))
      File.write(@layout.installed_marker(details.id),
                 JSON.generate(java: details.java[:component], installed_at: Time.now.utc.iso8601))
    end

    # Old versions keep native libraries in separate jars, unpacked fresh before each launch.
    def extract_natives(details, libraries)
      dir = @layout.natives_dir(details.id)
      FileUtils.rm_rf(dir)
      FileUtils.mkdir_p(dir)
      libraries.select(&:natives).each do |lib|
        ZipReader.new(File.join(@layout.libraries, lib.natives.path)).extract(dir, exclude: lib.exclude)
      end
    end
  end
end
