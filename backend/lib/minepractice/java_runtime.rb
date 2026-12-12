# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "downloader"
require_relative "errors"

module MinePractice
  # The Java runtimes Mojang publishes for the official launcher, installed
  # into runtimes/<component> in the data dir. Every version file names the
  # component it needs (e.g. "java-runtime-delta" for Java 21), so the player
  # never has to install or choose a Java.
  #
  # Each component has a manifest listing its files (with hashes), folders and
  # symlinks. When a runtime is installed, the manifest's SHA-1 is saved next to
  # it, so an unchanged runtime is recognized without checking every file.
  class JavaRuntime
    ALL_URL = "https://launchermeta.mojang.com/v1/products/java-runtime/" \
              "2ec0cc96c44e5a76b9c8b7c39df7210883d12871/all.json"

    # A component to install: the downloads plus the steps after them.
    Plan = Data.define(:component, :dir, :manifest_sha1, :downloads, :executables, :links, :up_to_date)

    def initialize(layout:, http:, platform:)
      @layout = layout
      @http = http
      @platform = platform
    end

    # Path to the java executable of an installed component.
    def java_path(component)
      dir = @layout.runtime_dir(component)
      case @platform.os
      when "windows" then File.join(dir, "bin", "javaw.exe")
      when "osx" then File.join(dir, "jre.bundle", "Contents", "Home", "bin", "java")
      else File.join(dir, "bin", "java")
      end
    end

    # Works out what installing +component+ needs. Fetches Mojang's runtime list
    # and the component's manifest. Returns a Plan whose +downloads+ is empty if
    # the runtime is already installed. Removes an outdated installed version.
    def plan(component)
      dir = @layout.runtime_dir(component)
      entry = runtime_entry(component)
      manifest_sha1 = entry.dig("manifest", "sha1")
      installed = installed_sha1(component)
      if installed == manifest_sha1 && File.file?(java_path(component))
        return Plan.new(component: component, dir: dir, manifest_sha1: manifest_sha1, downloads: [],
                        executables: [], links: [], up_to_date: true)
      end

      # Mojang updated a runtime we had fully installed: start clean, since the
      # downloader would keep an old file that happens to have the new size. (An
      # interrupted first install has no marker, and keeps its files to resume.)
      if installed
        FileUtils.rm_rf(dir)
        File.delete(marker(component))
      end

      files = @http.get_json(entry.dig("manifest", "url")).fetch("files")
      downloads = []
      executables = []
      links = []
      files.each do |name, file|
        target = File.join(dir, name)
        case file["type"]
        when "file"
          raw = file.dig("downloads", "raw")
          downloads << Download.new(url: raw.fetch("url"), path: target, sha1: raw["sha1"], size: raw["size"])
          executables << target if file["executable"]
        when "link"
          links << [target, file.fetch("target")]
        end
      end
      Plan.new(component: component, dir: dir, manifest_sha1: manifest_sha1, downloads: downloads,
               executables: executables, links: links, up_to_date: false)
    rescue KeyError, NoMethodError, TypeError => e
      raise BadResponseError, "unexpected Java runtime manifest for #{component}: #{e.message}"
    end

    # After the plan's downloads are done: make files executable, create the
    # links, and record the installed version.
    def finish(plan)
      return if plan.up_to_date

      plan.executables.each { |path| File.chmod(0o755, path) }
      plan.links.each { |path, target| link(path, target) }
      File.write(marker(plan.component), plan.manifest_sha1)
    end

    private

    def runtime_entry(component)
      all = @http.get_json(ALL_URL)
      available = all.dig(@platform.java_runtime_key, component)
      if available.nil? || available.empty?
        raise UnsupportedError, "Mojang has no #{component} Java runtime for #{@platform.java_runtime_key}"
      end

      available.first
    end

    def link(path, target)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.rm_f(path)
      if @platform.windows?
        # Symlinks need extra rights on Windows; a copy works just as well.
        FileUtils.cp(File.expand_path(target, File.dirname(path)), path)
      else
        File.symlink(target, path)
      end
    end

    def marker(component) = File.join(@layout.runtimes, "#{component}.sha1")

    def installed_sha1(component)
      File.read(marker(component)).strip
    rescue Errno::ENOENT
      nil
    end
  end
end
