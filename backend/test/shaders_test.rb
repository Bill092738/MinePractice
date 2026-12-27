# frozen_string_literal: true

require_relative "test_helper"

class ShadersTest < Minitest::Test
  MODRINTH = MinePractice::Shaders::MODRINTH_API
  OPTIFINE = MinePractice::Shaders::OPTIFINE_API
  SODIUM_ID = MinePractice::Shaders::MODRINTH_SODIUM_ID
  FABRIC = "https://meta.fabricmc.net/v2"
  JAVA_ALL = MinePractice::JavaRuntime::ALL_URL

  def sha1(body) = Digest::SHA1.hexdigest(body)

  def iris_url(mc, loader)
    query = URI.encode_www_form(game_versions: JSON.generate([mc]), loaders: JSON.generate([loader]))
    "#{MODRINTH}/project/iris/version?#{query}"
  end

  def sodium_url(mc, loader)
    query = URI.encode_www_form(game_versions: JSON.generate([mc]), loaders: JSON.generate([loader]))
    "#{MODRINTH}/project/sodium/version?#{query}"
  end

  # Minimal valid uncompressed ZIP archive builder for OptiFine installer tests.
  def build_zip(files)
    out = +"".b
    central = +"".b
    files.each do |name, data|
      name_b = name.b
      data_b = data.b
      crc = Zlib.crc32(data_b)
      offset = out.bytesize
      out << [0x04034b50, 20, 0, 0, 0, 0, crc, data_b.bytesize, data_b.bytesize, name_b.bytesize, 0].pack("VvvvvvVVVvv")
      out << name_b << data_b
      central << [0x02014b50, 20, 20, 0, 0, 0, 0, crc, data_b.bytesize, data_b.bytesize,
                  name_b.bytesize, 0, 0, 0, 0, 0, offset].pack("VvvvvvvVVVvvvvvVV")
      central << name_b
    end
    dir_offset = out.bytesize
    out << central
    out << [0x06054b50, 0, 0, files.size, files.size, central.bytesize, dir_offset, 0].pack("VvvvvVVv")
    out
  end

  def base_responses(mc: "1.21.4", iris_jar: "iris-jar", sodium_jar: "sodium-jar", optifine_zip: nil)
    client = "client jar"
    lib = "library jar"
    asset = "a sound"
    java_bin = "#!/bin/sh\necho java\n"
    index = { "objects" => { "minecraft/sounds/a.ogg" => { "hash" => sha1(asset), "size" => asset.bytesize } } }
    runtime_manifest = { "files" => {
      "bin" => { "type" => "directory" },
      "bin/java" => { "type" => "file", "executable" => true,
                      "downloads" => { "raw" => { "url" => "https://j/java", "sha1" => sha1(java_bin),
                                                  "size" => java_bin.bytesize } } },
    } }
    version = {
      "id" => mc, "type" => "release", "mainClass" => "net.minecraft.client.main.Main",
      "javaVersion" => { "component" => "java-runtime-delta", "majorVersion" => 21 },
      "downloads" => { "client" => { "url" => "https://m/client.jar", "sha1" => sha1(client), "size" => client.bytesize } },
      "assetIndex" => { "id" => "t", "url" => "https://m/index.json", "sha1" => sha1(JSON.generate(index)),
                        "size" => JSON.generate(index).bytesize },
      "libraries" => [
        { "name" => "com.example:lib:1.0",
          "downloads" => { "artifact" => { "path" => "com/example/lib/1.0/lib-1.0.jar", "url" => "https://m/lib.jar",
                                           "sha1" => sha1(lib), "size" => lib.bytesize } } },
      ],
      "arguments" => { "game" => ["--username", "${auth_player_name}"], "jvm" => ["-cp", "${classpath}"] },
    }
    fabric_profile = {
      "id" => "fabric-loader-0.20.1-#{mc}", "inheritsFrom" => mc,
      "mainClass" => "net.fabricmc.loader.impl.launch.knot.KnotClient",
      "libraries" => [
        { "name" => "net.fabricmc:fabric-loader:0.20.1", "url" => "https://maven.fabricmc.net/",
          "sha1" => sha1(lib), "size" => lib.bytesize },
      ],
      "arguments" => { "game" => [], "jvm" => [] },
    }
    iris_entries = [
      {
        "version_number" => "1.9.0-beta.1+1.21.4-fabric",
        "version_type" => "beta",
        "files" => [{ "url" => "https://cdn/iris-beta.jar", "filename" => "iris-fabric-1.9.0-beta.1.jar",
                      "primary" => true, "size" => iris_jar.bytesize, "hashes" => { "sha1" => sha1(iris_jar) } }],
        "dependencies" => [{ "project_id" => SODIUM_ID, "dependency_type" => "required" }],
      },
      {
        "version_number" => "1.8.8+1.21.4-fabric",
        "version_type" => "release",
        "files" => [{ "url" => "https://cdn/iris.jar", "filename" => "iris-fabric-1.8.8+mc1.21.4.jar",
                      "primary" => true, "size" => iris_jar.bytesize, "hashes" => { "sha1" => sha1(iris_jar) } }],
        "dependencies" => [{ "project_id" => SODIUM_ID, "version_id" => "sod123", "dependency_type" => "required" }],
      },
    ]
    sodium_pinned = {
      "version_number" => "mc1.21.4-0.6.13-fabric",
      "version_type" => "release",
      "files" => [{ "url" => "https://cdn/sodium-pinned.jar", "filename" => "sodium-fabric-0.6.13+mc1.21.4.jar",
                    "primary" => true, "size" => sodium_jar.bytesize, "hashes" => { "sha1" => sha1(sodium_jar) } }],
    }
    sodium_entries = [sodium_pinned]
    optifine_list = [
      { "mcversion" => mc, "type" => "HD_U", "patch" => "J1" },
      { "mcversion" => mc, "type" => "HD_U", "patch" => "J2" },
      { "mcversion" => mc, "type" => "HD_U", "patch" => "J3_pre1" },
    ]
    of_jar = optifine_zip || build_zip(
      "launchwrapper-of.txt" => "2.3\n",
      "launchwrapper-of-2.3.jar" => "lw-jar-bytes",
      "optifine/Patcher.class" => "class-bytes"
    )
    {
      MinePractice::VersionManifest::URL => {
        "latest" => { "release" => mc, "snapshot" => mc },
        "versions" => [{ "id" => mc, "type" => "release", "url" => "https://m/v.json",
                         "sha1" => sha1(JSON.generate(version)), "releaseTime" => "2026-01-01T00:00:00+00:00" }],
      },
      "https://m/v.json" => JSON.generate(version),
      "https://m/client.jar" => client, "https://m/lib.jar" => lib,
      "https://m/index.json" => JSON.generate(index),
      "https://resources.download.minecraft.net/#{sha1(asset)[0, 2]}/#{sha1(asset)}" => asset,
      JAVA_ALL => { "linux" => { "java-runtime-delta" => [{ "manifest" => { "url" => "https://j/manifest.json",
                                                                             "sha1" => "m1" } }] } },
      "https://j/manifest.json" => runtime_manifest,
      "https://j/java" => java_bin,
      "#{FABRIC}/versions/loader" => [{ "version" => "0.20.1", "stable" => true }],
      "#{FABRIC}/versions/game" => [{ "version" => mc }],
      "#{FABRIC}/versions/loader/#{mc}/0.20.1/profile/json" => fabric_profile,
      "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar" => lib,
      iris_url(mc, "fabric") => iris_entries,
      sodium_url(mc, "fabric") => sodium_entries,
      "#{MODRINTH}/version/sod123" => sodium_pinned,
      "https://cdn/iris.jar" => iris_jar,
      "https://cdn/iris-beta.jar" => iris_jar,
      "https://cdn/sodium-pinned.jar" => sodium_jar,
      "#{OPTIFINE}/#{mc}" => optifine_list,
      "#{OPTIFINE}/#{mc}/HD_U/J2" => of_jar,
      "#{OPTIFINE}/#{mc}/HD_U/J3_pre1" => of_jar,
    }
  end

  def make_api(dir, responses, patcher: nil)
    http = FakeHttp.new(responses)
    downloader = MinePractice::Downloader.new(http_factory: -> { http }, threads: 1, retries: 1)
    opened = []
    default_patcher = patcher || ->(_java, _inst, _vanilla, out) { File.binwrite(out, "patched-optifine") }
    api = MinePractice::Api.new(
      http: http, env: { "MINEPRACTICE_HOME" => dir }, platform: LINUX, downloader: downloader,
      bundled_java: nil, folder_opener: ->(p) { opened << p }, shader_patcher: default_patcher
    )
    [api, http, opened]
  end

  def test_lists_iris_and_optifine_for_vanilla
    with_temp_dir do |dir|
      api, = make_api(dir, base_responses)
      data = api.call("shaders.list", { "minecraft" => "1.21.4" })
      iris, optifine = data[:shaders]

      assert_equal %w[iris optifine], data[:shaders].map { |s| s[:type] }
      assert iris[:available]
      assert_equal "1.8.8+1.21.4-fabric", iris[:latest]
      assert_equal [false, true], iris[:versions].map { |v| v[:stable] }
      assert optifine[:available]
      assert_equal "HD_U_J2", optifine[:latest]
      assert_equal %w[HD_U_J3_pre1 HD_U_J2 HD_U_J1], optifine[:versions].map { |v| v[:version] }
      assert_equal [false, true, true], optifine[:versions].map { |v| v[:stable] }
      refute data[:cached]
      assert_equal %w[Iris OptiFine Iris OptiFine OptiFine], data[:all].map { |b| b[:name] }
    end
  end

  def test_lists_optifine_incompatible_with_fabric
    with_temp_dir do |dir|
      responses = base_responses.merge(
        iris_url("1.21.4", "quilt") => [],
        sodium_url("1.21.4", "quilt") => []
      )
      api, = make_api(dir, responses)
      data = api.call("shaders.list", { "minecraft" => "1.21.4", "loader" => "quilt" })
      iris, optifine = data[:shaders]

      refute iris[:available]
      assert_equal "no_build", iris[:reason_code]
      refute optifine[:available]
      assert_equal "incompatible_loader", optifine[:reason_code]
      assert_match(/Quilt/, optifine[:reason])
    end
  end

  def test_shader_list_uses_cache_when_offline
    with_temp_dir do |dir|
      api, = make_api(dir, base_responses)
      api.call("shaders.list", { "minecraft" => "1.21.4" })

      offline_responses = {
        iris_url("1.21.4", "fabric") => MinePractice::HttpError.new("down"),
        "#{OPTIFINE}/1.21.4" => MinePractice::HttpError.new("down"),
      }
      offline_api, = make_api(dir, offline_responses)
      cached = offline_api.call("shaders.list", { "minecraft" => "1.21.4" })

      assert cached[:cached]
      assert_equal "1.8.8+1.21.4-fabric", cached[:shaders].first[:latest]
      assert_equal "HD_U_J2", cached[:shaders].last[:latest]
    end
  end

  def test_prepare_iris_on_vanilla_installs_fabric_sodium_and_copies_worlds
    with_temp_dir do |dir|
      api, = make_api(dir, base_responses)
      world = File.join(dir, "game", "saves", "MyWorld")
      FileUtils.mkdir_p(world)
      File.write(File.join(world, "level.dat"), "data")

      inst = api.call("instances.create", { "version" => "1.21.4", "name" => "Play" })
      result = api.call("instances.prepare_shaders", { "id" => inst[:id], "shader" => "iris" })
      updated = result[:instance]

      assert_equal "own", updated[:folder]
      assert_equal "fabric", updated[:loader]["type"]
      assert_equal "0.20.1", updated[:loader]["version"]
      assert_equal "iris", updated[:shader]["type"]
      assert_equal "1.8.8+1.21.4-fabric", updated[:shader]["version"]
      assert_equal ["iris-fabric-1.8.8+mc1.21.4.jar", "sodium-fabric-0.6.13+mc1.21.4.jar"], updated[:shader]["files"]
      assert File.file?(File.join(updated[:game_dir], "mods", "iris-fabric-1.8.8+mc1.21.4.jar"))
      assert File.file?(File.join(updated[:game_dir], "mods", "sodium-fabric-0.6.13+mc1.21.4.jar"))
      assert File.directory?(File.join(updated[:game_dir], "shaderpacks"))
      assert File.file?(File.join(updated[:game_dir], "saves", "MyWorld", "level.dat"))
    end
  end

  def test_removing_iris_deletes_only_managed_jars
    with_temp_dir do |dir|
      api, = make_api(dir, base_responses)
      inst = api.call("instances.create", { "version" => "1.21.4" })
      updated = api.call("instances.prepare_shaders", { "id" => inst[:id], "shader" => "iris" })[:instance]
      user_mod = File.join(updated[:game_dir], "mods", "my-custom-mod.jar")
      File.write(user_mod, "keep me")

      after = api.call("instances.update", { "id" => inst[:id], "shader" => nil })

      assert_nil after[:shader]
      assert_equal "fabric", after[:loader]["type"]
      refute File.exist?(File.join(updated[:game_dir], "mods", "iris-fabric-1.8.8+mc1.21.4.jar"))
      refute File.exist?(File.join(updated[:game_dir], "mods", "sodium-fabric-0.6.13+mc1.21.4.jar"))
      assert File.file?(user_mod)
    end
  end

  def test_removing_loader_clears_iris_and_deletes_jars
    with_temp_dir do |dir|
      api, = make_api(dir, base_responses)
      inst = api.call("instances.create", { "version" => "1.21.4" })
      updated = api.call("instances.prepare_shaders", { "id" => inst[:id], "shader" => "iris" })[:instance]

      after = api.call("instances.update", { "id" => inst[:id], "loader" => nil })

      assert_nil after[:loader]
      assert_nil after[:shader]
      refute File.exist?(File.join(updated[:game_dir], "mods", "iris-fabric-1.8.8+mc1.21.4.jar"))
    end
  end

  def test_prepare_optifine_builds_profile_and_rejects_fabric
    with_temp_dir do |dir|
      patched = false
      api, = make_api(dir, base_responses, patcher: lambda { |_java, _inst, _vanilla, out|
        patched = true
        File.binwrite(out, "patched")
      })
      inst = api.call("instances.create", { "version" => "1.21.4" })
      updated = api.call("instances.prepare_shaders", { "id" => inst[:id], "shader" => "optifine" })[:instance]

      assert patched
      assert_equal "own", updated[:folder]
      assert_nil updated[:loader]
      assert_equal "optifine", updated[:shader]["type"]
      assert_equal "HD_U_J2", updated[:shader]["version"]
      assert updated[:installed]
      assert File.directory?(File.join(updated[:game_dir], "shaderpacks"))
      assert File.file?(File.join(dir, "libraries", "optifine", "launchwrapper-of", "2.3", "launchwrapper-of-2.3.jar"))
      assert File.file?(File.join(dir, "libraries", "optifine", "OptiFine", "1.21.4_HD_U_J2", "OptiFine-1.21.4_HD_U_J2.jar"))

      # Incompatible with mod loader
      modded = api.call("instances.create", { "version" => "1.21.4", "name" => "Modded" })
      api.call("instances.prepare_mods", { "id" => modded[:id], "loader" => "fabric" })
      error = assert_raises(MinePractice::InvalidRequestError) do
        api.call("instances.prepare_shaders", { "id" => modded[:id], "shader" => "optifine" })
      end
      assert_equal "incompatible_loader", error.code
    end
  end

  def test_open_shaderpacks_folder
    with_temp_dir do |dir|
      api, _, opened = make_api(dir, base_responses)
      inst = api.call("instances.create", { "version" => "1.21.4" })
      result = api.call("instances.open_folder", { "id" => inst[:id], "folder" => "shaderpacks" })

      assert File.directory?(result[:path])
      assert_equal [result[:path]], opened
      assert result[:path].end_with?("/shaderpacks")
    end
  end

  def test_rejects_unsafe_modrinth_filename
    with_temp_dir do |dir|
      bad = base_responses
      bad[iris_url("1.21.4", "fabric")] = [{
        "version_number" => "1.8.8", "version_type" => "release",
        "files" => [{ "url" => "https://cdn/evil.jar", "filename" => "../evil.jar", "primary" => true, "size" => 4 }],
      }]
      api, = make_api(dir, bad)
      inst = api.call("instances.create", { "version" => "1.21.4" })
      assert_raises(MinePractice::BadResponseError) do
        api.call("instances.prepare_shaders", { "id" => inst[:id], "shader" => "iris" })
      end
    end
  end

  def test_optifine_url_splits_type_and_patch
    shaders = MinePractice::Shaders.new(http: FakeHttp.new)
    assert_equal "#{OPTIFINE}/1.21.4/HD_U/J2", shaders.optifine_download_url("1.21.4", "HD_U_J2")
    assert_equal "#{OPTIFINE}/1.21.4/HD_U/pre5", shaders.optifine_download_url("1.21.4", "HD_U_pre5")
    assert_equal "#{OPTIFINE}/1.21.4/HD_U/J3_pre1", shaders.optifine_download_url("1.21.4", "HD_U_J3_pre1")
  end

  def test_legacy_optifine_profile_uses_launchwrapper_1_12
    with_temp_dir do |dir|
      zip = build_zip("optifine/Dummy.class" => "bytes")
      installer = File.join(dir, "of.jar")
      File.binwrite(installer, zip)
      layout = MinePractice::Paths::Layout.new(root: dir)
      shaders = MinePractice::Shaders.new(http: FakeHttp.new)
      profile = shaders.build_optifine_profile(
        installer_jar: installer, vanilla_jar: installer, java_path: "java",
        minecraft: "1.8.9", version: "HD_U_M5", id: "1.8.9-optifine-HD_U_M5", layout: layout
      )

      assert_equal "net.minecraft:launchwrapper:1.12", profile["libraries"].first["name"]
      merged = MinePractice::VersionDetails.merge(fixture_version("1.8.9"), MinePractice::VersionDetails.new(profile),
                                                  allow_legacy: true)
      assert_includes merged.legacy_arguments, "--tweakClass optifine.OptiFineTweaker"
    end
  end

  def with_temp_dir(&block)
    Dir.mktmpdir("minepractice-shaders-test", &block)
  end
end
