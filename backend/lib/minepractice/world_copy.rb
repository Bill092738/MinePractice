# frozen_string_literal: true

require "fileutils"
require "securerandom"
require "time"
require_relative "errors"

module MinePractice
  # Copies the worlds of one game folder into another, for every change of an
  # instance's folder (preparing it for mods, going back to the shared folder
  # after removing the loader). Only worlds are copied: options, screenshots
  # and resource packs stay behind. The source is never changed.
  #
  # A copy is planned first (WorldCopy.plan), so the player can answer every
  # question (which worlds clash with ones already there) before anything
  # happens; #run then copies into a staging folder next to the destination's
  # worlds and only moves the worlds into place once everything was copied.
  # Cancelled, failed or out of space, the destination is left as it was.
  class WorldCopy
    # A copy larger than this, or with more files, gets a progress window:
    # below both, even a slow laptop drive finishes in about two seconds.
    LARGE_BYTES = 64 * 1024 * 1024
    LARGE_FILES = 1000
    CHUNK = 1024 * 1024
    PROGRESS_INTERVAL = 0.25
    RESOLUTIONS = %w[keep_both replace skip].freeze
    STAGING_PREFIX = ".minepractice-incoming-"
    # Next to saves/ (so the game doesn't list them), never deleted by the launcher.
    BACKUPS = "minepractice-backups"
    CANCELLED = "Copying the worlds was cancelled. Nothing was changed."

    # +conflict+: a world of that name is already in the destination.
    # +played_with_mods+: the world was played with a mod loader.
    World = Data.define(:name, :bytes, :files, :conflict, :played_with_mods) do
      def to_h = { name: name, bytes: bytes, files: files, conflict: conflict, played_with_mods: played_with_mods }
    end

    Plan = Data.define(:from, :to, :worlds, :bytes, :files, :large) do
      def conflicts = worlds.select(&:conflict)
      def to_h = { worlds: worlds.map(&:to_h), bytes: bytes, files: files, large: large }
    end

    # The worlds in <from_game_dir>/saves (folders with a level.dat) and what
    # copying them to <to_game_dir>/saves takes. +played_with_mods+ is said of
    # every world in the source. Copying a folder to itself copies nothing.
    def self.plan(from_game_dir, to_game_dir, played_with_mods: false)
      from = File.expand_path(from_game_dir)
      to = File.expand_path(to_game_dir)
      worlds = from == to ? [] : world_names(File.join(from, "saves")).map do |name|
        files, bytes = measure(File.join(from, "saves", name))
        World.new(name: name, bytes: bytes, files: files, played_with_mods: played_with_mods,
                  conflict: File.exist?(File.join(to, "saves", name)) || File.symlink?(File.join(to, "saves", name)))
      end
      bytes = worlds.sum(&:bytes)
      files = worlds.sum(&:files)
      Plan.new(from: from, to: to, worlds: worlds, bytes: bytes, files: files,
               large: bytes > LARGE_BYTES || files > LARGE_FILES)
    end

    def self.world_names(saves)
      return [] unless File.directory?(saves)

      Dir.children(saves).sort.select do |name|
        path = File.join(saves, name)
        !name.start_with?(".") && !File.symlink?(path) && File.directory?(path) && File.file?(File.join(path, "level.dat"))
      end
    end

    # [files, bytes] under +dir+, symbolic links left out.
    def self.measure(dir)
      files = 0
      bytes = 0
      each_file(dir) do |_relative, stat|
        files += 1
        bytes += stat.size
      end
      [files, bytes]
    end

    # Yields the relative path and File::Stat of every regular file under
    # +dir+, depth first. Symbolic links are skipped, never followed.
    def self.each_file(dir, relative = nil, &block)
      Dir.children(relative ? File.join(dir, relative) : dir).sort.each do |name|
        rel = relative ? File.join(relative, name) : name
        stat = File.lstat(File.join(dir, rel))
        if stat.directory? then each_file(dir, rel, &block)
        elsif stat.file? then yield rel, stat
        end
      end
    end

    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, now: -> { Time.now })
      @clock = clock
      @now = now
    end

    # Copies the worlds of +plan+. +resolutions+: world name to "keep_both"
    # (the copy gets a free name, "My World (2)"), "replace" (the world
    # already there goes to minepractice-backups/ first) or "skip"; every
    # conflict needs one. +progress+ gets stage "copying" with file and byte
    # counts and the file being copied, a few times a second. +cancelled+ is
    # asked between chunks; when it says true, the copy stops with
    # CancelledError.
    #
    # Returns {copied: [names], skipped: [names], renamed: {name => new name},
    # backups: [{world:, path:}]}.
    def run(plan, resolutions: {}, progress: ->(**) {}, cancelled: -> { false })
      check(plan, resolutions)
      worlds = plan.worlds.reject { |w| resolutions[w.name] == "skip" }
      saves = File.join(plan.to, "saves")
      staging = nil
      begin
        FileUtils.mkdir_p(saves)
        staging = File.join(saves, "#{STAGING_PREFIX}#{SecureRandom.hex(6)}")
        Dir.mkdir(staging)
        copy_all(plan, worlds, staging, progress, cancelled)
        raise CancelledError, CANCELLED if cancelled.call # the last chance, before anything is moved
        place(worlds, staging, saves, plan.to, resolutions)
          .merge(skipped: plan.worlds.map(&:name) - worlds.map(&:name))
      rescue Errno::ENOSPC, Errno::EDQUOT
        raise DiskFullError, "The disk is full: there wasn't room to copy the worlds to #{plan.to}. Nothing was changed."
      rescue SystemCallError, IOError => e
        raise CopyError, "Copying the worlds to #{plan.to} failed (#{e.message}). Nothing was changed."
      ensure
        FileUtils.rm_rf(staging) if staging
      end
    end

    private

    def check(plan, resolutions)
      raise InvalidRequestError, "\"resolutions\" must be an object" unless resolutions.is_a?(Hash)

      bad = resolutions.values.reject { |r| RESOLUTIONS.include?(r) }
      unless bad.empty?
        raise InvalidRequestError, "a resolution must be one of #{RESOLUTIONS.join(', ')}, not #{bad.first.inspect}"
      end

      fresh = self.class.plan(plan.from, plan.to)
      if fresh.worlds.map { |w| [w.name, w.conflict] } != plan.worlds.map { |w| [w.name, w.conflict] }
        raise FolderConflictError, "The worlds in #{plan.from} or #{plan.to} changed. Look at them again."
      end

      unanswered = plan.conflicts.reject { |w| resolutions.key?(w.name) }.map(&:name)
      return if unanswered.empty?

      raise FolderConflictError, "#{plan.to} already has #{unanswered.join(', ')}. Choose whether to keep both, " \
                                 "replace or skip #{unanswered.size == 1 ? 'it' : 'each one'}."
    end

    def copy_all(plan, worlds, staging, progress, cancelled)
      state = { files_done: 0, files_total: worlds.sum(&:files), bytes_done: 0, bytes_total: worlds.sum(&:bytes) }
      last = nil
      report = lambda do |current, force: false|
        now = @clock.call
        next if !force && last && now - last < PROGRESS_INTERVAL

        last = now
        progress.call(stage: "copying", **state, current: current)
      end

      expected = {}
      worlds.each do |world|
        source = File.join(plan.from, "saves", world.name)
        target = File.join(staging, world.name)
        Dir.mkdir(target)
        self.class.each_file(source) do |relative, stat|
          dest = File.join(target, relative)
          FileUtils.mkdir_p(File.dirname(dest))
          copy_file(File.join(source, relative), dest, stat) do |n|
            raise CancelledError, CANCELLED if cancelled.call

            state[:bytes_done] += n
            report.call(File.join(world.name, relative))
          end
          state[:files_done] += 1
          expected[dest] = stat.size
          report.call(File.join(world.name, relative))
        end
        copy_directory_times(source, target)
      end
      report.call(nil, force: true)
      verify(expected)
    end

    # Copies one file in chunks, yielding each chunk's size, and keeps its times.
    def copy_file(from, to, stat)
      File.open(from, "rb") do |input|
        File.open(to, "wb") do |output|
          while (chunk = input.read(CHUNK))
            write_chunk(output, chunk)
            yield chunk.bytesize
          end
        end
      end
      yield 0 if stat.size.zero? # so even a folder of empty files can be cancelled
      File.utime(stat.atime, stat.mtime, to)
    end

    def write_chunk(output, chunk) = output.write(chunk)

    def copy_directory_times(source, target)
      Dir.glob("**/", base: source).sort.reverse.each do |relative|
        from = File.join(source, relative)
        next if File.symlink?(from.chomp("/"))

        to = File.join(target, relative)
        File.utime(File.atime(from), File.mtime(from), to) if File.directory?(to)
      end
      File.utime(File.atime(source), File.mtime(source), target)
    end

    # Each copied file has the size of the file it was copied from. Reading
    # everything again to hash it would double the time on slow drives; a
    # size check and no errors is what file managers do too.
    def verify(expected)
      expected.each do |path, size|
        next if File.size?(path).to_i == size

        raise CopyError, "#{path} wasn't copied whole (#{File.size?(path).to_i} of #{size} bytes). Nothing was changed."
      end
    end

    # Moves the copied worlds from the staging folder into saves/, one
    # rename each (the same folder, so instant). Worlds that keep their
    # names go first, so a copy that needs a free name ("A (2)") can't take
    # the name of another world being copied.
    def place(worlds, staging, saves, game_dir, resolutions)
      renamed = {}
      backups = []
      keep_both, fixed = worlds.partition { |world| world.conflict && resolutions.fetch(world.name) == "keep_both" }
      (fixed + keep_both).each do |world|
        target = File.join(saves, world.name)
        if world.conflict
          case resolutions.fetch(world.name)
          when "keep_both"
            target = free_name(saves, world.name)
            renamed[world.name] = File.basename(target)
          when "replace"
            backup = backup_path(game_dir, world.name)
            FileUtils.mkdir_p(File.dirname(backup))
            File.rename(File.join(saves, world.name), backup)
            backups << { world: world.name, path: backup }
          end
        end
        File.rename(File.join(staging, world.name), target)
      end
      { copied: worlds.map(&:name), renamed: renamed, backups: backups }
    end

    def free_name(dir, name)
      n = 2
      n += 1 while File.exist?(File.join(dir, "#{name} (#{n})")) || File.symlink?(File.join(dir, "#{name} (#{n})"))
      File.join(dir, "#{name} (#{n})")
    end

    # <game dir>/minepractice-backups/<name> <date time>, which says what it
    # is to a player who finds it. No colons: Windows doesn't allow them.
    def backup_path(game_dir, name)
      base = File.join(game_dir, BACKUPS, "#{name} #{@now.call.strftime('%Y-%m-%d %H-%M-%S')}")
      path = base
      n = 1
      path = "#{base} (#{n += 1})" while File.exist?(path)
      path
    end
  end
end
