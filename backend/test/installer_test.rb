# frozen_string_literal: true

require_relative "test_helper"

# Installs and "launches" a tiny made-up version end to end, through the Api,
# with every server faked.
class InstallerTest < Minitest::Test
  JAVA_ALL = MinePractice::JavaRuntime::ALL_URL
  NATIVES_ZIP = File.binread(File.join(FIXTURES, "zips", "natives.zip"))

  def sha1(body) = Digest::SHA1.hexdigest(body)

  def responses
    client = "client jar"
    lib = "library jar"
    log_config = "<Configuration/>"
    asset = "a sound"
    java_bin = "#!/bin/sh\necho java\n"
    index = { "objects" => { "minecraft/sounds/a.ogg" => { "hash" => sha1(asset), "size" => asset.bytesize } } }
    runtime_manifest = { "files" => {
      "bin" => { "type" => "directory" },
      "bin/java" => { "type" => "file", "executable" => true,
                      "downloads" => { "raw" => { "url" => "https://j/java", "sha1" => sha1(java_bin),
                                                  "size" => java_bin.bytesize } } },
      "bin/java-link" => { "type" => "link", "target" => "java" },
    } }
    version = {
      "id" => "test-1", "type" => "release", "mainClass" => "net.minecraft.client.main.Main",
      "javaVersion" => { "component" => "java-runtime-delta", "majorVersion" => 21 },
      "downloads" => { "client" => { "url" => "https://m/client.jar", "sha1" => sha1(client), "size" => client.bytesize } },
      "assetIndex" => { "id" => "t", "url" => "https://m/index.json", "sha1" => sha1(JSON.generate(index)),
                        "size" => JSON.generate(index).bytesize },
      "logging" => { "client" => { "argument" => "-Dlog4j.configurationFile=${path}",
                                   "file" => { "id" => "client.xml", "url" => "https://m/log.xml",
                                               "sha1" => sha1(log_config), "size" => log_config.bytesize } } },
      "libraries" => [
        { "name" => "com.example:lib:1.0",
          "downloads" => { "artifact" => { "path" => "com/example/lib/1.0/lib-1.0.jar", "url" => "https://m/lib.jar",
                                           "sha1" => sha1(lib), "size" => lib.bytesize } } },
        { "name" => "org.lwjgl.lwjgl:lwjgl-platform:2.9.4", "natives" => { "linux" => "natives-linux" },
          "extract" => { "exclude" => ["META-INF/"] },
          "downloads" => { "classifiers" => { "natives-linux" => {
            "path" => "org/lwjgl/lwjgl/lwjgl-platform/2.9.4/lwjgl-platform-2.9.4-natives-linux.jar",
            "url" => "https://m/natives.jar", "sha1" => sha1(NATIVES_ZIP), "size" => NATIVES_ZIP.bytesize,
          } } } },
      ],
      "minecraftArguments" => "--username ${auth_player_name} --gameDir ${game_directory}",
    }
    {
      MinePractice::VersionManifest::URL => {
        "latest" => { "release" => "test-1", "snapshot" => "test-1" },
        "versions" => [{ "id" => "test-1", "type" => "release", "url" => "https://m/test-1.json",
                         "sha1" => sha1(JSON.generate(version)), "releaseTime" => "2026-01-01T00:00:00+00:00" }],
      },
      "https://m/test-1.json" => JSON.generate(version),
      "https://m/client.jar" => client, "https://m/lib.jar" => lib, "https://m/log.xml" => log_config,
      "https://m/natives.jar" => NATIVES_ZIP, "https://m/index.json" => JSON.generate(index),
      "https://resources.download.minecraft.net/#{sha1(asset)[0, 2]}/#{sha1(asset)}" => asset,
      JAVA_ALL => { "linux" => { "java-runtime-delta" => [{ "manifest" => { "url" => "https://j/manifest.json",
                                                                             "sha1" => "m1" } }] } },
      "https://j/manifest.json" => runtime_manifest,
      "https://j/java" => java_bin,
    }
  end

  # Records the command instead of starting Java.
  class FakeRunner
    attr_reader :argv, :cwd

    # +during+ is called while the "game" runs.
    def initialize(during: -> {})
      @during = during
    end

    def run(argv, cwd:, log_path:, on_start:, on_log:)
      @argv = argv
      @cwd = cwd
      on_start.call(4242)
      @during.call
      on_log.call({ message: "hello from the game", level: "INFO", time: Time.at(0) })
      Struct.new(:exitstatus, :termsig).new(0, nil)
    end
  end

  # Collects events like the server would send them.
  class Recorder
    attr_reader :events

    def initialize = @events = []
    def progress(**data) = event("progress", **data)
    def event(name, **data) = @events << [name, data]
  end

  def api(dir, http, runner = FakeRunner.new)
    MinePractice::Api.new(http: http, env: { "MINEPRACTICE_HOME" => dir }, platform: LINUX,
                          downloader: make_downloader(http), game_runner: runner)
  end

  def test_installs_everything_a_version_needs
    Dir.mktmpdir do |dir|
      result = api(dir, FakeHttp.new(responses)).call("version.install", { "id" => "test-1" })
      layout = MinePractice::Paths::Layout.new(root: dir)

      assert_equal "client jar", File.read(layout.client_jar("test-1"))
      assert File.file?(File.join(dir, "libraries/com/example/lib/1.0/lib-1.0.jar"))
      assert File.file?(File.join(layout.natives_dir("test-1"), "liblwjgl.so"))
      refute File.exist?(File.join(layout.natives_dir("test-1"), "META-INF"))
      assert File.file?(layout.log_config("client.xml"))
      assert_equal 1, Dir.glob(File.join(dir, "assets/objects/*/*")).size
      assert_equal result[:java], File.join(dir, "runtimes/java-runtime-delta/bin/java")
      assert File.executable?(result[:java])
      assert_equal "java", File.readlink(File.join(dir, "runtimes/java-runtime-delta/bin/java-link"))
      assert_equal "m1", File.read(File.join(dir, "runtimes/java-runtime-delta.sha1"))
      assert_equal "java-runtime-delta", JSON.parse(File.read(layout.installed_marker("test-1")))["java"]
    end
  end

  def test_version_list_shows_what_is_installed
    Dir.mktmpdir do |dir|
      a = api(dir, FakeHttp.new(responses))
      assert_equal [false], a.call("versions.list")[:versions].map { |v| v[:installed] }

      a.call("version.install", { "id" => "test-1" })
      assert_equal [true], a.call("versions.list")[:versions].map { |v| v[:installed] }
    end
  end

  def test_failed_install_is_not_marked_installed
    Dir.mktmpdir do |dir|
      broken = responses.merge("https://m/lib.jar" => MinePractice::HttpError.new("offline"))
      assert_raises(MinePractice::DownloadError) { api(dir, FakeHttp.new(broken)).call("version.install", { "id" => "test-1" }) }

      refute File.exist?(MinePractice::Paths::Layout.new(root: dir).installed_marker("test-1"))
    end
  end

  def test_second_install_downloads_nothing_new
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses)
      api(dir, http).call("version.install", { "id" => "test-1" })
      before = http.requested.size
      api(dir, http).call("version.install", { "id" => "test-1" })
      again = http.requested.drop(before)

      # Only the version list and the Java runtime list are checked again.
      assert_equal [MinePractice::VersionManifest::URL, JAVA_ALL], again
    end
  end

  def test_installed_version_works_offline
    Dir.mktmpdir do |dir|
      api(dir, FakeHttp.new(responses)).call("version.install", { "id" => "test-1" })
      offline = FakeHttp.new({})

      result = api(dir, offline).call("version.install", { "id" => "test-1" })
      assert_equal "test-1", result[:id]
    end
  end

  def test_unknown_version
    Dir.mktmpdir do |dir|
      assert_raises(MinePractice::InvalidRequestError) do
        api(dir, FakeHttp.new(responses)).call("version.install", { "id" => "nope" })
      end
    end
  end

  def test_launch_reports_progress_start_log_and_exit
    Dir.mktmpdir do |dir|
      runner = FakeRunner.new
      recorder = Recorder.new
      a = api(dir, FakeHttp.new(responses), runner)
      a.call("instances.create", { "name" => "Test", "version" => "test-1" })
      result = a.call("game.launch", { "instance" => "test", "player_name" => "Steve" }, recorder)

      names = recorder.events.map(&:first)
      assert_includes names, "started"
      assert_operator names.index("progress"), :<, names.index("started")
      log = recorder.events.find { |n, _| n == "log" }[1]
      assert_equal "hello from the game", log[:message]
      assert_equal "1970-01-01T00:00:00.000Z", log[:time]

      assert_equal 0, result[:exit_code]
      assert_equal File.join(dir, "logs", "test.log"), result[:log_file]
      assert_equal File.join(dir, "game"), runner.cwd
      assert_equal "Steve", arg_after(runner.argv, "--username")
      assert_includes runner.argv, "-Xmx2048M"
      refute_nil a.call("instances.list")[:instances].first[:last_played_at]
    end
  end

  def test_launch_uses_the_settings
    Dir.mktmpdir do |dir|
      runner = FakeRunner.new
      a = api(dir, FakeHttp.new(responses), runner)
      a.call("settings.set", { "player_name" => "Alex", "memory_mb" => 4096, "jvm_args" => '-XX:+UseG1GC "-Dx=a b"' })
      a.call("instances.create", { "version" => "test-1" })
      a.call("game.launch", { "instance" => "test-1" })

      assert_equal "Alex", arg_after(runner.argv, "--username")
      memory = runner.argv.index("-Xmx4096M")
      assert_equal ["-XX:+UseG1GC", "-Dx=a b"], runner.argv[memory + 1, 2]
    end
  end

  def test_instance_with_its_own_folder
    Dir.mktmpdir do |dir|
      runner = FakeRunner.new
      a = api(dir, FakeHttp.new(responses), runner)
      a.call("instances.create", { "name" => "Mods", "version" => "test-1" })
      a.call("instances.update", { "id" => "mods", "folder" => "own" })
      a.call("game.launch", { "instance" => "Mods", "player_name" => "Steve" })

      own = File.join(dir, "instances", "mods", "game")
      assert_equal own, runner.cwd
      assert_equal own, arg_after(runner.argv, "--gameDir")
    end
  end

  def test_instance_with_its_own_java_downloads_no_java
    Dir.mktmpdir do |dir|
      java = File.join(dir, "my-java")
      File.write(java, "")
      http = FakeHttp.new(responses)
      runner = FakeRunner.new
      a = api(dir, http, runner)
      a.call("instances.create", { "version" => "test-1" })
      a.call("instances.update", { "id" => "test-1", "java_path" => java })
      a.call("game.launch", { "instance" => "test-1", "player_name" => "Steve" })

      assert_equal java, runner.argv.first
      refute_includes http.requested, JAVA_ALL
    end
  end

  def test_running_instance_cannot_be_deleted_or_started_twice
    Dir.mktmpdir do |dir|
      a = nil
      errors = []
      runner = FakeRunner.new(during: lambda {
        %w[instances.delete game.launch].each do |method|
          key = method == "game.launch" ? "instance" : "id"
          a.call(method, { key => "test-1", "player_name" => "Steve" })
        rescue MinePractice::InvalidRequestError => e
          errors << e.code
        end
      })
      a = api(dir, FakeHttp.new(responses), runner)
      a.call("instances.create", { "version" => "test-1" })
      a.call("game.launch", { "instance" => "test-1", "player_name" => "Steve" })

      assert_equal %w[instance_running instance_running], errors
      a.call("instances.delete", { "id" => "test-1" }) # fine once the game has exited
      assert_empty a.call("instances.list")[:instances]
    end
  end

  def test_bmclapi_downloads_from_the_mirror
    Dir.mktmpdir do |dir|
      mirrored = responses.to_h do |url, body|
        [MinePractice::DownloadSource::BMCLAPI.candidates(url).first, body]
      end
      http = FakeHttp.new(mirrored)
      a = api(dir, http)
      a.call("settings.set", { "download_source" => "bmclapi" })
      a.call("version.install", { "id" => "test-1" })

      mojang = http.requested.grep(/mojang\.com|minecraft\.net/)
      assert_empty mojang
      assert_includes http.requested, "https://bmclapi2.bangbang93.com/mc/game/version_manifest_v2.json"
    end
  end

  def test_bmclapi_falls_back_to_mojang
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses) # the mirror answers nothing
      a = api(dir, http)
      a.call("settings.set", { "download_source" => "bmclapi" })
      a.call("version.install", { "id" => "test-1" })

      assert File.file?(File.join(dir, "versions", "test-1", "installed.json"))
    end
  end

  def test_launch_validates_params
    Dir.mktmpdir do |dir|
      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "version" => "test-1" })
      assert_raises(MinePractice::InvalidRequestError) { a.call("game.launch", { "instance" => "test-1", "player_name" => "x" }) }
      assert_raises(MinePractice::InvalidRequestError) do
        a.call("game.launch", { "instance" => "test-1", "player_name" => "Steve", "memory_mb" => 10 })
      end
      assert_raises(MinePractice::InvalidRequestError) { a.call("game.launch", { "instance" => "nope" }) }
    end
  end

  def arg_after(argv, flag) = argv[argv.index(flag) + 1]

  def arg_before(argv, value) = argv[argv.index(value) - 1]
end

# A Fabric instance, installed and "launched" against faked servers: the
# vanilla version of InstallerTest with modern arguments, under the id
# 1.21.4, and a small Fabric profile.
class LoaderInstallTest < Minitest::Test
  FABRIC = "https://meta.fabricmc.net/v2"
  PROFILE_URL = "#{FABRIC}/versions/loader/1.21.4/0.20.1/profile/json"

  def sha1(body) = Digest::SHA1.hexdigest(body)

  def responses
    base = InstallerTest.new("x").responses
    version = JSON.parse(base.fetch("https://m/test-1.json"))
    version = version.except("minecraftArguments").merge(
      "id" => "1.21.4",
      "arguments" => { "game" => ["--username", "${auth_player_name}", "--version", "${version_name}",
                                  "--gameDir", "${game_directory}"],
                       "jvm" => ["-Djava.library.path=${natives_directory}", "-cp", "${classpath}"] }
    )
    asm = "asm jar"
    loader = "loader jar"
    profile = {
      "id" => "fabric-loader-0.20.1-1.21.4", "inheritsFrom" => "1.21.4", "type" => "release",
      "mainClass" => "net.fabricmc.loader.impl.launch.knot.KnotClient",
      "arguments" => { "game" => [], "jvm" => ["-DFabricMcEmu= net.minecraft.client.main.Main "] },
      "libraries" => [
        { "name" => "org.ow2.asm:asm:9.10.1", "url" => "https://maven.fabricmc.net/", "sha1" => sha1(asm), "size" => asm.bytesize },
        { "name" => "net.fabricmc:fabric-loader:0.20.1", "url" => "https://maven.fabricmc.net/" },
      ],
    }
    base.merge(
      MinePractice::VersionManifest::URL => {
        "latest" => { "release" => "1.21.4", "snapshot" => "1.21.4" },
        "versions" => [{ "id" => "1.21.4", "type" => "release", "url" => "https://m/1.21.4.json",
                         "sha1" => sha1(JSON.generate(version)), "releaseTime" => "2026-01-01T00:00:00+00:00" }],
      },
      "https://m/1.21.4.json" => JSON.generate(version),
      "#{FABRIC}/versions/loader" => [{ "version" => "0.20.1", "stable" => true }, { "version" => "0.20.0", "stable" => false }],
      "#{FABRIC}/versions/game" => [{ "version" => "1.21.4", "stable" => true }],
      "https://meta.quiltmc.org/v3/versions/loader" => [],
      "https://meta.quiltmc.org/v3/versions/game" => [],
      PROFILE_URL => profile,
      "https://maven.fabricmc.net/org/ow2/asm/asm/9.10.1/asm-9.10.1.jar" => asm,
      "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar" => loader,
      "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar.sha1" => sha1(loader),
    )
  end

  def api(dir, http, runner = InstallerTest::FakeRunner.new, **options)
    MinePractice::Api.new(http: http, env: { "MINEPRACTICE_HOME" => dir }, platform: LINUX,
                          downloader: make_downloader(http), game_runner: runner, **options)
  end

  def prepared(dir, http = FakeHttp.new(responses), runner = InstallerTest::FakeRunner.new)
    a = api(dir, http, runner)
    a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
    result = a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric" })
    [a, result]
  end

  def test_prepare_installs_the_loader_and_gives_the_instance_its_own_folder
    Dir.mktmpdir do |dir|
      events = InstallerTest::Recorder.new
      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      result = a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric" }, events)
      instance = result[:instance]

      assert_equal({ "type" => "fabric", "version" => "0.20.1", "name" => "Fabric 0.20.1" }, instance[:loader])
      assert_equal "own", instance[:folder]
      assert_equal File.join(dir, "instances", "my-mods", "game"), instance[:game_dir]
      assert instance[:installed]
      refute instance[:played_with_mods]
      assert_equal [], result[:backups]
      stages = events.events.map { |_, d| d[:stage] }
      assert_operator stages.index("version"), :<, stages.index("loader")

      saved = JSON.parse(File.read(File.join(dir, "versions", "1.21.4-fabric-0.20.1", "1.21.4-fabric-0.20.1.json")))
      assert_equal "1.21.4-fabric-0.20.1", saved["id"]
      assert_equal sha1("loader jar"), saved["libraries"].last["sha1"]
      assert File.file?(File.join(dir, "versions", "1.21.4", "installed.json"))
      assert File.file?(File.join(dir, "libraries/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar"))
    end
  end

  def test_a_prepared_instance_launches_the_loader
    Dir.mktmpdir do |dir|
      runner = InstallerTest::FakeRunner.new
      a, = prepared(dir, FakeHttp.new(responses), runner)
      a.call("game.launch", { "instance" => "my-mods", "player_name" => "Steve" })
      argv = runner.argv
      classpath = argv[argv.index("-cp") + 1].split(":")

      assert_includes argv, "net.fabricmc.loader.impl.launch.knot.KnotClient"
      refute_includes argv, "net.minecraft.client.main.Main"
      assert_equal "1.21.4-fabric-0.20.1", argv[argv.index("--version") + 1]
      assert_includes argv, "-DFabricMcEmu= net.minecraft.client.main.Main "
      assert_equal [File.join(dir, "libraries/org/ow2/asm/asm/9.10.1/asm-9.10.1.jar"),
                    File.join(dir, "libraries/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar")],
                   classpath.first(2)
      assert_equal [File.join(dir, "versions/1.21.4/1.21.4.jar")], classpath.grep(/1\.21\.4\.jar\z/)
      assert_equal File.join(dir, "versions/1.21.4-fabric-0.20.1/natives"),
                   argv.find { |x| x.start_with?("-Djava.library.path=") }.delete_prefix("-Djava.library.path=")
      assert_equal File.join(dir, "instances", "my-mods", "game"), runner.cwd
      assert a.call("instances.list")[:instances].first[:played_with_mods]
    end
  end

  def test_the_loader_launches_offline_from_the_saved_profile
    Dir.mktmpdir do |dir|
      prepared(dir)
      runner = InstallerTest::FakeRunner.new
      offline = FakeHttp.new({})
      api(dir, offline, runner).call("game.launch", { "instance" => "my-mods", "player_name" => "Steve" })

      assert_includes runner.argv, "net.fabricmc.loader.impl.launch.knot.KnotClient"
    end
  end

  def test_second_install_fetches_no_profile
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses)
      a, = prepared(dir, http)
      before = http.requested.size
      a.call("game.launch", { "instance" => "my-mods", "player_name" => "Steve" })

      refute_includes http.requested.drop(before), PROFILE_URL
    end
  end

  def test_an_explicit_loader_version
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses.merge("#{FABRIC}/versions/loader/1.21.4/0.20.0/profile/json" => FakeHttp::Reply.new(400)))
      a = api(dir, http)
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      error = assert_raises(MinePractice::InvalidRequestError) do
        a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric", "loader_version" => "0.20.0" })
      end

      assert_equal "no_loader_build", error.code
      instance = a.call("instances.list")[:instances].first
      assert_nil instance[:loader]
      assert_equal "shared", instance[:folder]
    end
  end

  def test_no_build_for_the_version_changes_nothing
    Dir.mktmpdir do |dir|
      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "name" => "Q", "version" => "1.21.4" })
      error = assert_raises(MinePractice::InvalidRequestError) do
        a.call("instances.prepare_mods", { "id" => "q", "loader" => "quilt" })
      end

      assert_equal "no_loader_build", error.code
      assert_nil a.call("instances.list")[:instances].first[:loader]
      assert_raises(MinePractice::InvalidRequestError) { a.call("instances.prepare_mods", { "id" => "q", "loader" => "liteloader" }) }
    end
  end

  def test_preparing_copies_the_shared_worlds
    Dir.mktmpdir do |dir|
      shared = File.join(dir, "game", "saves", "Survival")
      FileUtils.mkdir_p(shared)
      File.write(File.join(shared, "level.dat"), "level")
      File.write(File.join(dir, "game", "options.txt"), "fov:90")
      events = InstallerTest::Recorder.new
      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric" }, events)

      own = File.join(dir, "instances", "my-mods", "game")
      assert_equal "level", File.read(File.join(own, "saves", "Survival", "level.dat"))
      refute File.exist?(File.join(own, "options.txt"))
      assert File.file?(File.join(shared, "level.dat"))
      assert(events.events.any? { |_, d| d[:stage] == "copying" })
    end
  end

  def test_conflicts_must_be_answered_and_a_failed_copy_changes_nothing
    Dir.mktmpdir do |dir|
      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      FileUtils.mkdir_p([File.join(dir, "game", "saves", "W"), File.join(dir, "instances", "my-mods", "game", "saves", "W")])
      File.write(File.join(dir, "game", "saves", "W", "level.dat"), "shared")
      File.write(File.join(dir, "instances", "my-mods", "game", "saves", "W", "level.dat"), "own")

      plan = a.call("instances.folder_plan", { "id" => "my-mods", "folder" => "own" })
      assert_equal [{ name: "W", bytes: 6, files: 1, conflict: true, played_with_mods: false }], plan[:worlds]
      error = assert_raises(MinePractice::FolderConflictError) do
        a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric" })
      end
      assert_equal "folder_conflict", error.code
      assert_nil a.call("instances.list")[:instances].first[:loader]

      result = a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric", "resolutions" => { "W" => "replace" } })
      assert_equal "W", result[:backups].first[:world]
      assert_equal "own", File.read(File.join(result[:backups].first[:path], "level.dat"))
      assert_equal "shared", File.read(File.join(dir, "instances", "my-mods", "game", "saves", "W", "level.dat"))
    end
  end

  def test_loader_rules_after_preparing
    Dir.mktmpdir do |dir|
      a, = prepared(dir)
      [{ "folder" => "shared" }, { "version" => "1.21.1" }, { "loader" => { "type" => "quilt", "version" => "1" } }].each do |change|
        assert_raises(MinePractice::InvalidRequestError) { a.call("instances.update", change.merge("id" => "my-mods")) }
      end
      error = assert_raises(MinePractice::InvalidRequestError) do
        a.call("instances.change_folder", { "id" => "my-mods", "folder" => "shared" })
      end
      assert_match(/need a game folder of their own/, error.message)

      updated = a.call("instances.update", { "id" => "my-mods", "loader" => nil })
      assert_nil updated[:loader]
      assert_equal "own", updated[:folder]
    end
  end

  def test_changing_the_loader_version_copies_nothing
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses.merge("#{FABRIC}/versions/loader/1.21.4/0.20.0/profile/json" =>
                                            responses[PROFILE_URL].merge("id" => "fabric-loader-0.20.0-1.21.4")))
      a, = prepared(dir, http)
      FileUtils.mkdir_p(File.join(dir, "game", "saves", "New"))
      File.write(File.join(dir, "game", "saves", "New", "level.dat"), "x")
      result = a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric", "loader_version" => "0.20.0" })

      assert_equal "0.20.0", result[:instance][:loader]["version"]
      refute File.exist?(File.join(dir, "instances", "my-mods", "game", "saves", "New"))
    end
  end

  def test_change_folder_back_to_shared_after_removing_the_loader
    Dir.mktmpdir do |dir|
      a, = prepared(dir)
      a.call("game.launch", { "instance" => "my-mods", "player_name" => "Steve" })
      world = File.join(dir, "instances", "my-mods", "game", "saves", "Modded")
      FileUtils.mkdir_p(world)
      File.write(File.join(world, "level.dat"), "m")
      a.call("instances.update", { "id" => "my-mods", "loader" => nil })

      plan = a.call("instances.folder_plan", { "id" => "my-mods", "folder" => "shared" })
      assert plan[:worlds].first[:played_with_mods]
      result = a.call("instances.change_folder", { "id" => "my-mods", "folder" => "shared" })

      assert_equal "shared", result[:instance][:folder]
      assert_equal "m", File.read(File.join(dir, "game", "saves", "Modded", "level.dat"))
      assert File.file?(File.join(world, "level.dat"))
    end
  end

  def test_change_folder_to_and_from_custom_copies_worlds_and_keeps_source
    Dir.mktmpdir do |dir|
      shared_world = File.join(dir, "game", "saves", "Home")
      FileUtils.mkdir_p(shared_world)
      File.write(File.join(shared_world, "level.dat"), "home")
      custom_a = File.join(dir, "custom-a")
      custom_b = File.join(dir, "custom-b")

      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "name" => "My Custom", "version" => "1.21.4" })

      assert_raises(MinePractice::InvalidRequestError) do
        a.call("instances.change_folder", { "id" => "my-custom", "folder" => "custom" })
      end
      assert_raises(MinePractice::InvalidRequestError) do
        a.call("instances.change_folder", { "id" => "my-custom", "folder" => "custom", "custom_folder" => "relative/path" })
      end

      result = a.call("instances.change_folder", { "id" => "my-custom", "folder" => "custom", "custom_folder" => custom_a })
      assert_equal "custom", result[:instance][:folder]
      assert_equal custom_a, result[:instance][:custom_folder]
      assert_equal "home", File.read(File.join(custom_a, "saves", "Home", "level.dat"))
      assert File.file?(File.join(shared_world, "level.dat"))

      # Moving from one custom folder to another custom folder also copies worlds and keeps the first.
      result2 = a.call("instances.change_folder", { "id" => "my-custom", "folder" => "custom", "custom_folder" => custom_b })
      assert_equal custom_b, result2[:instance][:custom_folder]
      assert_equal "home", File.read(File.join(custom_b, "saves", "Home", "level.dat"))
      assert File.file?(File.join(custom_a, "saves", "Home", "level.dat"))

      # Moving from custom back to own copies worlds and keeps the custom folder untouched.
      result3 = a.call("instances.change_folder", { "id" => "my-custom", "folder" => "own" })
      assert_equal "own", result3[:instance][:folder]
      assert_equal "home", File.read(File.join(dir, "instances", "my-custom", "game", "saves", "Home", "level.dat"))
      assert File.file?(File.join(custom_b, "saves", "Home", "level.dat"))
    end
  end

  def test_cancel_stops_a_copy
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "game", "saves", "W"))
      File.write(File.join(dir, "game", "saves", "W", "level.dat"), "x")
      a = api(dir, FakeHttp.new(responses))
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      events = Object.new
      cancelled = []
      events.define_singleton_method(:event) { |*| nil }
      events.define_singleton_method(:progress) do |stage:, **|
        cancelled << a.call("operations.cancel", { "operation" => "op" }) if stage == "copying" && cancelled.empty?
      end
      error = assert_raises(MinePractice::CancelledError) do
        a.call("instances.change_folder", { "id" => "my-mods", "folder" => "own", "operation" => "op" }, events)
      end

      assert_equal "cancelled", error.code
      assert_equal [{ cancelled: true }], cancelled
      assert_equal "shared", a.call("instances.list")[:instances].first[:folder]
      refute File.exist?(File.join(dir, "instances", "my-mods", "game", "saves", "W"))
      assert_equal({ cancelled: false }, a.call("operations.cancel", { "operation" => "op" }))
    end
  end

  def test_a_busy_instance_cannot_be_started_deleted_or_changed
    Dir.mktmpdir do |dir|
      a = nil
      errors = []
      http = FakeHttp.new(responses)
      during = Object.new
      during.define_singleton_method(:event) { |*| nil }
      during.define_singleton_method(:progress) do |stage:, **|
        next unless stage == "loader" && errors.empty?

        [["game.launch", { "instance" => "my-mods", "player_name" => "Steve" }], ["instances.delete", { "id" => "my-mods" }],
         ["instances.update", { "id" => "my-mods", "name" => "X" }],
         ["instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric" }]].each do |method, params|
          a.call(method, params)
        rescue MinePractice::InvalidRequestError => e
          errors << [e.code, e.message]
        end
      end
      a = api(dir, http)
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      a.call("instances.prepare_mods", { "id" => "my-mods", "loader" => "fabric" }, during)

      assert_equal %w[instance_running] * 4, errors.map(&:first)
      assert_match(/My Mods is being prepared for mods/, errors.first.last)
      a.call("instances.update", { "id" => "my-mods", "name" => "X" }) # fine once it's done
    end
  end

  def test_no_copy_while_a_game_plays_in_the_folder
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "game", "saves", "W"))
      File.write(File.join(dir, "game", "saves", "W", "level.dat"), "x")
      a = nil
      errors = []
      try_copy = lambda do
        a.call("instances.change_folder", { "id" => "my-mods", "folder" => "own" })
      rescue MinePractice::InvalidRequestError => e
        errors << e
      end
      runner = InstallerTest::FakeRunner.new(during: try_copy)
      a = api(dir, FakeHttp.new(responses), runner)
      a.call("instances.create", { "name" => "Vanilla", "version" => "1.21.4" })
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      a.call("game.launch", { "instance" => "vanilla", "player_name" => "Steve" })

      assert_equal "instance_running", errors.first.code
      assert_match(/Vanilla is playing in/, errors.first.message)
    end
  end

  def test_open_folder
    Dir.mktmpdir do |dir|
      opened = []
      a = api(dir, FakeHttp.new(responses), folder_opener: ->(path) { opened << path })
      a.call("instances.create", { "name" => "My Mods", "version" => "1.21.4" })
      a.call("instances.update", { "id" => "my-mods", "folder" => "own" })
      game = File.join(dir, "instances", "my-mods", "game")

      assert_equal({ path: File.join(game, "mods") }, a.call("instances.open_folder", { "id" => "my-mods", "folder" => "mods" }))
      a.call("instances.open_folder", { "id" => "my-mods", "folder" => "backups" })
      a.call("instances.open_folder", { "id" => "my-mods", "folder" => "game" })
      assert_equal [File.join(game, "mods"), File.join(game, "minepractice-backups"), game], opened
      assert File.directory?(File.join(game, "mods"))
      assert_raises(MinePractice::InvalidRequestError) { a.call("instances.open_folder", { "id" => "my-mods", "folder" => "/etc" }) }
    end
  end

  def test_loaders_list
    Dir.mktmpdir do |dir|
      data = api(dir, FakeHttp.new(responses)).call("loaders.list", { "minecraft" => "1.21.4" })

      assert_equal "1.21.4", data[:minecraft]
      assert_equal [{ version: "0.20.1", stable: true }, { version: "0.20.0", stable: true }], data[:loaders].first[:versions]
      refute data[:loaders].last[:available]
      assert_equal 2, data[:all].size
      refute data[:cached]
    end
  end
end
