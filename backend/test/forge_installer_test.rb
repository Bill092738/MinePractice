# frozen_string_literal: true

require_relative "test_helper"

class ForgeInstallerTest < Minitest::Test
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

  def sha1(body) = Digest::SHA1.hexdigest(body)

  def test_neoforge_prefix_and_numeric_sort
    assert_equal "20.4.", MinePractice::Loaders.neoforge_prefix("1.20.4")
    assert_equal "21.0.", MinePractice::Loaders.neoforge_prefix("1.21")
    assert_equal "21.4.", MinePractice::Loaders.neoforge_prefix("1.21.4")
    assert_equal "26.4.0.", MinePractice::Loaders.neoforge_prefix("26.4")
    assert_equal "26.4.1.", MinePractice::Loaders.neoforge_prefix("26.4.1")
    assert_nil MinePractice::Loaders.neoforge_prefix("1.21-rc1")

    xml = <<~XML
      <metadata><versioning><versions>
        <version>21.4.9</version>
        <version>21.4.12-beta</version>
        <version>21.4.10</version>
        <version>26.4.1.7-beta</version>
        <version>21.1.269</version>
      </versions></versioning></metadata>
    XML
    http = FakeHttp.new(MinePractice::Loaders::NEOFORGE_METADATA_URL => xml)
    entry = MinePractice::Loaders.new(http: http).list("1.21.4")[:loaders].find { |l| l[:type] == "neoforge" }

    assert_equal "21.4.10", entry[:latest]
    assert_equal %w[21.4.12-beta 21.4.10 21.4.9], entry[:versions].map(&:version)
    assert_equal [false, true, true], entry[:versions].map(&:stable)
  end

  def test_modern_install_profile_runs_client_processors_and_caches_outputs
    Dir.mktmpdir do |dir|
      layout = MinePractice::Paths::Layout.new(root: dir)
      tool_jar = build_zip("META-INF/MANIFEST.MF" => "Manifest-Version: 1.0\r\nMain-Class: com.example.\r\n ToolMain\r\n")
      out_body = "patched-output"
      out_coord = "net.neoforged:out:1.0"
      out_path = File.join(layout.libraries, MinePractice::Maven.path(out_coord))

      install_profile = {
        "spec" => 1,
        "minecraft" => "1.21.4",
        "json" => "/version.json",
        "data" => {
          "BINPATCH" => { "client" => "/data/client.lzma" },
          "OUT" => { "client" => "[#{out_coord}]" },
          "TAG" => { "client" => "'ok'" },
        },
        "libraries" => [],
        "processors" => [
          { "sides" => ["server"], "jar" => "com.example:server-only:1.0", "classpath" => [], "args" => [] },
          {
            "sides" => ["client"],
            "jar" => "com.example:tool:1.0",
            "classpath" => [],
            "args" => ["--in", "{MINECRAFT_JAR}", "--patch", "{BINPATCH}", "--out", "{OUT}", "--tag", "{TAG}", "--side", "{SIDE}"],
            "outputs" => { "{OUT}" => "'#{sha1(out_body)}'" },
          },
        ],
      }
      version_json = {
        "id" => "neoforge-21.4.121",
        "inheritsFrom" => "1.21.4",
        "mainClass" => "cpw.mods.bootstraplauncher.BootstrapLauncher",
        "libraries" => [{ "name" => "net.neoforged:neoforge:21.4.121:universal",
                          "downloads" => { "artifact" => { "path" => "net/neoforged/neoforge/21.4.121/neoforge-21.4.121-universal.jar", "url" => "" } } }],
        "arguments" => { "game" => [], "jvm" => [] },
      }
      installer_jar = File.join(dir, "installer.jar")
      File.binwrite(installer_jar, build_zip(
        "install_profile.json" => JSON.generate(install_profile),
        "version.json" => JSON.generate(version_json),
        "data/client.lzma" => "lzma-data",
        "maven/com/example/tool/1.0/tool-1.0.jar" => tool_jar
      ))
      vanilla_jar = File.join(dir, "vanilla.jar")
      File.binwrite(vanilla_jar, "vanilla")

      calls = []
      runner = lambda do |_java, cp, main_class, args|
        calls << { cp: cp, main: main_class, args: args }
        assert File.file?(args[args.index("--patch") + 1])
        FileUtils.mkdir_p(File.dirname(out_path))
        File.binwrite(out_path, out_body)
      end
      downloader = MinePractice::Downloader.new(http_factory: -> { FakeHttp.new }, threads: 1, retries: 1)
      installer = MinePractice::ForgeInstaller.new(downloader: downloader, platform: LINUX, processor_runner: runner)

      profile = installer.install(installer_jar: installer_jar, vanilla_jar: vanilla_jar, java_path: "java",
                                  id: "1.21.4-neoforge-21.4.121", layout: layout)

      assert_equal 1, calls.size
      assert_equal "com.example.ToolMain", calls.first[:main]
      assert_equal "ok", calls.first[:args][calls.first[:args].index("--tag") + 1]
      assert_equal "client", calls.first[:args][calls.first[:args].index("--side") + 1]
      assert_equal "1.21.4-neoforge-21.4.121", profile["id"]
      assert File.file?(out_path)
      assert File.file?(layout.version_json("1.21.4-neoforge-21.4.121"))

      # Empty URL library resolves to local-only FileRef (skipped by downloader).
      details = MinePractice::VersionDetails.new(profile)
      assert_nil details.libraries(LINUX).first.artifact.url
    end
  end

  def test_legacy_install_profile_extracts_universal_jar
    Dir.mktmpdir do |dir|
      layout = MinePractice::Paths::Layout.new(root: dir)
      install_profile = {
        "install" => { "path" => "net.minecraftforge:forge:1.12.2-14.23.5.2847", "filePath" => "forge-universal.jar" },
        "versionInfo" => {
          "id" => "1.12.2-forge1.12.2-14.23.5.2847",
          "inheritsFrom" => "1.12.2",
          "mainClass" => "net.minecraft.launchwrapper.Launch",
          "minecraftArguments" => "--tweakClass net.minecraftforge.fml.common.launcher.FMLTweaker",
          "libraries" => [],
        },
      }
      installer_jar = File.join(dir, "forge-legacy.jar")
      File.binwrite(installer_jar, build_zip(
        "install_profile.json" => JSON.generate(install_profile),
        "forge-universal.jar" => "universal-bytes"
      ))
      downloader = MinePractice::Downloader.new(http_factory: -> { FakeHttp.new }, threads: 1, retries: 1)
      profile = MinePractice::ForgeInstaller.new(downloader: downloader, platform: LINUX)
                                           .install(installer_jar: installer_jar, vanilla_jar: installer_jar,
                                                    java_path: "java", id: "1.12.2-forge-14.23.5.2847", layout: layout)

      dest = File.join(layout.libraries, "net/minecraftforge/forge/1.12.2-14.23.5.2847/forge-1.12.2-14.23.5.2847.jar")
      assert_equal "universal-bytes", File.binread(dest)
      assert_equal "1.12.2-forge-14.23.5.2847", profile["id"]
    end
  end

  def test_shaders_list_for_neoforge_disables_optifine
    query = URI.encode_www_form(game_versions: JSON.generate(["1.21.4"]), loaders: JSON.generate(["neoforge"]))
    http = FakeHttp.new("#{MinePractice::Shaders::MODRINTH_API}/project/iris/version?#{query}" => [])
    data = MinePractice::Shaders.new(http: http).list("1.21.4", loader: "neoforge")
    optifine = data[:shaders].find { |s| s[:type] == "optifine" }

    refute optifine[:available]
    assert_equal "incompatible_loader", optifine[:reason_code]
    assert_match(/NeoForge/, optifine[:reason])
  end

  def test_forge_legacy_url_and_recommended_promotion
    xml = <<~XML
      <metadata><versioning><versions>
        <version>1.8.9-11.15.1.2318-1.8.9</version>
        <version>1.12.2-14.23.5.2859</version>
        <version>1.12.2-14.23.5.2864</version>
      </versions></versioning></metadata>
    XML
    promos = { "promos" => { "1.12.2-recommended" => "14.23.5.2859" } }
    http = FakeHttp.new(
      MinePractice::Loaders::FORGE_METADATA_URL => xml,
      MinePractice::Loaders::FORGE_PROMOTIONS_URL => promos
    )
    loaders = MinePractice::Loaders.new(http: http)
    entry_112 = loaders.list("1.12.2")[:loaders].find { |l| l[:type] == "forge" }
    entry_189 = loaders.list("1.8.9")[:loaders].find { |l| l[:type] == "forge" }

    assert_equal "14.23.5.2859", entry_112[:latest]
    assert_equal %w[14.23.5.2864 14.23.5.2859], entry_112[:versions].map(&:version)
    assert_equal "11.15.1.2318-1.8.9", entry_189[:latest]
    assert_equal "https://maven.minecraftforge.net/net/minecraftforge/forge/1.8.9-11.15.1.2318-1.8.9/forge-1.8.9-11.15.1.2318-1.8.9-installer.jar",
                 loaders.installer_url("forge", "1.8.9", "11.15.1.2318-1.8.9")
    assert_equal "https://maven.minecraftforge.net/net/minecraftforge/forge/1.12.2-14.23.5.2859/forge-1.12.2-14.23.5.2859-installer.jar",
                 loaders.installer_url("forge", "1.12.2", "14.23.5.2859")
  end
end
