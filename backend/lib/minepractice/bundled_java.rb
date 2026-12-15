# frozen_string_literal: true

require "fileutils"

module MinePractice
  # The Java runtime that comes with the launcher: Eclipse Temurin, in both
  # packages (see .locate). Versions that need its major version (Java 25
  # for current Minecraft) use it instead of downloading Mojang's runtime, so
  # they start on the first try without a Java download. Older versions still
  # get Java 8, 17 or 21 from Mojang (JavaRuntime).
  #
  # The game doesn't run Java from the package itself. It runs from a copy in
  # runtimes/bundled-<version> in the data dir, made the first time it's
  # needed: the game keeps running when the launcher closes, but the AppImage's
  # files disappear then, and on Windows an update can't replace files a
  # running game holds open. Copies of older bundled versions are removed once
  # no game uses them.
  class BundledJava
    PREFIX = "bundled-"

    # The bundled runtime, or nil if there is none (in the source tree, for
    # example, where the launcher downloads Mojang's runtimes as before):
    # 1. MINEPRACTICE_BUNDLED_JAVA, a Java home folder (the AppImage's AppRun
    #    sets it to the runtime in usr/share/minepractice/java)
    # 2. backend/java, where the MSI puts it
    def self.locate(env = ENV, backend: File.expand_path("../..", __dir__))
      override = env["MINEPRACTICE_BUNDLED_JAVA"]
      home = override.nil? || override.empty? ? File.join(backend, "java") : override
      release = read_release(home)
      release && new(home: home, release: release)
    end

    # The Java home's "release" file, as a Hash; nil if it has none.
    def self.read_release(home)
      File.foreach(File.join(home, "release")).to_h do |line|
        key, value = line.chomp.split("=", 2)
        [key, value.to_s.delete_prefix('"').delete_suffix('"')]
      end
    rescue Errno::ENOENT, Errno::ENOTDIR
      nil
    end

    attr_reader :home

    def initialize(home:, release:)
      @home = home
      @release = release
    end

    # The Java major version, e.g. 25.
    def major = @release.fetch("JAVA_VERSION", "0")[/\A(?:1\.)?(\d+)/, 1].to_i

    # e.g. "25.0.5.1+2"; names the copy in the data dir.
    def version = @release["SEMANTIC_VERSION"] || @release.fetch("JAVA_VERSION", "unknown")

    # A short description, e.g. "Temurin-25.0.5.1+2".
    def description = @release["IMPLEMENTOR_VERSION"] || "Java #{version}"

    # Copies the runtime into +layout+'s runtimes folder unless it's there
    # already, and returns the path of its java executable. Raises
    # SystemCallError if it can't be copied (a full disk, say).
    def install(layout, platform)
      dir = File.join(layout.runtimes, "#{PREFIX}#{version.tr('/\\:', '_')}")
      copy(dir) unless File.directory?(dir)
      remove_older(layout.runtimes, keep: dir)
      java_path(dir, platform)
    end

    private

    def java_path(dir, platform)
      File.join(dir, "bin", platform.windows? ? "javaw.exe" : "java")
    end

    # Copies to a temporary folder first and renames it, so a half-made copy
    # is never used. Two launches at once both copy; the first rename wins.
    def copy(dir)
      FileUtils.mkdir_p(File.dirname(dir))
      tmp = "#{dir}.#{Process.pid}.#{Thread.current.object_id}.tmp"
      FileUtils.rm_rf(tmp)
      FileUtils.cp_r(home, tmp, preserve: true)
      begin
        File.rename(tmp, dir)
      rescue SystemCallError
        raise unless File.directory?(dir)
      end
    ensure
      FileUtils.rm_rf(tmp) if tmp && File.exist?(tmp)
    end

    # Older bundled copies, from earlier launcher versions, unless a game
    # still runs from them.
    def remove_older(runtimes, keep:)
      Dir.glob(File.join(runtimes, "#{PREFIX}*")).each do |old|
        next if old == keep || old.end_with?(".tmp") || !File.directory?(old)

        remove_unless_in_use(old)
      end
    end

    def remove_unless_in_use(dir)
      if Gem.win_platform?
        # Windows can't rename a folder while a program inside it runs, so a
        # rename that works means nothing uses it.
        trash = "#{dir}.#{Process.pid}.old.tmp"
        File.rename(dir, trash)
        FileUtils.rm_rf(trash)
      else
        FileUtils.rm_rf(dir) unless running_from?(dir)
      end
    rescue SystemCallError
      nil # in use, or already gone: try again next time
    end

    # Whether a process runs an executable inside +dir+ (Linux's /proc).
    def running_from?(dir)
      prefix = File.join(File.realpath(dir), "")
      Dir.glob("/proc/[0-9]*/exe").any? do |exe|
        File.readlink(exe).start_with?(prefix)
      rescue SystemCallError
        false
      end
    end
  end
end
