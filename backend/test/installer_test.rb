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
end
