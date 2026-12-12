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
end
