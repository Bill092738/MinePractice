# frozen_string_literal: true

require_relative "test_helper"

class Log4jXmlTest < Minitest::Test
  def parse(*lines)
    entries = []
    parser = MinePractice::Log4jXml.new { |e| entries << e }
    lines.each { |l| parser.feed("#{l}\n") }
    parser.flush
    entries
  end

  def test_parses_an_event
    entry = parse(
      '<log4j:Event logger="net.minecraft.client.Minecraft" timestamp="1733220000123" level="INFO" thread="Render thread">',
      "  <log4j:Message><![CDATA[Setting user: Steve]]></log4j:Message>",
      "</log4j:Event>"
    ).first

    assert_equal "Setting user: Steve", entry[:message]
    assert_equal "INFO", entry[:level]
    assert_equal "Render thread", entry[:thread]
    assert_equal Time.at(1_733_220_000.123), entry[:time]
  end

  def test_plain_lines_pass_through
    assert_equal [{ message: "Picked up _JAVA_OPTIONS: -Xss2m" }], parse("Picked up _JAVA_OPTIONS: -Xss2m", "   ")
  end

  def test_split_cdata_and_throwable
    entry = parse(
      '<log4j:Event logger="x" timestamp="0" level="ERROR" thread="main">',
      "<log4j:Message><![CDATA[a]]]]><![CDATA[>b]]></log4j:Message>",
      "<log4j:Throwable><![CDATA[java.lang.RuntimeException: boom]]></log4j:Throwable>",
      "</log4j:Event>"
    ).first

    assert_equal "a]]>b\njava.lang.RuntimeException: boom", entry[:message]
  end

  def test_unescapes_attributes_and_keeps_unfinished_events
    entries = parse('<log4j:Event logger="a&amp;b" timestamp="0" level="WARN" thread="t">',
                    "<log4j:Message><![CDATA[cut off")

    assert_equal 1, entries.size
    assert_match(/cut off/, entries.first[:message])
  end
end

class GameProcessTest < Minitest::Test
  def test_game_gets_the_original_library_path_inside_the_appimage
    assert_equal({}, MinePractice::GameProcess.game_environment({ "LD_LIBRARY_PATH" => "/x" }))
    assert_equal({ "LD_LIBRARY_PATH" => "/host/lib", "MINEPRACTICE_ORIG_LD_LIBRARY_PATH" => nil },
                 MinePractice::GameProcess.game_environment({ "LD_LIBRARY_PATH" => "/app/usr/lib:/host/lib",
                                                               "MINEPRACTICE_ORIG_LD_LIBRARY_PATH" => "/host/lib" }))
    assert_nil MinePractice::GameProcess.game_environment({ "MINEPRACTICE_ORIG_LD_LIBRARY_PATH" => "" })["LD_LIBRARY_PATH"]
  end

  def test_runs_a_process_and_follows_its_log
    Dir.mktmpdir do |dir|
      lines = []
      pid = nil
      script = 'puts "first"; $stdout.flush; sleep 0.3; puts "second"; exit 3'
      status = MinePractice::GameProcess.run([RbConfig.ruby, "-e", script], cwd: File.join(dir, "game"),
                                             log_path: File.join(dir, "logs", "game.log"),
                                             on_start: ->(p) { pid = p }, on_log: ->(e) { lines << e[:message] })

      assert_equal 3, status.exitstatus
      assert_kind_of Integer, pid
      assert_equal %w[first second], lines
      assert_equal "first\nsecond\n", File.read(File.join(dir, "logs", "game.log"))
    end
  end
end
