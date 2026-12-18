# frozen_string_literal: true

require_relative "test_helper"
require_relative "installer_test"

class SettingsTest < Minitest::Test
  def test_defaults_without_a_file
    Dir.mktmpdir do |dir|
      settings = MinePractice::Settings.load(File.join(dir, "settings.json"))

      assert_equal({ player_name: "Player", memory_mb: 2048, jvm_args: "", download_source: "mojang", language: "en" },
                   settings.to_h)
    end
  end

  def test_update_and_save
    Dir.mktmpdir do |dir|
      path = File.join(dir, "settings.json")
      MinePractice::Settings.load(path).update("player_name" => "Steve", "download_source" => "bmclapi",
                                               "language" => "zh-CN").save(path)
      settings = MinePractice::Settings.load(path)
      assert_equal "zh-CN", settings.to_h[:language]

      assert_equal "Steve", settings.player_name
      assert_same MinePractice::DownloadSource::BMCLAPI, settings.download_source
    end
  end

  def test_rejects_bad_values_and_unknown_keys
    settings = MinePractice::Settings.new({})
    [{ "memory_mb" => 100 }, { "memory_mb" => "2048" }, { "player_name" => "a b" }, { "jvm_args" => '"open' },
     { "download_source" => "ftp" }, { "language" => "fr" }, { "colour" => "red" }].each do |change|
      assert_raises(MinePractice::InvalidRequestError, change.inspect) { settings.update(change) }
    end
  end

  def test_damaged_file_falls_back_to_defaults_and_keeps_unknown_keys
    Dir.mktmpdir do |dir|
      path = File.join(dir, "settings.json")
      File.write(path, JSON.generate("memory_mb" => -1, "player_name" => "Steve", "from_the_future" => 1))
      settings = MinePractice::Settings.load(path)
      assert_equal 2048, settings.memory_mb
      assert_equal "Steve", settings.player_name

      settings.update("memory_mb" => 3000).save(path)
      assert_equal 1, JSON.parse(File.read(path))["from_the_future"]

      File.write(path, "{not json")
      assert_equal "Player", MinePractice::Settings.load(path).player_name
    end
  end

  def test_splits_jvm_arguments_and_keeps_backslashes
    split = MinePractice::Settings.method(:split_arguments)

    assert_equal ["-Xss1M", '-Dp=C:\Program Files\x', "-Da=b c", ""], split.call(%q(-Xss1M  "-Dp=C:\Program Files\x" -Da='b c' ""))
    assert_empty split.call("   ")
  end
end

class InstancesTest < Minitest::Test
  def with_instances
    Dir.mktmpdir do |dir|
      layout = MinePractice::Paths::Layout.new(root: dir)
      yield MinePractice::Instances.new(layout), layout
    end
  end

  def test_create_list_and_find
    with_instances do |instances|
      a = instances.create(name: "My World", version: "1.21.4")
      b = instances.create(name: "My world", version: "1.8.9")

      assert_equal %w[my-world my-world-2], [a.id, b.id]
      assert_equal "shared", a.folder
      assert_equal [b.id, a.id].sort, instances.all.map(&:id).sort
      assert_equal a, instances.find("my-world")
      assert_equal a, instances.find("My World")
      assert_equal b, instances.find("My world")
      assert_raises(MinePractice::InvalidRequestError) { instances.find("nope") }
    end
  end

  def test_names_are_unique
    with_instances do |instances|
      instances.create(name: "Survival", version: "1.21.4")
      instances.create(name: "Creative", version: "1.21.4")

      error = assert_raises(MinePractice::InvalidRequestError) { instances.create(name: " Survival ", version: "1.8.9") }
      assert_match(/already have an instance called Survival/, error.message)
      assert_raises(MinePractice::InvalidRequestError) { instances.update("creative", { "name" => "Survival" }) }
      assert_equal "Survival", instances.update("survival", { "name" => "Survival" }).name # keeping its own name is fine
    end
  end

  def test_order_is_stable_within_the_same_second
    with_instances do |instances, layout|
      %w[b a c].each do |id|
        FileUtils.mkdir_p(layout.instance_dir(id))
        File.write(layout.instance_file(id), JSON.generate("name" => id, "version" => "1", "created_at" => "2026-01-01T00:00:00Z"))
      end

      assert_equal %w[a b c], instances.all.map(&:id)
    end
  end

  def test_ids_are_safe_folder_names
    with_instances do |instances|
      assert_equal "con-instance", instances.create(name: "CON", version: "1").id
      assert_equal "instance", instances.create(name: "../..", version: "1").id
      assert_equal "a-b-1.8", instances.create(name: "A / b 1.8", version: "1").id
      assert_equal "我的世界", instances.create(name: "我的世界", version: "1").name
      assert_raises(MinePractice::InvalidRequestError) { instances.create(name: "  ", version: "1") }
      assert_raises(MinePractice::InvalidRequestError) { instances.create(name: "x" * 41, version: "1") }
    end
  end

  def test_most_recently_played_first
    with_instances do |instances|
      old = instances.create(name: "Old", version: "1")
      instances.create(name: "New", version: "1")
      instances.played(old)

      assert_equal %w[old new], instances.all.map(&:id)
    end
  end

  def test_game_folders
    with_instances do |instances, layout|
      i = instances.create(name: "A", version: "1")
      assert_equal layout.game_dir, i.game_dir(layout)

      assert_equal layout.instance_game_dir("a"), instances.update("a", { "folder" => "own" }).game_dir(layout)
      custom = instances.update("a", { "folder" => "custom", "custom_folder" => "/srv/mc" })
      assert_equal "/srv/mc", custom.game_dir(layout)

      assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "custom_folder" => "relative/path" }) }
      assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "folder" => "elsewhere" }) }
      assert_raises(MinePractice::InvalidRequestError) do
        instances.update("a", { "folder" => "custom", "custom_folder" => nil })
      end
    end
  end

  def test_java_path_must_exist
    with_instances do |instances, layout|
      instances.create(name: "A", version: "1")
      java = File.join(layout.root, "java")
      File.write(java, "")

      assert_equal java, instances.update("a", { "java_path" => java }).java_path
      assert_nil instances.update("a", { "java_path" => "" }).java_path
      assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "java_path" => "/no/java" }) }
      assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "id" => "b" }) }
    end
  end

  def test_delete_keeps_the_shared_folder
    with_instances do |instances, layout|
      instances.create(name: "A", version: "1")
      instances.update("a", { "folder" => "own" })
      FileUtils.mkdir_p(File.join(layout.instance_game_dir("a"), "saves"))
      FileUtils.mkdir_p(File.join(layout.game_dir, "saves", "World"))

      instances.delete("a")
      refute File.exist?(layout.instance_dir("a"))
      assert File.directory?(File.join(layout.game_dir, "saves", "World"))
      assert_empty instances.all
    end
  end

  def test_old_instance_files_load_without_a_loader
    with_instances do |instances, layout|
      FileUtils.mkdir_p(layout.instance_dir("old"))
      File.write(layout.instance_file("old"), JSON.generate("name" => "Old", "version" => "1.21.4", "folder" => "own"))
      old = instances.find("old")

      assert_nil old.loader
      refute old.played_with_mods
      assert_equal "1.21.4", old.launch_version_id(layout)
    end
  end

  def test_a_saved_loader_that_cant_be_read_is_ignored
    with_instances do |instances, layout|
      FileUtils.mkdir_p(layout.instance_dir("a"))
      File.write(layout.instance_file("a"), JSON.generate("name" => "A", "version" => "1", "loader" => { "type" => "forge" }))

      assert_nil instances.find("a").loader
    end
  end

  def test_loader_rules
    with_instances do |instances, layout|
      instances.create(name: "A", version: "1.21.4")
      assert_raises(MinePractice::InvalidRequestError) { instances.set_loader("a", { "type" => "fabric", "version" => "1" }, folder: "shared") }
      modded = instances.set_loader("a", { "type" => "fabric", "version" => "0.20.1" }, folder: "own")

      assert_equal({ "type" => "fabric", "version" => "0.20.1" }, modded.loader)
      assert_equal "1.21.4-fabric-0.20.1", modded.launch_version_id(layout)
      assert_equal({ "type" => "fabric", "version" => "0.20.1" }, JSON.parse(File.read(layout.instance_file("a")))["loader"])
      error = assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "folder" => "shared" }) }
      assert_match(/need a game folder of their own/, error.message)
      assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "version" => "1.21.1" }) }
      assert_raises(MinePractice::InvalidRequestError) { instances.update("a", { "loader" => { "type" => "quilt" } }) }
      assert_equal "1.21.4", instances.update("a", { "version" => "1.21.4", "name" => "B" }).version
      assert_equal "/srv/mc", instances.update("a", { "folder" => "custom", "custom_folder" => "/srv/mc" }).custom_folder

      # Removing the loader and going back to the shared folder at once is fine.
      plain = instances.update("a", { "loader" => nil, "folder" => "shared", "version" => "1.21.1" })
      assert_nil plain.loader
      assert_equal %w[shared 1.21.1], [plain.folder, plain.version]
    end
  end

  def test_playing_with_a_loader_is_remembered
    with_instances do |instances|
      instances.create(name: "A", version: "1.21.4")
      refute instances.played(instances.find("a")).played_with_mods
      modded = instances.set_loader("a", { "type" => "quilt", "version" => "0.30.2" }, folder: "own")
      assert instances.played(modded).played_with_mods
      assert instances.update("a", { "loader" => nil }).played_with_mods
    end
  end

  def test_skips_broken_instance_files
    with_instances do |instances, layout|
      FileUtils.mkdir_p(layout.instance_dir("broken"))
      File.write(layout.instance_file("broken"), "{}")
      FileUtils.mkdir_p(layout.instance_dir("empty"))

      assert_empty instances.all
    end
  end
end

class DownloadSourceTest < Minitest::Test
  BMCLAPI = MinePractice::DownloadSource::BMCLAPI

  def test_mojang_uses_urls_as_they_are
    url = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
    assert_equal [url], MinePractice::DownloadSource::MOJANG.candidates(url)
  end

  def test_bmclapi_rewrites_mojang_urls_with_mojang_as_fallback
    {
      "https://piston-meta.mojang.com/v1/packages/abc/26.4.json" => "https://bmclapi2.bangbang93.com/v1/packages/abc/26.4.json",
      "https://piston-data.mojang.com/v1/objects/abc/client.jar" => "https://bmclapi2.bangbang93.com/v1/objects/abc/client.jar",
      "https://libraries.minecraft.net/org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3.jar" =>
        "https://bmclapi2.bangbang93.com/maven/org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3.jar",
      "https://resources.download.minecraft.net/ab/abcd" => "https://bmclapi2.bangbang93.com/assets/ab/abcd",
      "https://meta.fabricmc.net/v2/versions/loader" => "https://bmclapi2.bangbang93.com/fabric-meta/v2/versions/loader",
      "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar" =>
        "https://bmclapi2.bangbang93.com/maven/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar",
    }.each do |url, mirror|
      assert_equal [mirror, url], BMCLAPI.candidates(url)
    end
  end

  def test_bmclapi_leaves_other_urls_alone
    assert_equal ["https://example.com/x"], BMCLAPI.candidates("https://example.com/x")
    quilt = "https://maven.quiltmc.org/repository/release/org/quiltmc/quilt-loader/0.30.2/quilt-loader-0.30.2.jar"
    assert_equal [quilt], BMCLAPI.candidates(quilt)
    assert_equal ["https://libraries.minecraft.net.evil.com/x"], BMCLAPI.candidates("https://libraries.minecraft.net.evil.com/x")
  end

  def test_sourced_http_falls_back
    url = "https://piston-meta.mojang.com/x.json"
    http = FakeHttp.new(url => { "ok" => true })
    assert_equal({ "ok" => true }, MinePractice::SourcedHttp.new(http, BMCLAPI).get_json(url))
    assert_equal ["https://bmclapi2.bangbang93.com/x.json", url], http.requested

    assert_raises(MinePractice::HttpError) { MinePractice::SourcedHttp.new(FakeHttp.new, BMCLAPI).get_json(url) }
  end

  # BMCLAPI's maven has no .sha1 files: its 404 must not be the answer.
  def test_sourced_fetch_tries_the_original_after_a_mirror_error_status
    url = "https://maven.fabricmc.net/x.jar.sha1"
    mirror = "https://bmclapi2.bangbang93.com/maven/x.jar.sha1"
    http = FakeHttp.new(mirror => FakeHttp::Reply.new(404, "Not Found"), url => "abc")
    response = MinePractice::SourcedHttp.new(http, BMCLAPI).fetch(url)

    assert_equal [200, "abc"], [response.status, response.body]
    assert_equal 404, MinePractice::SourcedHttp.new(FakeHttp.new(url => FakeHttp::Reply.new(404)), BMCLAPI).fetch(url).status
    assert_raises(MinePractice::HttpError) { MinePractice::SourcedHttp.new(FakeHttp.new, BMCLAPI).fetch(url) }
  end

  def test_unknown_source
    assert_raises(MinePractice::InvalidRequestError) { MinePractice::DownloadSource.named("ftp") }
  end
end

class ManifestCacheTest < Minitest::Test
  URL = MinePractice::VersionManifest::URL

  def test_offline_uses_the_saved_list
    Dir.mktmpdir do |dir|
      online = fake_api(dir: dir)
      refute online.call("versions.list")[:cached]

      offline = fake_api({ URL => MinePractice::HttpError.new("offline") }, dir: dir)
      data = offline.call("versions.list")
      assert data[:cached]
      assert_equal 4, data[:versions].size
    end
  end

  def test_offline_without_a_saved_list_fails
    assert_raises(MinePractice::HttpError) { fake_api({ URL => MinePractice::HttpError.new("offline") }).call("versions.list") }
  end
end

class InstanceApiTest < Minitest::Test
  def test_create_checks_the_version
    api = fake_api
    created = api.call("instances.create", { "name" => "Old times", "version" => "1.8.9" })

    assert_equal({ id: "old-times", version: "1.8.9", installed: false, running: false, has_own_folder: false },
                 created.slice(:id, :version, :installed, :running, :has_own_folder))
    assert_raises(MinePractice::InvalidRequestError) { api.call("instances.create", { "version" => "0.0.0" }) }
  end

  def test_settings_roundtrip
    api = fake_api
    api.call("settings.set", { "player_name" => "Steve" })

    assert_equal "Steve", api.call("settings.get")[:player_name]
  end
end

class InstanceCLITest < Minitest::Test
  def run_cli(api, *argv)
    out = StringIO.new
    err = StringIO.new
    status = MinePractice::CLI.new(api: api, out: out, err: err, input: StringIO.new, env: {}).run(argv)
    [status, out.string, err.string]
  end

  def test_create_list_delete
    api = fake_api
    assert_match(/No instances yet/, run_cli(api, "instances")[1])

    status, out, = run_cli(api, "instances", "create", "1.21.4", "--name", "Survival")
    assert_equal 0, status
    assert_match(/Created Survival \(id survival, Minecraft 1\.21\.4\)/, out)
    assert_match(/^survival\s+Survival\s+1\.21\.4/, run_cli(api, "instances")[1])

    status, _, err = run_cli(api, "instances", "delete", "survival")
    assert_equal 2, status
    assert_match(/This deletes Survival\. Its worlds stay in .*game, where your other instances can still play them/, err)
    assert_match(/add --yes to delete without asking/, err)
    assert_equal 1, api.call("instances.list")[:instances].size

    status, out, = run_cli(api, "instances", "delete", "survival", "--yes")
    assert_equal [0, "Deleted Survival\n"], [status, out]
    assert_empty api.call("instances.list")[:instances]
  end

  def loader_api
    http = FakeHttp.new(LoaderInstallTest.new("x").responses)
    MinePractice::Api.new(http: http, platform: LINUX, env: { "MINEPRACTICE_HOME" => temp_data_dir },
                          downloader: make_downloader(http))
  end

  def test_loaders
    status, out, = run_cli(loader_api, "loaders", "1.21.4")

    assert_equal 0, status
    assert_match(/^Fabric: latest 0\.20\.1; 2 versions, newest 0\.20\.1, 0\.20\.0$/, out)
    assert_match(/^Quilt: Quilt has no build for 1\.21\.4 yet\.$/, out)
    assert_equal "1.21.4", JSON.parse(run_cli(loader_api, "loaders", "1.21.4", "--json")[1])["minecraft"]
    assert_equal 2, run_cli(loader_api, "loaders").first
  end

  def test_prepare_mods_and_remove_the_loader
    api = loader_api
    run_cli(api, "instances", "create", "1.21.4", "--name", "My Mods")
    status, out, = run_cli(api, "instances", "prepare-mods", "My Mods")

    assert_equal 0, status
    assert_match(/My Mods has Fabric 0\.20\.1 and plays in .*my-mods.game\./, out)
    assert_match(/^my-mods\s+My Mods\s+1\.21\.4 \(Fabric 0\.20\.1\)/, run_cli(api, "instances")[1])

    status, out, = run_cli(api, "instances", "remove-loader", "my-mods")
    assert_equal 0, status
    assert_match(/Removed the mod loader from My Mods; it still plays in .*my-mods.game/, out)
  end

  def test_prepare_mods_stops_at_conflicts_without_an_answer
    api = loader_api
    run_cli(api, "instances", "create", "1.21.4", "--name", "My Mods")
    dirs = api.call("paths")
    own = File.join(dirs[:data_dir], "instances", "my-mods", "game", "saves", "W")
    [File.join(dirs[:game_dir], "saves", "W"), own].each do |world|
      FileUtils.mkdir_p(world)
      File.write(File.join(world, "level.dat"), world)
    end
    status, _, err = run_cli(api, "instances", "prepare-mods", "my-mods")

    assert_equal 1, status
    assert_match(/already has worlds called W/, err)
    assert_nil api.call("instances.list")[:instances].first[:loader]

    status, _, err = run_cli(api, "instances", "prepare-mods", "my-mods", "--on-conflict", "keep-both")
    assert_equal 0, status
    assert_match(/Copied W as W \(2\)/, err)
  end

  def test_settings
    api = fake_api
    assert_equal 0, run_cli(api, "settings", "set", "memory_mb", "3072").first
    assert_match(/^memory_mb: 3072$/, run_cli(api, "settings")[1])

    status, _, err = run_cli(api, "settings", "set", "memory_mb", "lots")
    assert_equal 1, status
    assert_match(/memory_mb/, err)
  end
end
