# frozen_string_literal: true

require_relative "test_helper"

class WorldCopyTest < Minitest::Test
  WorldCopy = MinePractice::WorldCopy

  def setup
    @dir = Dir.mktmpdir("mp-copy")
    @from = File.join(@dir, "from")
    @to = File.join(@dir, "to")
  end

  def teardown = FileUtils.rm_rf(@dir)

  # A world folder with a level.dat and +files+ more files of +size+ bytes.
  def world(game_dir, name, files: 2, size: 10, content: "x")
    path = File.join(game_dir, "saves", name)
    FileUtils.mkdir_p(File.join(path, "region"))
    File.write(File.join(path, "level.dat"), "level of #{name}")
    files.times { |i| File.write(File.join(path, "region", "r.#{i}.mca"), content * size) }
    path
  end

  def copy(**options) = WorldCopy.new(now: -> { Time.new(2026, 12, 17, 18, 30, 5) }, **options)

  def test_plan_counts_worlds_and_finds_conflicts
    world(@from, "A", files: 3, size: 100)
    world(@from, "B", files: 1, size: 5)
    FileUtils.mkdir_p(File.join(@from, "saves", "not a world"))
    world(@to, "B")
    plan = WorldCopy.plan(@from, @to, played_with_mods: true)

    assert_equal %w[A B], plan.worlds.map(&:name)
    a, b = plan.worlds
    assert_equal [4, 300 + "level of A".size, false], [a.files, a.bytes, a.conflict]
    assert b.conflict
    assert(plan.worlds.all?(&:played_with_mods))
    assert_equal [6, a.bytes + b.bytes], [plan.files, plan.bytes]
    refute plan.large
    assert_equal({ worlds: plan.worlds.map(&:to_h), bytes: plan.bytes, files: plan.files, large: false }, plan.to_h)
  end

  def test_large_by_files_or_bytes
    world(@from, "Many", files: WorldCopy::LARGE_FILES, size: 1)
    assert WorldCopy.plan(@from, @to).large

    FileUtils.rm_rf(File.join(@from, "saves"))
    path = world(@from, "Big", files: 0)
    File.open(File.join(path, "big.dat"), "wb") { |f| f.truncate(WorldCopy::LARGE_BYTES + 1) }
    assert WorldCopy.plan(@from, @to).large
  end

  def test_no_saves_and_same_folder
    assert_empty WorldCopy.plan(@from, @to).worlds
    world(@from, "A")
    assert_empty WorldCopy.plan(@from, File.join(@from, ".")).worlds
  end

  def test_copies_worlds_and_keeps_the_source
    source = world(@from, "A", files: 2, size: 3)
    File.utime(Time.at(1_000_000), Time.at(1_000_000), File.join(source, "level.dat"))
    events = []
    result = copy.run(WorldCopy.plan(@from, @to), progress: ->(**data) { events << data })

    copied = File.join(@to, "saves", "A")
    assert_equal "xxx", File.read(File.join(copied, "region", "r.1.mca"))
    assert_equal Time.at(1_000_000), File.mtime(File.join(copied, "level.dat"))
    assert File.file?(File.join(source, "level.dat"))
    assert_equal({ copied: ["A"], renamed: {}, backups: [], skipped: [] }, result)
    assert_equal ["A"], Dir.children(File.join(@to, "saves")) # no staging folder left behind

    last = events.last
    assert_equal "copying", last[:stage]
    assert_equal [3, 3, last[:bytes_total], last[:bytes_total]], last.values_at(:files_done, :files_total, :bytes_done, :bytes_total)
  end

  def test_keep_both_gives_the_copy_a_free_name
    world(@from, "A", content: "n")
    world(@to, "A", content: "o")
    FileUtils.mkdir_p(File.join(@to, "saves", "A (2)"))
    result = copy.run(WorldCopy.plan(@from, @to), resolutions: { "A" => "keep_both" })

    assert_equal({ "A" => "A (3)" }, result[:renamed])
    assert_equal "o" * 10, File.read(File.join(@to, "saves", "A", "region", "r.0.mca"))
    assert_equal "n" * 10, File.read(File.join(@to, "saves", "A (3)", "region", "r.0.mca"))
  end

  # "A (2)" comes along too, so the copy of "A" can't take that name.
  def test_keep_both_skips_the_names_of_worlds_being_copied
    world(@from, "A", content: "n")
    world(@from, "A (2)", content: "m")
    world(@to, "A", content: "o")
    result = copy.run(WorldCopy.plan(@from, @to), resolutions: { "A" => "keep_both" })

    assert_equal({ "A" => "A (3)" }, result[:renamed])
    assert_equal ["A", "A (2)"], result[:copied]
    assert_equal "o" * 10, File.read(File.join(@to, "saves", "A", "region", "r.0.mca"))
    assert_equal "m" * 10, File.read(File.join(@to, "saves", "A (2)", "region", "r.0.mca"))
    assert_equal "n" * 10, File.read(File.join(@to, "saves", "A (3)", "region", "r.0.mca"))
  end

  def test_replace_keeps_a_backup_next_to_saves
    world(@from, "A", content: "n")
    world(@to, "A", content: "o")
    result = copy.run(WorldCopy.plan(@from, @to), resolutions: { "A" => "replace" })

    backup = File.join(@to, "minepractice-backups", "A 2026-12-17 18-30-05")
    assert_equal [{ world: "A", path: backup }], result[:backups]
    assert_equal "o" * 10, File.read(File.join(backup, "region", "r.0.mca"))
    assert_equal "n" * 10, File.read(File.join(@to, "saves", "A", "region", "r.0.mca"))
  end

  def test_skip
    world(@from, "A", content: "n")
    world(@from, "B")
    world(@to, "A", content: "o")
    result = copy.run(WorldCopy.plan(@from, @to), resolutions: { "A" => "skip" })

    assert_equal [["B"], ["A"]], result.values_at(:copied, :skipped)
    assert_equal "o" * 10, File.read(File.join(@to, "saves", "A", "region", "r.0.mca"))
  end

  def test_a_conflict_needs_an_answer
    world(@from, "A")
    world(@to, "A")
    error = assert_raises(MinePractice::FolderConflictError) { copy.run(WorldCopy.plan(@from, @to)) }

    assert_equal "folder_conflict", error.code
    assert_raises(MinePractice::InvalidRequestError) do
      copy.run(WorldCopy.plan(@from, @to), resolutions: { "A" => "merge" })
    end
  end

  def test_a_changed_plan_fails_and_copies_nothing
    world(@from, "A")
    plan = WorldCopy.plan(@from, @to)
    world(@to, "A")

    assert_raises(MinePractice::FolderConflictError) { copy.run(plan, resolutions: { "A" => "replace" }) }
    assert_equal "level of A", File.read(File.join(@to, "saves", "A", "level.dat"))
    refute File.exist?(File.join(@to, "minepractice-backups"))
  end

  def test_cancel_half_way_leaves_the_destination_as_it_was
    world(@from, "A", files: 4)
    world(@from, "B", files: 4)
    world(@to, "Old")
    chunks = 0
    assert_raises(MinePractice::CancelledError) do
      copy.run(WorldCopy.plan(@from, @to), cancelled: -> { (chunks += 1) > 5 })
    end

    assert_equal ["Old"], Dir.children(File.join(@to, "saves"))
    assert File.file?(File.join(@from, "saves", "A", "level.dat"))
  end

  def test_symbolic_links_are_skipped
    source = world(@from, "A")
    File.write(File.join(@dir, "secret"), "outside")
    File.symlink(File.join(@dir, "secret"), File.join(source, "link"))
    File.symlink(@dir, File.join(source, "dirlink"))
    File.symlink(source, File.join(@from, "saves", "Linked world"))
    plan = WorldCopy.plan(@from, @to)

    assert_equal ["A"], plan.worlds.map(&:name)
    assert_equal 3, plan.worlds.first.files
    copy.run(plan)
    refute File.exist?(File.join(@to, "saves", "A", "link"))
    refute File.exist?(File.join(@to, "saves", "A", "dirlink"))
  end

  def test_a_full_disk_cleans_up
    world(@from, "A")
    world(@to, "Old")
    full = Class.new(WorldCopy) do
      def write_chunk(*) = raise(Errno::ENOSPC)
    end
    error = assert_raises(MinePractice::DiskFullError) { full.new.run(WorldCopy.plan(@from, @to)) }

    assert_equal "disk_full", error.code
    assert_equal ["Old"], Dir.children(File.join(@to, "saves"))
  end

  def test_an_unreadable_world_fails_to_plan_through_the_api
    skip "root reads everything" if Process.uid.zero?
    dir = File.join(@dir, "data")
    api = fake_api(dir: dir)
    api.call("instances.create", { "version" => "1.21.4" })
    region = File.dirname(world(File.join(dir, "game"), "A"))
    locked = File.join(region, "A", "region")
    File.chmod(0o000, locked)
    error = assert_raises(MinePractice::CopyError) { api.call("instances.folder_plan", { "id" => "1.21.4", "folder" => "own" }) }

    assert_equal "copy_failed", error.code
  ensure
    File.chmod(0o755, locked) if locked
  end

  def test_progress_is_rate_limited
    world(@from, "A", files: 50)
    time = 0.0
    events = []
    copy(clock: -> { time += 0.01 }).run(WorldCopy.plan(@from, @to), progress: ->(**data) { events << data })

    assert_operator events.size, :<, 20
    assert_equal 51, events.last[:files_done]
  end
end
