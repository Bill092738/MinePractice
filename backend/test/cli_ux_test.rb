# frozen_string_literal: true

require_relative "test_helper"
require_relative "accounts_test"
require_relative "instances_and_settings_test"

# A StringIO that says it is a terminal.
class FakeTTY < StringIO
  def tty? = true
  def noecho = yield(self)
end

# Keys for a Picker, as Keys' decoders would name them.
class FakeKeys
  def initialize(*keys)
    @keys = keys
  end

  def next_key = @keys.shift || :cancel
end

module CliRunner
  # Runs mp with +argv+; +tty+ makes stdin, stdout and stderr terminals,
  # +keys+ are the keys pressed in lists.
  def mp(api, *argv, env: {}, tty: false, keys: [], ansi: false, input: "", windows_path: nil)
    io = tty ? FakeTTY : StringIO
    out = io.new
    err = io.new
    stdin = io.new(input)
    console = MinePractice::CLI::Console.new(input: stdin, out: out, err: err, env: env, ansi: ansi,
                                             color: !argv.include?("--no-color"))
    cli = MinePractice::CLI.new(api: api, out: out, err: err, input: stdin, env: env, console: console,
                                keys: FakeKeys.new(*keys), windows_path: windows_path)
    [cli.run(argv), out.string, err.string]
  end
end

class CliHelpTest < Minitest::Test
  include CliRunner

  def setup
    @api = fake_api
  end

  def test_every_command_has_help_and_a_handler
    MinePractice::CLI::Commands::ALL.each do |command|
      [command, *command.subcommands].reject(&:group?).each do |c|
        assert MinePractice::CLI::HANDLERS.key?(c.full_name) || c.name == "help", "no handler for #{c.full_name}"
      end
    end
    leaves = MinePractice::CLI::Commands::ALL.flat_map { |c| c.group? ? c.subcommands : [c] }.map(&:full_name)
    assert_empty MinePractice::CLI::HANDLERS.keys - leaves
  end

  def test_command_help_three_ways
    help = mp(@api, "help", "launch")
    assert_equal 0, help[0]
    assert_match(/\AInstall if needed, then play\.\n\nUsage:\n  mp launch INSTANCE \[options\]/, help[1])
    assert_match(/--memory MB\s+Memory for the game, in MB/, help[1])
    assert_match(/^  mp launch 1\.21\.4 --name Steve\s+# play offline as Steve$/, help[1])

    assert_equal help, mp(@api, "launch", "--help")
    assert_equal help, mp(@api, "launch", "1.21.4", "-h")
  end

  def test_subcommand_and_group_help
    status, out, = mp(@api, "instances", "delete", "--help")
    assert_equal 0, status
    assert_match(/--yes, -y\s+Don't ask first/, out)

    status, out, = mp(@api, "help", "instances")
    assert_equal 0, status
    assert_match(/^  mp instances \[list\] \[options\]$/, out)
    assert_match(/^  prepare-mods INSTANCE\s+Install a mod loader/, out)
  end

  def test_top_help_has_every_visible_command_and_no_hidden_one
    _, out, = mp(@api)

    MinePractice::CLI::Commands.visible.each { |c| assert_match(/^  #{c.name}\b/, out) }
    refute_match(/__complete/, out)
    assert_equal out, mp(@api, "--help")[1]
  end

  def test_help_for_something_that_isnt_there
    status, _, err = mp(@api, "help", "instances", "delet")

    assert_equal 2, status
    assert_match(/Did you mean `mp help instances delete`\?/, err)
  end

  def test_chinese_help
    _, out, = mp(@api, "--lang", "zh", "help", "launch")

    assert_match(/\A如有必要则安装，然后游玩。\n\n用法：/, out)
    assert_match(/# 以 Steve 离线游玩$/, out)
  end

  def test_help_is_plain_when_piped_and_colored_on_a_terminal
    refute_includes mp(@api, "help")[1], "\e["
    assert_includes mp(@api, "help", tty: true, ansi: true)[1], "\e[1m"
    refute_includes mp(@api, "help", "--no-color", tty: true, ansi: true)[1], "\e["
    refute_includes mp(@api, "help", tty: true, ansi: true, env: { "NO_COLOR" => "1" })[1], "\e["
    refute_includes mp(@api, "help", tty: true, ansi: false)[1], "\e["
  end
end

class CliSuggestionTest < Minitest::Test
  include CliRunner

  def setup
    @api = fake_api
  end

  def test_distance
    assert_equal 1, MinePractice::CLI::Suggest.distance("instal", "install")
    assert_equal 1, MinePractice::CLI::Suggest.distance("acounts", "accounts")
    assert_equal 1, MinePractice::CLI::Suggest.distance("luanch", "launch")
  end

  def test_closest
    commands = MinePractice::CLI::Commands.visible.map(&:name)
    assert_equal "install", MinePractice::CLI::Suggest.closest("instal", commands)
    assert_equal "instances", MinePractice::CLI::Suggest.closest("instnaces", commands)
    assert_equal "launch", MinePractice::CLI::Suggest.closest("luanch", commands)
    assert_equal "settings", MinePractice::CLI::Suggest.closest("sett", commands)
    assert_nil MinePractice::CLI::Suggest.closest("fly", commands)
  end

  def test_unknown_command
    status, out, err = mp(@api, "instal", "1.21.4")

    assert_equal 2, status
    assert_empty out
    assert_equal "mp: unknown command \"instal\"\nDid you mean `mp install`?\n", err
  end

  def test_unknown_command_without_a_suggestion
    assert_equal [2, "", "mp: unknown command \"fly\"\nRun `mp help` to see every command.\n"], mp(@api, "fly")
  end

  def test_unknown_subcommand
    status, _, err = mp(@api, "accounts", "remvoe", "Steve")

    assert_equal 2, status
    assert_match(/accounts has no subcommand "remvoe"\nDid you mean `mp accounts remove`\?/, err)
  end

  def test_unknown_option
    status, _, err = mp(@api, "launch", "1.21.4", "--nmae", "Steve")

    assert_equal 2, status
    assert_equal "mp: launch has no option --nmae\nDid you mean `--name`?\n" \
                 "Usage: mp launch INSTANCE [options]. Run `mp help launch` for more.\n", err
  end

  def test_bad_value
    status, _, err = mp(@api, "instances", "prepare-mods", "x", "--loader", "fabirc")

    assert_equal 2, status
    assert_match(/--loader can't be "fabirc": use fabric, forge, neoforge or quilt\nDid you mean `--loader fabric`\?/, err)
  end

  def test_missing_value_and_too_many_arguments
    assert_match(/--name needs a value, e.g. --name NAME/, mp(@api, "launch", "x", "--name")[2])
    assert_match(/install takes only VERSION, but also got 1\.20/, mp(@api, "install", "1.21", "1.20")[2])
    assert_match(/paths takes no arguments, but got x/, mp(@api, "paths", "x")[2])
  end

  def test_chinese_suggestions_and_errors
    status, _, err = mp(@api, "instal", env: { "LANG" => "zh_CN.UTF-8" })
    assert_equal 2, status
    assert_equal "mp: 未知的命令 \"instal\"\n您是指 `mp install` 吗？\n", err

    status, _, err = mp(@api, "launch", "nothing", env: { "LANG" => "zh_CN.UTF-8" })
    assert_equal 1, status
    assert_match(/\Amp: .*nothing/, err)
  end
end

class CliLanguageTest < Minitest::Test
  include CliRunner

  def detect(**kw) = MinePractice::CLI::Text.detect(**kw)

  def test_detect
    assert_equal :zh, detect(env: { "LANG" => "zh_CN.UTF-8" })
    assert_equal :zh, detect(env: { "LC_ALL" => "zh_TW.UTF-8", "LANG" => "en_US.UTF-8" })
    assert_equal :en, detect(env: { "LANG" => "en_US.UTF-8" }, saved: "zh-CN")
    assert_equal :zh, detect(env: { "LANG" => "C.UTF-8" }, saved: "zh-CN")
    assert_equal :zh, detect(env: {}, saved: "zh-CN")
    assert_equal :en, detect(env: {})
    assert_equal :en, detect(flag: :en, env: { "LANG" => "zh_CN.UTF-8" })
  end

  def test_the_windows_language_choice_counts_when_the_environment_names_none
    api = fake_api
    api.call("settings.set", { "language" => "zh-CN" })
    out = StringIO.new
    MinePractice::CLI.new(api: api, out: out, err: StringIO.new, input: StringIO.new, env: {}).run(["help"])

    assert_match(/用法/, out.string)
  end

  def test_chinese_explains_backend_errors
    text = MinePractice::CLI::Text.new(:zh)
    error = MinePractice::HttpError.new("could not reach x")

    assert_equal "我们无法到达下载服务器。请检查您的互联网连接。（详细信息：could not reach x）", text.describe(error)
  end

  def test_every_string_is_in_both_languages
    assert_equal MinePractice::CLI::Text::EN.keys.sort, MinePractice::CLI::Text::ZH.keys.sort
  end

  def test_bad_lang
    _, _, err = mp(fake_api, "--lang", "fr", "help")
    assert_match(/--lang can't be "fr": use en, zh/, err)
  end
end

class CliDeleteTest < Minitest::Test
  include CliRunner

  def setup
    @api = fake_api
    @api.call("instances.create", { "version" => "1.21.4", "name" => "Mods" })
    @api.call("instances.update", { "id" => "mods", "folder" => "own" })
    saves = File.join(@api.call("instances.list")[:instances].first[:game_dir], "saves")
    %w[Castle Farm].each { |w| FileUtils.mkdir_p(File.join(saves, w)) }
  end

  def count = @api.call("instances.list")[:instances].size

  def test_a_script_must_say_yes
    status, out, err = mp(@api, "instances", "delete", "mods")

    assert_equal 2, status
    assert_empty out
    assert_match(/This deletes Mods and its own game folder, for good: .*mods.game\n/, err)
    assert_match(/Its 2 worlds go with it: Castle and Farm\./, err)
    assert_match(/add --yes to delete without asking\nTo delete it: `mp instances delete mods --yes`/, err)
    assert_equal 1, count
  end

  def test_yes
    status, out, = mp(@api, "instances", "delete", "mods", "-y")

    assert_equal [0, "Deleted Mods and its own game folder\n"], [status, out]
    assert_equal 0, count
  end

  def test_asks_in_a_terminal_and_keeps_it_by_default
    status, _, err = mp(@api, "instances", "delete", "mods", tty: true, keys: [:enter])

    assert_equal 1, status
    assert_match(/Delete Mods\? No, keep it/, err)
    assert_match(/Nothing was deleted/, err)
    assert_equal 1, count
  end

  def test_asks_in_a_terminal_and_deletes_when_told
    status, out, = mp(@api, "instances", "delete", "mods", tty: true, keys: %i[down enter])

    assert_equal 0, status
    assert_match(/Deleted Mods/, out)
    assert_equal 0, count
  end

  def test_picks_the_instance_in_a_terminal
    status, _, err = mp(@api, "instances", "delete", tty: true, keys: %i[enter down enter])

    assert_equal 0, status
    assert_match(/Which instance\? Mods\r\n/, err)
    assert_equal 0, count
  end

  def test_escape_cancels_the_choice
    status, _, err = mp(@api, "instances", "delete", tty: true, keys: [:cancel])

    assert_equal 1, status
    assert_match(/Which instance\? Cancelled\./, err)
    assert_equal 1, count
  end
end

class CliQuestionsTest < Minitest::Test
  include CliRunner

  def test_world_conflicts_are_asked_in_a_terminal
    api = InstanceCLITest.new("x").loader_api
    api.call("instances.create", { "version" => "1.21.4", "name" => "My Mods" })
    dirs = api.call("paths")
    [File.join(dirs[:game_dir], "saves", "W"), File.join(dirs[:data_dir], "instances", "my-mods", "game", "saves", "W")]
      .each { |world| FileUtils.mkdir_p(world) && File.write(File.join(world, "level.dat"), world) }
    status, _, err = mp(api, "instances", "prepare-mods", "my-mods", tty: true, keys: %i[down down enter])

    assert_equal 0, status
    assert_match(/already has worlds called W\. What should happen to them\? Skip them/, err)
  end

  def test_several_players_are_asked_in_a_terminal
    api = MinePractice::Api.new(http: FakeHttp.new(FakeSkinServer.responses(profiles: [FakeSkinServer::STEVE,
                                                                                        FakeSkinServer::ALEX])),
                                env: { "MINEPRACTICE_HOME" => temp_data_dir })
    status, out, err = mp(api, "accounts", "add", FakeSkinServer::API, "--user", "s@example.com", input: "secret\n",
                                                                                                 tty: true, keys: %i[down enter])
    assert_equal 0, status
    assert_match(/Which one\? Alex/, err)
    assert_match(/Signed in as Alex/, out)

    status, out, = mp(api, "accounts", "use", tty: true, keys: [:enter])
    assert_equal [0, "Playing offline\n"], [status, out]
  end
end

class CliPickerTest < Minitest::Test
  def picker(keys, ansi:, height: 24)
    err = FakeTTY.new
    console = MinePractice::CLI::Console.new(input: FakeTTY.new, out: FakeTTY.new, err: err, env: {}, ansi: ansi)
    console.define_singleton_method(:height) { |_io = nil| height }
    [MinePractice::CLI::Picker.new(console, MinePractice::CLI::Text.new(:en), keys: FakeKeys.new(*keys)), err]
  end

  def test_moves_wraps_and_chooses
    p, = picker(%i[down down down enter], ansi: true)
    assert_equal 0, p.choose("Which?", %w[a b c])

    p, = picker(%i[up enter], ansi: true)
    assert_equal 2, p.choose("Which?", %w[a b c])

    p, = picker([:cancel], ansi: true)
    assert_nil p.choose("Which?", %w[a b c])
  end

  def test_ansi_redraws_in_place_and_clears_up
    p, err = picker(%i[down enter], ansi: true)
    p.choose("Which?", %w[a b])

    assert_includes err.string, "\e[3A" # back to the first row
    assert_includes err.string, "\e[4A\r\e[J" # back to the title, then clear
    assert err.string.end_with?("Which? \e[36mb\e[0m\r\n")
  end

  def test_plain_console_never_moves_the_cursor
    p, err = picker(%i[down enter], ansi: false)
    p.choose("Which?", %w[a bb])

    refute_includes err.string, "\e"
    assert_includes err.string, "  a\r\n  bb\r\n"
    assert_includes err.string, "\r> bb"
    assert err.string.end_with?("Which? bb\r\n")
  end

  def test_long_lists_scroll
    p, err = picker([*[:down] * 7, :enter], ansi: true, height: 6)

    assert_equal 7, p.choose("Which?", (1..10).map(&:to_s))
    assert_includes err.string, "> 8"
  end

  def test_display_width
    assert_equal 4, MinePractice::CLI::Picker.width("实例")
    assert_equal 3, MinePractice::CLI::Picker.width("abc")
  end
end

class CliKeysTest < Minitest::Test
  # Characters as a terminal gives them, with nothing more to come at the end.
  class Source
    def initialize(chars)
      @chars = chars.dup
    end

    def read_char = @chars.shift
    def ready?(_seconds) = @chars.any?
  end

  def unix(*chars) = decode(MinePractice::CLI::Keys::UnixDecoder, chars)
  def windows(*chars) = decode(MinePractice::CLI::Keys::WindowsDecoder, chars)

  def decode(decoder, chars)
    source = Source.new(chars)
    reader = decoder.new(source)
    result = []
    result << reader.next_key while source.ready?(0)
    result
  end

  def test_unix
    assert_equal %i[up down], unix("\e", "[", "A", "\e", "[", "B")
    assert_equal %i[up down], unix("\e", "O", "A", "\e", "O", "B") # application cursor mode
    assert_equal [:up], unix("\e", "[", "1", ";", "2", "A") # with modifiers
    assert_equal [:enter, :enter], unix("\r", "\n")
    assert_equal [:cancel], unix("\x03")
    assert_equal [:cancel], unix("\e") # a lone Esc
    assert_equal [nil, nil], unix("\e", "[", "C", "x") # right arrow, a letter
  end

  def test_windows
    assert_equal %i[up down], windows("\xE0".b, "H", "\xE0".b, "P")
    assert_equal %i[up down], windows("\u00E0", "H", "\x00", "P") # _getwch's 0xE0 as a character
    assert_equal [nil], windows("\xE0".b, "K")
    assert_equal %i[enter cancel cancel], windows("\r", "\e", "\x03")
  end

  def test_io_source_splits_what_getch_returns
    io = Object.new
    io.define_singleton_method(:getch) { "\xE0H".b }
    source = MinePractice::CLI::Keys::IOSource.new(io, getch: true)

    assert_equal ["\xE0".b, "H"], [source.read_char, source.read_char]
  end
end

class CliCompletionTest < Minitest::Test
  include CliRunner

  def setup
    @api = fake_api
    @api.call("instances.create", { "version" => "1.21.4" })
    @api.call("instances.create", { "version" => "1.8.9" })
  end

  def complete(*words) = mp(@api, "__complete", *words)[1].lines.map(&:chomp)

  def test_commands_subcommands_and_options
    assert_equal %w[install instances], complete("@ins")
    assert_includes complete("instances", "@"), "prepare-mods"
    assert_includes complete("instances", "@"), "--json"
    assert_equal ["--yes"], complete("instances", "delete", "@--y")
    assert_equal %w[launch], complete("help", "@lau")
  end

  def test_arguments_from_the_data_folder
    assert_equal %w[1.21.4 1.8.9], complete("launch", "@")
    assert_equal %w[1.8.9], complete("launch", "--name", "Steve", "@1.8")
    assert_equal %w[offline], complete("accounts", "use", "@")
    assert_equal %w[fabric forge neoforge quilt], complete("instances", "prepare-mods", "1.21.4", "--loader", "@")
    assert_equal %w[mojang bmclapi], complete("settings", "set", "download_source", "@")
    assert_equal %w[zh], complete("--lang", "@z")
    assert_equal %w[1.21.4 1.8.9], complete("--lang", "zh", "launch", "@")
  end

  def test_a_finished_command_offers_nothing_more
    assert_empty complete("launch", "1.21.4", "@")
    assert_empty complete("nonsense", "@")
  end

  def test_scripts
    %w[bash zsh fish powershell].each do |shell|
      status, out, = mp(@api, "completions", shell)
      assert_equal 0, status
      assert_includes out, "mp __complete"
    end
    assert_equal 2, mp(@api, "completions").first
  end

  def test_shell_scripts_parse
    { "bash" => %w[bash -n], "zsh" => %w[zsh -n], "fish" => %w[fish --no-execute] }.each do |shell, command|
      next unless system("command -v #{command.first} >/dev/null 2>&1")

      script = mp(@api, "completions", shell)[1]
      Dir.mktmpdir do |dir|
        path = File.join(dir, "mp.#{shell}")
        File.write(path, script)
        assert system(*command, path, err: File::NULL), "#{shell} can't parse its completion script"
      end
    end
  end

  def test_bash_completes_through_mp
    skip "no bash" unless system("command -v bash >/dev/null 2>&1")

    Dir.mktmpdir do |dir|
      mp_path = File.join(dir, "mp")
      File.write(mp_path, <<~SH)
        #!/bin/sh
        printf '%s\\n' "$@" > #{dir}/args
        echo install; echo instances
      SH
      File.chmod(0o755, mp_path)
      script = mp(@api, "completions", "bash")[1]
      line = "#{script}\nCOMP_WORDS=(mp ins); COMP_CWORD=1; _mp; printf '%s\\n' \"${COMPREPLY[@]}\""
      out = IO.popen({ "PATH" => "#{dir}:#{ENV.fetch('PATH')}" }, ["bash", "-c", line], &:read)

      assert_equal "install\ninstances\n", out
      assert_equal "__complete\n@ins\n", File.read(File.join(dir, "args"))
    end
  end
end

class CliReporterTest < Minitest::Test
  def reporter(ansi:)
    err = FakeTTY.new
    console = MinePractice::CLI::Console.new(input: StringIO.new, out: StringIO.new, err: err, env: {}, ansi: ansi)
    [MinePractice::CLI::Reporter.new(StringIO.new, err, console, MinePractice::CLI::Text.new(:en)), err]
  end

  def progress(reporter, done)
    reporter.progress(stage: "downloading", files_done: done, files_total: 10, bytes_done: done * 1024 * 1024,
                      bytes_total: 10 * 1024 * 1024)
  end

  def test_ansi_rewrites_the_line
    r, err = reporter(ansi: true)
    progress(r, 1)
    r.done

    assert_equal "\r\e[KDownloading: 1/10 files, 1.0/10.0 MB\n", err.string
  end

  def test_plain_console_pads_with_spaces
    r, err = reporter(ansi: false)
    r.progress(stage: "fetching_manifest")
    progress(r, 2)

    refute_includes err.string, "\e"
    assert_equal "\rFetching manifest...\rDownloading: 2/10 files, 2.0/10.0 MB", err.string
  end
end
