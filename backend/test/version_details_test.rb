# frozen_string_literal: true

require_relative "test_helper"

class VersionDetailsTest < Minitest::Test
  def test_modern_version
    v = fixture_version("26.4")

    assert v.modern_arguments?
    assert_equal({ component: "java-runtime-epsilon", major: 25 }, v.java)
    assert_equal "net.minecraft.client.main.Main", v.main_class
    assert_equal "36", v.asset_index_id
    assert_equal "client-1.21.2.xml", v.logging[1].path
  end

  def test_modern_libraries_follow_platform_rules
    linux = fixture_version("26.4").libraries(LINUX).map(&:name)
    windows = fixture_version("26.4").libraries(WINDOWS).map(&:name)

    assert(linux.any? { |n| n.end_with?(":natives-linux") })
    refute(linux.any? { |n| n.include?("natives-windows") || n.include?("natives-macos") })
    assert(windows.any? { |n| n.include?("natives-windows") })
    refute_includes linux, "ca.weblite:java-objc-bridge:1.1"
  end

  def test_modern_natives_are_plain_classpath_libraries
    assert(fixture_version("26.4").libraries(LINUX).none?(&:natives))
  end

  def test_legacy_version
    v = fixture_version("1.8.9")

    refute v.modern_arguments?
    assert_match(/\$\{auth_player_name\}/, v.legacy_arguments)
    assert_equal({ component: "jre-legacy", major: 8 }, v.java)
  end

  def test_legacy_natives_pick_the_platform_classifier
    libs = fixture_version("1.8.9").libraries(LINUX)
    natives = libs.select(&:natives)

    refute_empty natives
    assert(natives.all? { |l| l.natives.path.include?("natives-linux") })
    assert(natives.all? { |l| l.exclude == ["META-INF/"] })
    # lwjgl 2.9.2 is the macOS-only build; Linux gets 2.9.4.
    refute(libs.any? { |l| l.name.include?("2.9.2-nightly") })
  end

  def test_libraries_are_unique_by_path
    paths = fixture_version("26.4").libraries(LINUX).map { |l| l.artifact.path }

    assert_equal paths.uniq, paths
  end

  # As in 1.13 to 1.18: the same jar twice, the second time with natives.
  def test_a_duplicate_library_keeps_its_natives
    artifact = { "path" => "org/lwjgl/lwjgl/3.2.2/lwjgl-3.2.2.jar", "url" => "https://l/lwjgl.jar", "sha1" => "a", "size" => 1 }
    natives = { "path" => "org/lwjgl/lwjgl/3.2.2/lwjgl-3.2.2-natives-linux.jar", "url" => "https://l/n.jar", "sha1" => "n", "size" => 2 }
    v = MinePractice::VersionDetails.new(
      "id" => "1.16.5", "mainClass" => "M",
      "libraries" => [
        { "name" => "org.lwjgl:lwjgl:3.2.2", "downloads" => { "artifact" => artifact } },
        { "name" => "org.lwjgl:lwjgl:3.2.2", "natives" => { "linux" => "natives-linux" }, "extract" => { "exclude" => ["META-INF/"] },
          "downloads" => { "artifact" => artifact, "classifiers" => { "natives-linux" => natives } } },
      ]
    )
    libs = v.libraries(LINUX)

    assert_equal 1, libs.size
    assert_equal "org/lwjgl/lwjgl/3.2.2/lwjgl-3.2.2.jar", libs.first.artifact.path
    assert_equal "org/lwjgl/lwjgl/3.2.2/lwjgl-3.2.2-natives-linux.jar", libs.first.natives.path
    assert_equal ["META-INF/"], libs.first.exclude
  end

  def test_old_style_library_without_downloads
    v = MinePractice::VersionDetails.new(
      "id" => "x", "mainClass" => "M",
      "libraries" => [{ "name" => "net.example:thing:1.0", "url" => "https://maven.example.com/" }]
    )
    artifact = v.libraries(LINUX).first.artifact

    assert_equal "net/example/thing/1.0/thing-1.0.jar", artifact.path
    assert_equal "https://maven.example.com/net/example/thing/1.0/thing-1.0.jar", artifact.url
  end

  def test_requires_id_and_main_class
    assert_raises(MinePractice::BadResponseError) { MinePractice::VersionDetails.new({ "id" => "x" }) }
  end
end

class AssetIndexTest < Minitest::Test
  def layout(dir) = MinePractice::Paths::Layout.new(root: dir)

  def test_downloads_point_at_objects_by_hash
    index = MinePractice::AssetIndex.new("x", { "objects" => { "a.ogg" => { "hash" => "ab12", "size" => 3 } } })
    download = index.downloads(layout("/d")).first

    assert_equal "https://resources.download.minecraft.net/ab/ab12", download.url
    assert_equal "/d/assets/objects/ab/ab12", download.path
    assert_equal "ab12", download.sha1
  end

  def test_virtual_index_copies_files_to_their_names
    Dir.mktmpdir do |dir|
      l = layout(dir)
      FileUtils.mkdir_p(File.dirname(l.asset_object("ab12")))
      File.write(l.asset_object("ab12"), "abc")
      index = MinePractice::AssetIndex.new("legacy", { "virtual" => true,
                                                         "objects" => { "sound/a.ogg" => { "hash" => "ab12", "size" => 3 } } })
      index.place_legacy_files(l, File.join(dir, "game"))

      assert_equal "abc", File.read(File.join(dir, "assets/virtual/legacy/sound/a.ogg"))
      assert_equal l.virtual_assets("legacy"), index.game_assets_dir(l)
    end
  end

  def fabric(name = "fabric-profile-1.21.4")
    MinePractice::VersionDetails.new(fixture_json("loaders/#{name}.json"))
  end

  def test_merge_puts_the_loader_on_top
    vanilla = fixture_version("26.4")
    merged = MinePractice::VersionDetails.merge(vanilla, fabric)

    assert_equal "fabric-loader-0.20.1-1.21.4", merged.id
    assert_equal "26.4", merged.jar_id
    assert_equal "net.fabricmc.loader.impl.launch.knot.KnotClient", merged.main_class
    assert_equal vanilla.java, merged.java
    assert_equal vanilla.asset_index_id, merged.asset_index_id
    assert_equal "26.4/26.4.jar", merged.client_jar.path
    assert_equal vanilla.data.dig("downloads", "client", "url"), merged.client_jar.url
  end

  def test_merge_appends_arguments
    vanilla = fixture_version("26.4")
    merged = MinePractice::VersionDetails.merge(vanilla, fabric)

    assert_equal vanilla.jvm_arguments + fabric.jvm_arguments, merged.jvm_arguments
    assert_equal vanilla.game_arguments, merged.game_arguments
    assert_equal "-DFabricMcEmu= net.minecraft.client.main.Main ", merged.jvm_arguments.last
  end

  def test_merge_puts_loader_libraries_first_and_lets_them_win
    vanilla = fixture_version("26.4")
    old_asm = { "name" => "org.ow2.asm:asm:9.3", "downloads" => { "artifact" => {
      "path" => "org/ow2/asm/asm/9.3/asm-9.3.jar", "url" => "https://libraries.minecraft.net/org/ow2/asm/asm/9.3/asm-9.3.jar",
      "sha1" => "x", "size" => 1,
    } } }
    vanilla = MinePractice::VersionDetails.new(vanilla.data.merge("libraries" => vanilla.data["libraries"] + [old_asm]))
    names = MinePractice::VersionDetails.merge(vanilla, fabric).libraries(LINUX).map(&:name)

    assert_equal fabric.data["libraries"].map { |l| l["name"] }, names.first(fabric.data["libraries"].size)
    assert_includes names, "org.ow2.asm:asm:9.10.1"
    refute_includes names, "org.ow2.asm:asm:9.3"
    assert_equal vanilla.libraries(LINUX).size - 1 + fabric.data["libraries"].size, names.size
  end

  def test_merge_keeps_natives_of_another_classifier
    lwjgl = { "name" => "org.lwjgl:lwjgl:3.3.3" }
    natives = { "name" => "org.lwjgl:lwjgl:3.3.3:natives-linux" }
    child = MinePractice::VersionDetails.new("id" => "c", "mainClass" => "M", "libraries" => [lwjgl])
    parent = MinePractice::VersionDetails.new("id" => "p", "mainClass" => "N", "arguments" => {},
                                              "libraries" => [natives, { "name" => "org.lwjgl:lwjgl:3.3.1" }])

    assert_equal [lwjgl, natives], MinePractice::VersionDetails.merge(parent, child).data["libraries"]
  end

  def test_loader_without_intermediary
    merged = MinePractice::VersionDetails.merge(fixture_version("26.4"), fabric("fabric-profile-26.4.1"))
    names = merged.libraries(LINUX).map(&:name)

    assert_includes names, "net.fabricmc:fabric-loader:0.20.1"
    refute(names.any? { |n| n.start_with?("net.fabricmc:intermediary") })
  end

  def test_merge_refuses_a_legacy_parent
    error = assert_raises(MinePractice::BadResponseError) do
      MinePractice::VersionDetails.merge(fixture_version("1.8.9"), fabric)
    end
    assert_match(/too old/, error.message)
  end

  def test_jar_id_is_the_id_without_a_parent
    assert_equal "26.4", fixture_version("26.4").jar_id
  end

  def test_checksum_and_size_from_the_library_entry
    libs = fabric.libraries(LINUX)
    asm = libs.find { |l| l.name == "org.ow2.asm:asm:9.10.1" }.artifact
    loader = libs.find { |l| l.name == "net.fabricmc:fabric-loader:0.20.1" }.artifact

    assert_equal "ada2141c0cc52ee8f5c48cd5fa4ce0e794f22236", asm.sha1
    assert_equal 126_151, asm.size
    assert_equal "https://maven.fabricmc.net/org/ow2/asm/asm/9.10.1/asm-9.10.1.jar", asm.url
    assert_nil loader.sha1
    assert_nil loader.size
  end
end
