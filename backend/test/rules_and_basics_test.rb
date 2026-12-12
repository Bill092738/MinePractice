# frozen_string_literal: true

require_relative "test_helper"

class RulesTest < Minitest::Test
  def allows?(rules, platform = LINUX, features = {})
    MinePractice::Rules.allows?(rules, platform: platform, features: features)
  end

  def test_no_rules_allows
    assert allows?(nil)
    assert allows?([])
  end

  def test_starts_disallowed
    refute allows?([{ "action" => "allow", "os" => { "name" => "osx" } }])
  end

  def test_last_matching_rule_wins
    rules = [{ "action" => "allow" }, { "action" => "disallow", "os" => { "name" => "osx" } }]

    assert allows?(rules, LINUX)
    refute allows?(rules, MACOS_ARM)
  end

  def test_arch_and_version
    assert allows?([{ "action" => "allow", "os" => { "arch" => "arm64" } }], MACOS_ARM)
    refute allows?([{ "action" => "allow", "os" => { "arch" => "x86" } }], LINUX)
    assert allows?([{ "action" => "allow", "os" => { "name" => "windows", "version" => "^10\\." } }], WINDOWS)
  end

  def test_features
    rules = [{ "action" => "allow", "features" => { "has_custom_resolution" => true } }]

    refute allows?(rules)
    assert allows?(rules, LINUX, { has_custom_resolution: true })
  end
end

class PlatformTest < Minitest::Test
  def test_detection
    assert_equal "windows", MinePractice::Platform.detect_os("mingw32")
    assert_equal "osx", MinePractice::Platform.detect_os("darwin23")
    assert_equal "linux", MinePractice::Platform.detect_os("linux-gnu")
    assert_equal "x86_64", MinePractice::Platform.detect_arch("amd64")
    assert_equal "arm64", MinePractice::Platform.detect_arch("aarch64")
  end

  def test_java_runtime_keys
    assert_equal "linux", LINUX.java_runtime_key
    assert_equal "windows-x64", WINDOWS.java_runtime_key
    assert_equal "mac-os-arm64", MACOS_ARM.java_runtime_key
  end

  def test_classpath_separator
    assert_equal ":", LINUX.classpath_separator
    assert_equal ";", WINDOWS.classpath_separator
  end
end

class MavenTest < Minitest::Test
  def test_paths
    assert_equal "com/mojang/brigadier/1.0.18/brigadier-1.0.18.jar", MinePractice::Maven.path("com.mojang:brigadier:1.0.18")
    assert_equal "org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3-natives-linux.jar",
                 MinePractice::Maven.path("org.lwjgl:lwjgl:3.3.3:natives-linux")
    assert_equal "a/b/c/1/c-1.zip", MinePractice::Maven.path("a.b:c:1@zip")
  end

  def test_rejects_incomplete_names
    assert_raises(ArgumentError) { MinePractice::Maven.path("only:two") }
  end
end

class OfflineAccountTest < Minitest::Test
  # Expected values from Java: UUID.nameUUIDFromBytes(("OfflinePlayer:" + name).getBytes(UTF_8))
  def test_uuid_matches_java
    assert_equal "b50ad385829d3141a2167e7d7539ba7f", MinePractice::OfflineAccount.new("Notch").uuid
    assert_equal "5627dd98e6be3c21b8a8e92344183641", MinePractice::OfflineAccount.new("Steve").uuid
  end

  def test_name_rules
    %w[ab way_too_long_for_minecraft has-dash 中文名字].each do |name|
      assert_raises(MinePractice::InvalidRequestError, name) { MinePractice::OfflineAccount.new(name) }
    end
    assert_equal "Player_01", MinePractice::OfflineAccount.new("Player_01").name
  end
end

class ZipReaderTest < Minitest::Test
  def zip(name) = File.join(FIXTURES, "zips", name)

  def test_extracts_stored_and_deflated_files_and_skips_excluded
    Dir.mktmpdir do |dir|
      MinePractice::ZipReader.new(zip("natives.zip")).extract(dir, exclude: ["META-INF/"])

      assert_equal "stored native library\n" * 3, File.read(File.join(dir, "liblwjgl.so"))
      assert_equal "deflated native library " * 50, File.read(File.join(dir, "sub", "libopenal.so"))
      refute File.exist?(File.join(dir, "META-INF"))
    end
  end

  def test_refuses_entries_outside_the_target
    Dir.mktmpdir do |dir|
      target = File.join(dir, "out")
      assert_raises(MinePractice::ZipError) { MinePractice::ZipReader.new(zip("evil.zip")).extract(target) }
      refute File.exist?(File.join(dir, "escaped.txt"))
    end
  end

  def test_rejects_non_zip_files
    assert_raises(MinePractice::ZipError) { MinePractice::ZipReader.new(File.join(FIXTURES, "version_manifest_v2.json")).entries }
  end
end
