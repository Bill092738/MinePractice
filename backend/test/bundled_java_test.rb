# frozen_string_literal: true

require_relative "test_helper"
require_relative "installer_test"

# A Java home like Temurin's: a release file and bin/java, plus a symlink
# like the ones in Temurin's legal/ folder.
module FakeJavaHome
  module_function

  def make(dir, version: "25.0.5.1", semantic: "25.0.5.1+2")
    FileUtils.mkdir_p(File.join(dir, "bin"))
    FileUtils.mkdir_p(File.join(dir, "legal", "java.base"))
    File.write(File.join(dir, "release"), <<~RELEASE)
      IMPLEMENTOR="Eclipse Adoptium"
      IMPLEMENTOR_VERSION="Temurin-#{semantic}"
      JAVA_VERSION="#{version}"
      SEMANTIC_VERSION="#{semantic}"
      IMAGE_TYPE="JRE"
    RELEASE
    File.write(File.join(dir, "bin", "java"), "#!/bin/sh\necho java\n")
    File.chmod(0o755, File.join(dir, "bin", "java"))
    File.write(File.join(dir, "legal", "java.base", "LICENSE"), "GPLv2 with the Classpath Exception")
    FileUtils.mkdir_p(File.join(dir, "legal", "java.xml"))
    File.symlink("../java.base/LICENSE", File.join(dir, "legal", "java.xml", "LICENSE"))
    dir
  end
end

class BundledJavaTest < Minitest::Test
  def test_reads_the_release_file
    Dir.mktmpdir do |dir|
      java = MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => FakeJavaHome.make(dir) })

      assert_equal 25, java.major
      assert_equal "25.0.5.1+2", java.version
      assert_equal "Temurin-25.0.5.1+2", java.description
    end
  end

  def test_java_8_style_versions
    Dir.mktmpdir do |dir|
      FakeJavaHome.make(dir, version: "1.8.0_202", semantic: "8.0.202+8")

      assert_equal 8, MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => dir }).major
    end
  end

  def test_none_in_the_source_tree
    assert_nil MinePractice::BundledJava.locate({})
    Dir.mktmpdir do |dir|
      assert_nil MinePractice::BundledJava.locate({}, backend: dir)
      assert_nil MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => File.join(dir, "nope") })

      FakeJavaHome.make(File.join(dir, "java"))
      assert_equal 25, MinePractice::BundledJava.locate({}, backend: dir).major
    end
  end

  def test_install_copies_once_keeping_modes_and_links
    Dir.mktmpdir do |dir|
      java = MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => FakeJavaHome.make(File.join(dir, "pkg")) })
      layout = MinePractice::Paths::Layout.new(root: File.join(dir, "data"))

      path = java.install(layout, LINUX)
      assert_equal File.join(layout.runtimes, "bundled-25.0.5.1+2", "bin", "java"), path
      assert File.executable?(path)
      copy = File.dirname(path, 2)
      assert File.symlink?(File.join(copy, "legal", "java.xml", "LICENSE"))
      assert_empty Dir.glob(File.join(layout.runtimes, "*.tmp"))

      File.write(File.join(copy, "marker"), "")
      assert_equal path, java.install(layout, LINUX)
      assert File.file?(File.join(copy, "marker")), "an existing copy is kept"

      assert_equal File.join(copy, "bin", "javaw.exe"), java.install(layout, WINDOWS)
    end
  end

  def test_a_new_version_removes_older_copies
    Dir.mktmpdir do |dir|
      layout = MinePractice::Paths::Layout.new(root: File.join(dir, "data"))
      old = MinePractice::BundledJava.locate(
        { "MINEPRACTICE_BUNDLED_JAVA" => FakeJavaHome.make(File.join(dir, "old"), version: "25.0.1", semantic: "25.0.1+8") }
      )
      old_copy = File.dirname(old.install(layout, LINUX), 2)
      mojang = File.join(layout.runtimes, "java-runtime-epsilon")
      FileUtils.mkdir_p(mojang)

      new = MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => FakeJavaHome.make(File.join(dir, "new")) })
      new.install(layout, LINUX)

      refute File.exist?(old_copy)
      assert File.directory?(mojang), "Mojang's runtimes are left alone"
    end
  end

  # Linux's dynamic loader runs any program; a copy of it inside the old
  # runtime stands in for a game still running on the old Java. (A copy of
  # sleep doesn't work everywhere: some distributions' coreutils is one
  # binary that picks the tool by its name, and exits for "java".)
  LOADER = "/lib64/ld-linux-x86-64.so.2"

  def test_an_older_copy_in_use_is_kept
    skip "needs /proc and #{LOADER}" unless File.directory?("/proc/self") && File.exist?(LOADER)

    Dir.mktmpdir do |dir|
      layout = MinePractice::Paths::Layout.new(root: File.join(dir, "data"))
      old = MinePractice::BundledJava.locate(
        { "MINEPRACTICE_BUNDLED_JAVA" => FakeJavaHome.make(File.join(dir, "old"), version: "25.0.1", semantic: "25.0.1+8") }
      )
      old_java = old.install(layout, LINUX)
      FileUtils.cp(LOADER, old_java)
      pid = Process.spawn(old_java, Gem.ruby, "-e", "sleep 30")
      begin
        sleep 0.1 until File.exist?("/proc/#{pid}/exe") && File.readlink("/proc/#{pid}/exe").start_with?(File.dirname(old_java))
        new = MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => FakeJavaHome.make(File.join(dir, "new")) })
        new.install(layout, LINUX)

        assert File.exist?(old_java)
      ensure
        Process.kill("KILL", pid)
        Process.wait(pid)
      end
    end
  end
end

# The bundled Java through the Api, with InstallerTest's made-up version
# (which asks for Java 21) and its faked servers.
class BundledJavaInstallTest < InstallerTest
  def api_with_java(dir, http, major:, runner: FakeRunner.new)
    home = FakeJavaHome.make(File.join(dir, "pkg"), version: "#{major}.0.9", semantic: "#{major}.0.9+1")
    MinePractice::Api.new(http: http, env: { "MINEPRACTICE_HOME" => File.join(dir, "data") }, platform: LINUX,
                          downloader: make_downloader(http), game_runner: runner,
                          bundled_java: MinePractice::BundledJava.locate({ "MINEPRACTICE_BUNDLED_JAVA" => home }))
  end

  # Only BundledJavaInstallTest's own tests; InstallerTest's run once already.
  def self.runnable_methods = public_instance_methods(false).grep(/\Atest_/).map(&:to_s)

  def test_the_bundled_java_replaces_mojangs_download
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses)
      runner = FakeRunner.new
      a = api_with_java(dir, http, major: 21, runner: runner)
      a.call("instances.create", { "version" => "test-1" })
      a.call("game.launch", { "instance" => "test-1", "player_name" => "Steve" })

      assert_equal File.join(dir, "data", "runtimes", "bundled-21.0.9+1", "bin", "java"), runner.argv.first
      refute_includes http.requested, JAVA_ALL
      refute_includes http.requested, "https://j/java"
    end
  end

  def test_another_major_version_still_downloads_mojangs
    Dir.mktmpdir do |dir|
      http = FakeHttp.new(responses)
      result = api_with_java(dir, http, major: 25).call("version.install", { "id" => "test-1" })

      assert_equal File.join(dir, "data", "runtimes", "java-runtime-delta", "bin", "java"), result[:java]
      assert_includes http.requested, "https://j/java"
    end
  end

  def test_the_instances_own_java_still_wins
    Dir.mktmpdir do |dir|
      java = File.join(dir, "my-java")
      File.write(java, "")
      runner = FakeRunner.new
      a = api_with_java(dir, FakeHttp.new(responses), major: 21, runner: runner)
      a.call("instances.create", { "version" => "test-1" })
      a.call("instances.update", { "id" => "test-1", "java_path" => java })
      a.call("game.launch", { "instance" => "test-1", "player_name" => "Steve" })

      assert_equal java, runner.argv.first
      refute File.exist?(File.join(dir, "data", "runtimes", "bundled-21.0.9+1"))
    end
  end
end
