# frozen_string_literal: true

require_relative "test_helper"

class CLITest < Minitest::Test
  def run_cli(*argv)
    out = StringIO.new
    err = StringIO.new
    status = MinePractice::CLI.new(api: fake_api, out: out, err: err).run(argv)
    [status, out.string, err.string]
  end

  def test_versions_lists_releases_and_marks_latest
    status, out, = run_cli("versions")

    assert_equal 0, status
    assert_match(/^1\.21\.4\s+release\s+2024-12-03  \(latest\)$/, out)
    refute_match(/25w02a/, out)
  end

  def test_versions_all_as_json
    status, out, = run_cli("versions", "--all", "--json")

    assert_equal 0, status
    assert_equal 4, JSON.parse(out)["versions"].size
  end

  def test_bad_option_is_a_usage_error
    status, _, err = run_cli("versions", "--type", "bogus")

    assert_equal 2, status
    assert_match(/invalid argument/, err)
  end

  def test_unknown_command
    status, _, err = run_cli("fly")

    assert_equal 2, status
    assert_match(/unknown command "fly"/, err)
  end

  def test_version
    assert_equal [0, "#{MinePractice::VERSION}\n", ""], run_cli("version")
  end
end

class PathsTest < Minitest::Test
  def data_dir(env, os)
    MinePractice::Paths.data_dir(env: env, host_os: os)
  end

  def test_override
    assert_equal "/x", data_dir({ "MINEPRACTICE_HOME" => "/x", "HOME" => "/h" }, "linux-gnu")
  end

  def test_linux_defaults_and_xdg
    assert_equal "/h/.local/share/minepractice", data_dir({ "HOME" => "/h" }, "linux-gnu")
    assert_equal "/d/minepractice", data_dir({ "HOME" => "/h", "XDG_DATA_HOME" => "/d" }, "linux-gnu")
  end

  def test_windows_uses_appdata
    assert_equal "C:/Users/a/AppData/Roaming/.minepractice",
                 data_dir({ "HOME" => "C:/Users/a", "APPDATA" => "C:/Users/a/AppData/Roaming" }, "mingw32")
  end

  def test_macos
    assert_equal "/h/Library/Application Support/minepractice", data_dir({ "HOME" => "/h" }, "darwin23")
  end
end
