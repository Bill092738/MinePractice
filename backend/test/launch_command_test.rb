# frozen_string_literal: true

require_relative "test_helper"

class LaunchCommandTest < Minitest::Test
  LAYOUT = MinePractice::Paths::Layout.new(root: "/data")

  def command(id, platform: LINUX, name: "Steve")
    details = fixture_version(id)
    installed = MinePractice::Installer::Installed.new(
      details: details, libraries: details.libraries(platform),
      asset_index: MinePractice::AssetIndex.new(details.asset_index_id, { "objects" => {} }),
      java_path: "/data/runtimes/x/bin/java", layout: LAYOUT
    )
    MinePractice::LaunchCommand.new(installed: installed, account: MinePractice::OfflineAccount.new(name),
                                    game_dir: "/data/game", memory_mb: 3072, platform: platform)
  end

  def value_after(argv, flag) = argv[argv.index(flag) + 1]

  def test_modern_command_shape
    argv = command("26.4").argv

    assert_equal "/data/runtimes/x/bin/java", argv[0]
    assert_equal "-Xmx3072M", argv[1]
    assert_includes argv, "net.minecraft.client.main.Main"
    assert_operator argv.index("-cp"), :<, argv.index("net.minecraft.client.main.Main")
    assert_includes argv, "-Dlog4j.configurationFile=/data/assets/log_configs/client-1.21.2.xml"
  end

  def test_modern_placeholders_are_filled
    argv = command("26.4").argv

    assert_equal "Steve", value_after(argv, "--username")
    assert_equal "5627dd98e6be3c21b8a8e92344183641", value_after(argv, "--uuid")
    assert_equal "/data/game", value_after(argv, "--gameDir")
    assert_equal "36", value_after(argv, "--assetIndex")
    assert_includes argv, "-Djava.library.path=/data/versions/26.4/natives/java"
    assert(argv.none? { |a| a.include?("${") }, "unfilled placeholder in #{argv.grep(/\$\{/)}")
  end

  def test_modern_rules_apply
    linux = command("26.4").argv
    mac = command("26.4", platform: MACOS_ARM).argv

    refute_includes linux, "-XstartOnFirstThread"
    assert_includes mac, "-XstartOnFirstThread"
    refute_includes linux, "--demo"
    refute_includes linux, "--quickPlayPath"
  end

  def test_classpath_has_libraries_then_client_jar
    cp = command("26.4").classpath.split(":")

    assert_equal "/data/versions/26.4/26.4.jar", cp.last
    assert(cp[0...-1].all? { |p| p.start_with?("/data/libraries/") })
    assert_equal ";", command("26.4", platform: WINDOWS).classpath[/[;:](?=\/data\/versions)/]
  end

  # Forge and NeoForge keep the client jar off the module path by its name,
  # which is the vanilla jar's, not the loader version's.
  def test_client_jar_name_in_jvm_arguments_is_the_vanilla_jar
    vanilla = fixture_version("26.4")
    loader = MinePractice::VersionDetails.new(
      "id" => "26.4-neoforge-1", "inheritsFrom" => "26.4", "mainClass" => "Main", "libraries" => [],
      "arguments" => { "jvm" => ["-DignoreList=client-extra,${version_name}.jar"], "game" => [] }
    )
    details = MinePractice::VersionDetails.merge(vanilla, loader)
    installed = command("26.4").instance_variable_get(:@installed).with(details: details)
    argv = MinePractice::LaunchCommand.new(installed: installed, account: MinePractice::OfflineAccount.new("Steve"),
                                           game_dir: "/game", platform: LINUX).argv

    assert_includes argv, "-DignoreList=client-extra,26.4.jar"
    assert_equal "26.4-neoforge-1", value_after(argv, "--version")
  end

  def test_legacy_command
    argv = command("1.8.9").argv

    assert_includes argv, "-Djava.library.path=/data/versions/1.8.9/natives"
    assert_equal "Steve", value_after(argv, "--username")
    assert_equal "{}", value_after(argv, "--userProperties")
    assert_equal "legacy", value_after(argv, "--userType")
    assert_equal "1.8", value_after(argv, "--assetIndex")
    assert_includes argv, "net.minecraft.client.main.Main"
    assert(argv.none? { |a| a.include?("${") })
  end

  def test_legacy_natives_jars_stay_off_the_classpath
    refute_match(/natives-linux/, command("1.8.9").classpath)
  end
end
