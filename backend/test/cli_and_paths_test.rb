# frozen_string_literal: true

require_relative "test_helper"
require_relative "accounts_test"

class CLITest < Minitest::Test
  def run_cli(*argv)
    out = StringIO.new
    err = StringIO.new
    status = MinePractice::CLI.new(api: fake_api, out: out, err: err, env: {}).run(argv)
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
    assert_match(/--type can't be "bogus": use release, snapshot, old_beta or old_alpha/, err)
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

class AccountsCliTest < Minitest::Test
  def setup
    profiles = [FakeSkinServer::STEVE, FakeSkinServer::ALEX]
    @api = MinePractice::Api.new(http: FakeHttp.new(FakeSkinServer.responses(profiles: profiles)),
                                 env: { "MINEPRACTICE_HOME" => temp_data_dir })
  end

  def run_cli(*argv, input: "")
    out = StringIO.new
    err = StringIO.new
    status = MinePractice::CLI.new(api: @api, out: out, err: err, input: StringIO.new(input), env: {}).run(argv)
    [status, out.string, err.string]
  end

  def test_add_use_and_remove
    assert_match(/No accounts: playing offline/, run_cli("accounts")[1])

    status, _, err = run_cli("accounts", "add", FakeSkinServer::API, "--user", "steve@example.com", input: "secret\n")
    assert_equal 1, status
    assert_match(/several players.*\n  Steve\n  Alex/m, err)

    status, out, = run_cli("accounts", "add", FakeSkinServer::API, "--user", "steve@example.com", "--profile", "Alex",
                           input: "secret\n")
    assert_equal 0, status
    assert_equal "Signed in as Alex on Example Skins; it plays from now on\n", out
    assert_match(/^\* \h{16}\s+Alex\s+Example Skins$/, run_cli("accounts")[1])

    assert_equal [0, "Playing offline\n", ""], run_cli("accounts", "use", "offline")
    assert_equal [0, "Playing as Alex (Example Skins)\n", ""], run_cli("accounts", "use", "Alex")
    assert_equal [0, "Signed out and removed Alex (Example Skins)\n", ""], run_cli("accounts", "remove", "Alex")
  end

  def test_a_wrong_password
    status, _, err = run_cli("accounts", "add", FakeSkinServer::API, "--user", "steve@example.com", "--profile", "Alex",
                             input: "nope\n")

    assert_equal 1, status
    assert_equal "mp: Wrong password.\n", err
  end

  def test_add_needs_a_user
    assert_equal 2, run_cli("accounts", "add").first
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
