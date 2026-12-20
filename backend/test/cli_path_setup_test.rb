# frozen_string_literal: true

require_relative "test_helper"
require_relative "cli_ux_test"

class PathSetupTest < Minitest::Test
  include CliRunner

  # Answers the PATH question with a fixed choice (0 add, 1 show, 2 not now,
  # nil for Esc), and counts the questions.
  class Answer
    attr_reader :asked

    def initialize(index)
      @index = index
      @asked = 0
    end

    def choose(_title, _rows, default: 0)
      _ = default
      @asked += 1
      @index
    end
  end

  # HKCU\Environment's Path, as WindowsUserPath reads and writes it.
  class FakeStore
    attr_reader :type, :value

    def initialize(type, value)
      @type = type
      @value = value
    end

    def read = [@type, @value]

    def write(type, value)
      @type = type
      @value = value
    end
  end

  def setup
    @home = Dir.mktmpdir
    @data = temp_data_dir
    @layout = MinePractice::Paths::Layout.new(root: @data)
  end

  def teardown
    FileUtils.rm_rf(@home)
  end

  def env(extra = {})
    { "HOME" => @home, "SHELL" => "/bin/bash", "PATH" => "/usr/bin:/bin", "MINEPRACTICE_CLI_DIR" => "/opt/mp/bin" }
      .merge(extra)
  end

  def setup_for(env, answer, windows: false, macos: false, windows_path: nil)
    err = StringIO.new
    path_setup = MinePractice::CLI::PathSetup.new(env: env, layout: @layout, text: MinePractice::CLI::Text.new(:en),
                                                  err: err, picker: answer, windows: windows, macos: macos,
                                                  windows_path: windows_path)
    [path_setup, err]
  end

  def offer(env, index, **kw)
    answer = Answer.new(index)
    path_setup, err = setup_for(env, answer, **kw)
    path_setup.offer
    [answer.asked, err.string]
  end

  def bashrc = File.read(File.join(@home, ".bashrc"))

  def test_adds_the_folder_to_the_shells_config
    File.write(File.join(@home, ".bashrc"), "alias ll='ls -l'")
    asked, err = offer(env, 0)

    assert_equal 1, asked
    assert_match(%r{mp works, but typing `mp` in a new terminal won't find it: /opt/mp/bin isn't on your PATH}, err)
    assert_match(%r{Added /opt/mp/bin to your PATH in ~/\.bashrc\. Open a new terminal}, err)
    assert_equal "alias ll='ls -l'\nexport PATH=\"/opt/mp/bin:$PATH\"  # #{MinePractice::CLI::PathSetup::MARK}\n", bashrc

    assert_equal 0, offer(env, 0).first # remembered
    assert_equal 1, bashrc.scan(MinePractice::CLI::PathSetup::MARK).size
  end

  def test_never_adds_a_line_twice
    File.write(File.join(@home, ".bashrc"), "export PATH=x  # #{MinePractice::CLI::PathSetup::MARK}\n")
    offer(env, 0)

    assert_equal 1, bashrc.scan(MinePractice::CLI::PathSetup::MARK).size
  end

  def test_folders_in_home_are_written_with_home
    offer(env("MINEPRACTICE_CLI_DIR" => File.join(@home, ".local", "bin")), 0)

    assert_includes bashrc, 'export PATH="$HOME/.local/bin:$PATH"'
  end

  def test_zsh_fish_and_macos_bash
    offer(env("SHELL" => "/bin/zsh", "ZDOTDIR" => File.join(@home, "zsh")), 0)
    assert_includes File.read(File.join(@home, "zsh", ".zshrc")), 'export PATH="/opt/mp/bin:$PATH"'

    FileUtils.rm_f(@layout.cli_file)
    offer(env("SHELL" => "/usr/bin/fish"), 0)
    assert_includes File.read(File.join(@home, ".config", "fish", "config.fish")), "fish_add_path -g '/opt/mp/bin'"

    FileUtils.rm_f(@layout.cli_file)
    offer(env, 0, macos: true)
    assert_includes File.read(File.join(@home, ".bash_profile")), 'export PATH="/opt/mp/bin:$PATH"'
  end

  def test_show_me_the_command_changes_nothing
    asked, err = offer(env, 1)

    assert_equal 1, asked
    assert_includes err, "  echo 'export PATH=\"/opt/mp/bin:$PATH\"  # #{MinePractice::CLI::PathSetup::MARK}' >> ~/.bashrc"
    refute File.exist?(File.join(@home, ".bashrc"))
    assert_equal 0, offer(env, 1).first
  end

  def test_an_unknown_shell_gets_the_command
    _, err = offer(env("SHELL" => "/bin/tcsh"), 0)

    assert_match(/doesn't know where your shell \(\/bin\/tcsh\) keeps its PATH/, err)
    assert_match(/echo 'export PATH=/, err)
  end

  def test_not_now_is_asked_once_more_and_then_never
    assert_equal [1, "mp works, but typing `mp` in a new terminal won't find it: /opt/mp/bin isn't on your PATH.\n" \
                     "OK. mp asks once more another time.\n"], offer(env, 2)
    assert_equal 1, offer(env, nil).first # Esc is "not now" too
    assert_equal 0, offer(env, 2).first
  end

  def test_nothing_to_offer
    assert_equal 0, offer(env("PATH" => "/usr/bin:/opt/mp/bin/"), 0).first # already there
    assert_equal 0, offer(env("MINEPRACTICE_CLI_DIR" => nil), 0).first # a source checkout
  end

  def test_windows_keeps_the_values_type_and_tells_windows
    store = FakeStore.new(2, "%USERPROFILE%\\bin;C:\\Tools") # REG_EXPAND_SZ
    broadcasts = 0
    windows_path = MinePractice::CLI::WindowsUserPath.new(store: store, broadcast: -> { broadcasts += 1 })
    dir = "C:\\Users\\a\\AppData\\Local\\Programs\\MinePractice\\bin"
    windows_env = { "PATH" => "C:\\Windows;C:\\Tools", "MINEPRACTICE_CLI_DIR" => "#{dir}\\", "HOME" => @home }
    _, err = offer(windows_env, 0, windows: true, windows_path: windows_path)

    assert_equal [2, "%USERPROFILE%\\bin;C:\\Tools;#{dir}"], [store.type, store.value]
    assert_equal 1, broadcasts
    assert_match(/Added C:\\Users.*MinePractice\\bin to your PATH\. Open a new terminal/, err)
  end

  def test_windows_folder_already_in_the_registry_is_not_added_again
    store = FakeStore.new(1, "C:\\MP\\bin\\")
    MinePractice::CLI::WindowsUserPath.new(store: store, broadcast: -> {}).add("c:\\mp\\bin")

    assert_equal "C:\\MP\\bin\\", store.value
  end

  def test_windows_paths_compare_without_case
    windows_env = { "PATH" => "c:\\mp\\BIN\\;C:\\Windows", "MINEPRACTICE_CLI_DIR" => "C:\\MP\\bin", "HOME" => @home }

    assert_equal 0, offer(windows_env, 0, windows: true).first
  end

  def test_windows_show_me_names_the_folder
    windows_env = { "PATH" => "C:\\Windows", "MINEPRACTICE_CLI_DIR" => "C:\\MP\\bin", "HOME" => @home }
    _, err = offer(windows_env, 1, windows: true)

    assert_match(/Environment Variables.*\n  C:\\MP\\bin\n/, err)
  end

  def test_in_the_cli_only_after_a_command_that_worked_in_a_terminal
    api = fake_api(dir: @data)
    status, _, err = mp(api, "paths", tty: true, keys: [:enter], env: env)
    assert_equal 0, status
    assert_match(/Set up `mp`\? Add it for me/, err)
    assert_includes bashrc, "/opt/mp/bin"

    FileUtils.rm_f(@layout.cli_file)
    refute_match(/Set up/, mp(api, "paths", env: env)[2]) # a pipe
    refute_match(/Set up/, mp(api, "instal", tty: true, env: env)[2]) # a usage error
    refute_match(/Set up/, mp(api, "completions", "bash", tty: true, env: env)[2])
  end
end

class AppImageShimTest < Minitest::Test
  def setup
    @home = Dir.mktmpdir
    @layout = MinePractice::Paths::Layout.new(root: temp_data_dir)
    @appimage = File.join(@home, "Downloads", "Mine Practice's.AppImage")
    FileUtils.mkdir_p(File.dirname(@appimage))
    File.write(@appimage, "#!/bin/sh\necho \"appimage $*\"\n")
    File.chmod(0o755, @appimage)
  end

  def teardown
    FileUtils.rm_rf(@home)
  end

  def path_setup(env, index = 0)
    picker = PathSetupTest::Answer.new(index)
    @err = StringIO.new
    MinePractice::CLI::PathSetup.new(env: env, layout: @layout, text: MinePractice::CLI::Text.new(:en), err: @err,
                                     picker: picker)
  end

  def env(extra = {})
    { "HOME" => @home, "SHELL" => "/bin/bash", "PATH" => "/usr/bin", "APPIMAGE" => @appimage,
      "MINEPRACTICE_APPIMAGE_MP" => "1" }.merge(extra)
  end

  def shim = File.join(@home, ".local", "bin", "mp")

  def run_shim(*args, env: {})
    IO.popen(env, [shim, *args], err: %i[child out], &:read)
  end

  def test_add_writes_the_shim_and_puts_its_folder_on_path
    path_setup(env).offer

    assert File.executable?(shim)
    assert_equal "appimage mp launch 1.21.4\n", run_shim("launch", "1.21.4")
    assert_includes File.read(File.join(@home, ".bashrc")), 'export PATH="$HOME/.local/bin:$PATH"'
    assert_match(%r{Put mp in ~/\.local/bin; it starts .*Mine Practice's\.AppImage}, @err.string)
  end

  def test_a_folder_already_on_path_only_gets_the_shim
    path_setup(env("PATH" => "/usr/bin:#{@home}/.local/bin")).offer

    assert File.executable?(shim)
    refute File.exist?(File.join(@home, ".bashrc"))
  end

  def test_nothing_to_do_when_the_shim_points_here_and_is_on_path
    s = path_setup(env("PATH" => "#{@home}/.local/bin"))
    s.offer
    FileUtils.rm_f(@layout.cli_file)
    picker = PathSetupTest::Answer.new(0)
    MinePractice::CLI::PathSetup.new(env: env("PATH" => "#{@home}/.local/bin"), layout: @layout,
                                     text: MinePractice::CLI::Text.new(:en), err: StringIO.new, picker: picker).offer

    assert_equal 0, picker.asked
  end

  def test_the_shim_follows_the_appimage
    path_setup(env).offer
    moved = File.join(@home, "Games", "MinePractice-0.5.3.AppImage")
    FileUtils.mkdir_p(File.dirname(moved))
    FileUtils.mv(@appimage, moved)

    assert_equal 127, (run_shim("launch") && $?.exitstatus)
    assert_match(/mp: MinePractice is no longer at .*Mine Practice's\.AppImage\. Start the AppImage once from its new place/,
                 run_shim("launch"))
    assert_match(/MinePractice 不再位于/, run_shim("launch", env: { "LANG" => "zh_CN.UTF-8" }))

    assert path_setup(env("APPIMAGE" => moved, "MINEPRACTICE_APPIMAGE_MP" => nil)).refresh_shim
    assert_equal "appimage mp version\n", run_shim("version")
    refute path_setup(env("APPIMAGE" => moved)).refresh_shim # already points there
  end

  def test_someone_elses_mp_is_never_touched
    FileUtils.mkdir_p(File.dirname(shim))
    File.write(shim, "#!/bin/sh\necho other\n")

    refute path_setup(env).refresh_shim
    path_setup(env).offer
    assert_equal "#!/bin/sh\necho other\n", File.read(shim)
    assert_match(/another program's mp is there/, @err.string)
    assert_match(/alias mp=/, @err.string)
  end
end

# Advanced options' "Set up mp" (cli.path_status, cli.path_setup): the same
# setup as the terminal's offer, without asking, for the window's backend.
class PathSetupForTheWindowTest < Minitest::Test
  def setup
    @home = Dir.mktmpdir
    @data = temp_data_dir
    @appimage = File.join(@home, "MinePractice.AppImage")
  end

  def teardown
    FileUtils.rm_rf(@home)
  end

  # What the window's backend sees when started from the AppImage: APPIMAGE
  # and APPDIR (the backend is inside it), but no MINEPRACTICE_APPIMAGE_MP.
  def appimage_env(extra = {})
    { "MINEPRACTICE_HOME" => @data, "HOME" => @home, "SHELL" => "/bin/bash", "PATH" => "/usr/bin",
      "APPIMAGE" => @appimage, "APPDIR" => File.dirname(MinePractice::Api::BACKEND_DIR) }.merge(extra)
  end

  def api(env, platform: LINUX, windows_path: nil)
    MinePractice::Api.new(http: FakeHttp.new, env: env, platform: platform, windows_path: windows_path)
  end

  def shim = File.join(@home, ".local", "bin", "mp")

  def test_package_env
    backend = "/tmp/.mount_MineP1/usr/lib/minepractice/backend"
    env = { "APPIMAGE" => "/home/a/M.AppImage", "APPDIR" => "/tmp/.mount_MineP1" }
    package_env = ->(e, **kw) { MinePractice::CLI::PathSetup.package_env(e, backend_dir: backend, windows: false, **kw) }

    assert_equal "1", package_env.call(env)["MINEPRACTICE_APPIMAGE_MP"]
    # An AppImage's variables leak into programs started from it; a backend
    # outside the AppImage isn't the AppImage's.
    assert_nil package_env.call(env, backend_dir: "/home/a/MinePractice/backend")["MINEPRACTICE_APPIMAGE_MP"]
    assert_nil package_env.call(env.merge("APPDIR" => "/tmp/.mount_MineP"))["MINEPRACTICE_APPIMAGE_MP"]

    Dir.mktmpdir do |install|
      FileUtils.mkdir_p(File.join(install, "bin"))
      File.write(File.join(install, "bin", "mp.cmd"), "")
      backend = File.join(install, "backend")
      windows = MinePractice::CLI::PathSetup.package_env({}, backend_dir: backend, windows: true)
      assert_equal File.join(install, "bin").tr("/", "\\"), windows["MINEPRACTICE_CLI_DIR"]
      assert_empty MinePractice::CLI::PathSetup.package_env({}, backend_dir: backend, windows: false)
      assert_empty MinePractice::CLI::PathSetup.package_env({}, backend_dir: File.join(@home, "backend"), windows: true)
    end
  end

  def test_a_checkout_has_nothing_to_set_up
    api = api({ "MINEPRACTICE_HOME" => @data, "HOME" => @home })

    assert_equal({ "available" => false }, api.call("cli.path_status"))
    error = assert_raises(MinePractice::UnsupportedError) { api.call("cli.path_setup") }
    assert_equal "unsupported", error.code
  end

  def test_the_appimage_writes_the_shim_and_adds_its_folder
    api = api(appimage_env)
    status = api.call("cli.path_status")
    assert_equal({ "available" => true, "dir" => File.dirname(shim), "shim" => shim, "ready" => false,
                   "blocked" => false }, status)

    result = api.call("cli.path_setup")
    assert result["ready"]
    assert_equal File.join(@home, ".bashrc"), result["added_to"]
    assert_includes File.read(shim), "exec \"$appimage\" mp \"$@\""
    assert_includes File.read(shim), "# appimage: #{@appimage}"
    assert_includes File.read(File.join(@home, ".bashrc")), 'export PATH="$HOME/.local/bin:$PATH"'

    # The window's PATH doesn't change, but a new terminal reads .bashrc.
    assert api.call("cli.path_status")["ready"]
    assert_equal "added", JSON.parse(File.read(MinePractice::Paths::Layout.new(root: @data).cli_file))
                                .dig("path_setup", "answer")
    # Again: nothing more to do, nothing added twice.
    refute api.call("cli.path_setup").key?("added_to")
    assert_equal 1, File.read(File.join(@home, ".bashrc")).scan(MinePractice::CLI::PathSetup::MARK).size
  end

  def test_a_moved_appimage_is_not_ready_until_the_shim_follows
    api(appimage_env("PATH" => "/usr/bin:#{@home}/.local/bin")).call("cli.path_setup")
    moved = api(appimage_env("PATH" => "/usr/bin:#{@home}/.local/bin", "APPIMAGE" => "#{@appimage}.new"))

    refute moved.call("cli.path_status")["ready"]
    assert moved.call("cli.path_setup")["ready"]
    assert_includes File.read(shim), "# appimage: #{@appimage}.new"
    refute File.exist?(File.join(@home, ".bashrc"))
  end

  def test_an_unknown_shell_gets_a_line_to_add
    result = api(appimage_env("SHELL" => "/usr/bin/xonsh")).call("cli.path_setup")

    assert_equal 'export PATH="$HOME/.local/bin:$PATH"  # added by MinePractice, for the mp command', result["manual"]
    refute result["ready"]
    assert File.executable?(shim)
  end

  def test_someone_elses_mp_is_left_alone
    FileUtils.mkdir_p(File.dirname(shim))
    File.write(shim, "#!/bin/sh\necho other\n")
    api = api(appimage_env)

    assert api.call("cli.path_status")["blocked"]
    error = assert_raises(MinePractice::Error) { api.call("cli.path_setup") }
    assert_match(/belongs to another program/, error.message)
    assert_equal "#!/bin/sh\necho other\n", File.read(shim)
  end

  def test_windows_adds_the_folder_to_the_users_path
    store = PathSetupTest::FakeStore.new(2, "%USERPROFILE%\\bin")
    broadcasts = 0
    windows_path = MinePractice::CLI::WindowsUserPath.new(store: store, broadcast: -> { broadcasts += 1 })
    env = { "MINEPRACTICE_HOME" => @data, "HOME" => @home, "PATH" => "C:\\Windows",
            "MINEPRACTICE_CLI_DIR" => "C:\\Program Files\\MinePractice\\bin\\" }
    api = api(env, platform: WINDOWS, windows_path: windows_path)

    refute api.call("cli.path_status")["ready"]
    result = api.call("cli.path_setup")
    assert_equal "HKCU\\Environment", result["added_to"]
    assert result["ready"]
    assert_equal [2, "%USERPROFILE%\\bin;C:\\Program Files\\MinePractice\\bin"], store.read
    assert_equal 1, broadcasts
    assert api.call("cli.path_status")["ready"]
  end
end
