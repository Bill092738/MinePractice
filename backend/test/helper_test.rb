# frozen_string_literal: true

require_relative "test_helper"
require "socket"

# Writes the bytes of a servers.dat (uncompressed NBT), as the game saves it.
module ServersDat
  module_function

  def build(entries)
    out = +"".b
    out << [10].pack("C") << str("") # root compound, empty name
    out << [9].pack("C") << str("servers") << [10, entries.size].pack("Cl>")
    entries.each do |entry|
      entry.each do |key, value|
        if value.is_a?(Integer)
          out << [1].pack("C") << str(key) << [value].pack("c")
        else
          out << [8].pack("C") << str(key) << str(value)
        end
      end
      out << "\x00".b
    end
    out << "\x00".b
  end

  # Java's modified UTF-8 is plain UTF-8 for these test names (no NUL, no emoji).
  def str(text)
    bytes = text.encode("UTF-8").b
    [bytes.bytesize].pack("n") + bytes
  end
end

# Plays a Minecraft server for one status request (handshake, status, ping).
class FakeMinecraftServer
  def initialize(status)
    @server = TCPServer.new("127.0.0.1", 0)
    @thread = Thread.new { serve(JSON.generate(status)) }
  end

  def port = @server.addr[1]

  def stop
    @thread.join(5)
    @server.close
  end

  private

  def serve(json)
    client = @server.accept
    2.times { read_packet(client) } # handshake, status request
    client.write(packet(0x00, varint(json.bytesize) + json.b))
    ping = read_packet(client)
    client.write(packet(0x01, ping[1..])) if ping
  ensure
    client&.close
  end

  def read_packet(io)
    length = read_varint(io) or return nil
    io.read(length)
  end

  def read_varint(io)
    value = 0
    5.times do |i|
      byte = io.read(1) or return nil
      value |= (byte.ord & 0x7F) << (7 * i)
      return value if byte.ord < 0x80
    end
  end

  def varint(value)
    out = +"".b
    loop do
      byte = value & 0x7F
      value >>= 7
      out << (value.zero? ? byte : byte | 0x80).chr
      return out if value.zero?
    end
  end

  def packet(id, payload)
    body = varint(id) + payload
    varint(body.bytesize) + body
  end
end

# A stand-in for mp-helper: a Ruby script that behaves as its first argument says.
module FakeHelper
  SCRIPT = <<~RUBY
    require "json"
    mode = ARGV[0]
    version = mode == "old" ? "0.0.1" : ARGV[1]
    exit 0 if mode == "silent"
    puts JSON.generate(event: "ready", data: { name: "mp-helper", version: version })
    $stdout.flush
    request = JSON.parse($stdin.gets)
    case mode
    when "crash" then warn "something broke"; exit 3
    when "hang" then sleep 30
    when "error" then puts JSON.generate(id: request["id"], error: { code: "server_unreachable", message: "nope" })
    when "status"
      puts JSON.generate(id: request["id"], result: { host: "mc.example.com", port: 25565, version: "1.21.4",
                                                      players: { online: 1, max: 20 }, motd: "Hi\nthere", latency_ms: 5 })
    when "servers"
      puts JSON.generate(id: request["id"], result: { servers: [{ name: request["method"], address: request["params"]["path"] }] })
    when "skin" # a "picture" that says what it was made from
      params = request["params"]
      puts JSON.generate(id: request["id"], result: { png: ["face of " + File.binread(params["path"])].pack("m0"),
                                                      width: params["size"], height: params["size"] })
    when "echo" # the params as raw UTF-8, whatever the locale
      $stdout.binmode
      $stdout.write(JSON.generate(id: request["id"], result: request["params"]) + "\n")
    else puts JSON.generate(id: request["id"], result: { "method" => request["method"], "params" => request["params"] })
    end
  RUBY

  def self.command(mode)
    @path ||= begin
      dir = Dir.mktmpdir("mp-fake-helper")
      Minitest.after_run { FileUtils.rm_rf(dir) }
      File.join(dir, "fake_helper.rb").tap { |path| File.write(path, SCRIPT) }
    end
    [Gem.ruby, @path, mode, MinePractice::VERSION]
  end

  def self.helper(mode, grace: 5) = MinePractice::Helper.new(command: command(mode), grace: grace)
end

class HelperTest < Minitest::Test
  def test_call_returns_the_result
    result = FakeHelper.helper("ok").call("server.ping", { address: "x" })

    assert_equal({ "method" => "server.ping", "params" => { "address" => "x" } }, result)
  end

  def test_status_when_it_works
    assert_equal({ available: true, version: MinePractice::VERSION, reason: nil }, FakeHelper.helper("ok").status)
  end

  def test_another_version_is_unavailable
    status = FakeHelper.helper("old").status

    refute status[:available]
    assert_match(/version "0.0.1", but the backend is #{Regexp.escape(MinePractice::VERSION)}/, status[:reason])
  end

  def test_missing_helper_is_unavailable
    helper = MinePractice::Helper.new(command: ["/nonexistent/mp-helper"])

    error = assert_raises(MinePractice::HelperUnavailableError) { helper.call("hello") }
    assert_equal "helper_unavailable", error.code
    refute helper.status[:available]
  end

  def test_a_missing_override_is_unavailable
    Dir.mktmpdir do |dir|
      helper = MinePractice::Helper.new(env: { "MINEPRACTICE_HELPER" => File.join(dir, "mp-helper") })

      assert_match(/could not be started/, helper.status[:reason])
    end
  end

  def test_locate_looks_next_to_the_backend_then_in_the_source_tree
    Dir.mktmpdir do |root|
      backend = File.join(root, "backend")
      packaged = File.join(backend, "helper", MinePractice::Helper::NAME)
      built = File.join(root, "helpers", "d", "bin", MinePractice::Helper::NAME)
      assert_nil MinePractice::Helper.locate({}, backend: backend)

      [built, packaged].each { |path| FileUtils.mkdir_p(File.dirname(path)) && File.write(path, "") }
      assert_equal [packaged], MinePractice::Helper.locate({}, backend: backend)
      File.delete(packaged)
      assert_equal [File.expand_path(built)], MinePractice::Helper.locate({}, backend: backend)
    end
  end

  def test_helper_that_says_nothing_is_unavailable
    error = assert_raises(MinePractice::HelperUnavailableError) { FakeHelper.helper("silent").call("hello") }

    assert_match(/did not start \(it exited with code 0\)/, error.message)
  end

  def test_errors_keep_the_helpers_code
    error = assert_raises(MinePractice::HelperError) { FakeHelper.helper("error").call("server.ping") }

    assert_equal "server_unreachable", error.code
    assert_equal "nope", error.message
  end

  def test_a_crash_loses_only_that_request
    error = assert_raises(MinePractice::HelperError) { FakeHelper.helper("crash").call("server.ping") }

    assert_equal "internal_error", error.code
    assert_match(/exited without answering \(it exited with code 3: something broke\)/, error.message)
  end

  def test_a_hanging_helper_is_killed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    error = assert_raises(MinePractice::HelperError) do
      FakeHelper.helper("hang", grace: 0).call("server.ping", {}, timeout: 0.5)
    end

    assert_match(/took longer than 0.5 seconds/, error.message)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
  end

  # The pipes carry UTF-8 whatever the locale: under LANG=C (Encoding
  # US-ASCII) or a Windows code page, a Chinese server name used to fail.
  def test_utf8_whatever_the_locale
    verbose, $VERBOSE = $VERBOSE, nil
    external = Encoding.default_external
    Encoding.default_external = Encoding::US_ASCII
    result = FakeHelper.helper("echo").call("servers.read", { path: "/tmp/我的世界/servers.dat" })

    assert_equal({ "path" => "/tmp/我的世界/servers.dat" }, result)
  ensure
    Encoding.default_external = external
    $VERBOSE = verbose
  end

  def test_locate_prefers_the_environment
    assert_equal ["/opt/mp-helper"], MinePractice::Helper.locate({ "MINEPRACTICE_HELPER" => "/opt/mp-helper" })
  end
end

class HelperApiTest < Minitest::Test
  def api(mode, dir: temp_data_dir)
    MinePractice::Api.new(http: FakeHttp.new({ MinePractice::VersionManifest::URL => fixture_json("version_manifest_v2.json") }),
                          env: { "MINEPRACTICE_HOME" => dir }, helper: FakeHelper.helper(mode))
  end

  def test_features_list
    assert_equal({ features: [{ id: "server_status", available: true, reason: nil },
                              { id: "skin_avatars", available: true, reason: nil }] },
                 api("ok").call("features.list").transform_values { |list| list.first(2) }) # microsoft_test.rb has the third

    feature = api("old").call("features.list")[:features].first
    refute feature[:available]
    assert_match(/version/, feature[:reason])
  end

  def test_servers_list_without_a_servers_dat
    api = api("crash") # never started: there is nothing to read
    api.call("instances.create", { "version" => "1.21.4" })
    result = api.call("servers.list", { "instance" => "1.21.4" })

    assert_equal [], result[:servers]
    assert_equal "1.21.4", result[:instance]
    assert result[:file].end_with?(File.join("game", "servers.dat"))
  end

  def test_servers_list_reads_the_instances_game_folder
    api = api("servers")
    api.call("instances.create", { "version" => "1.21.4" })
    api.call("instances.update", { "id" => "1.21.4", "folder" => "own" })
    file = File.join(api.call("instances.list")[:instances].first[:game_dir], "servers.dat")
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, "x")

    # This fake helper answers with the method and path it was asked for.
    result = api.call("servers.list", { "instance" => "1.21.4" })
    assert_equal [{ "name" => "servers.read", "address" => file }], result[:servers]
    assert_equal file, result[:file]
  end

  def test_server_ping_passes_the_address_on
    result = api("ok").call("server.ping", { "address" => "mc.example.com", "timeout_ms" => 1000 })

    assert_equal "server.ping", result["method"]
    assert_equal({ "address" => "mc.example.com", "timeout_ms" => 1000 }, result["params"])
    assert_equal "mc.example.com", result["address"]
  end

  def test_server_ping_needs_an_address
    error = assert_raises(MinePractice::InvalidRequestError) { api("ok").call("server.ping", {}) }

    assert_match(/address/, error.message)
  end

  def test_unavailable_helper_through_the_server
    output = StringIO.new
    MinePractice::Server.new(api: api("old"), input: StringIO.new('{"id": 1, "method": "server.ping", "params": {"address": "x"}}'),
                             output: output, log: StringIO.new).run
    error = output.string.lines.map { |l| JSON.parse(l) }.find { |m| m["id"] == 1 }["error"]

    assert_equal "helper_unavailable", error["code"]
  end
end

class HelperCliTest < Minitest::Test
  def run_cli(mode, *argv)
    out = StringIO.new
    err = StringIO.new
    api = MinePractice::Api.new(http: FakeHttp.new({ MinePractice::VersionManifest::URL => fixture_json("version_manifest_v2.json") }),
                                env: { "MINEPRACTICE_HOME" => temp_data_dir }, helper: FakeHelper.helper(mode))
    api.call("instances.create", { "version" => "1.21.4" })
    status = MinePractice::CLI.new(api: api, out: out, err: err, input: StringIO.new, env: {}).run(argv)
    [status, out.string, err.string]
  end

  def test_ping
    status, out, = run_cli("status", "ping", "mc.example.com")

    assert_equal 0, status
    assert_equal "mc.example.com:25565\n1/20 players, 1.21.4, 5 ms\nHi\nthere\n", out
  end

  def test_ping_failure
    status, _, err = run_cli("error", "ping", "mc.example.com")

    assert_equal 1, status
    assert_equal "mp: nope\n", err
  end

  def test_servers_without_a_list
    status, out, = run_cli("status", "servers", "1.21.4")

    assert_equal 0, status
    assert_match(/No servers in .*servers\.dat yet/, out)
  end

  def test_servers_needs_an_instance
    assert_equal 2, run_cli("status", "servers").first
  end
end

# The real mp-helper, if it has been built (`dub build` in helpers/d). CI
# sets MINEPRACTICE_REQUIRE_HELPER=1 so these can't be skipped there.
class RealHelperTest < Minitest::Test
  def setup
    @command = MinePractice::Helper.locate
    return if @command

    flunk "mp-helper not found, but MINEPRACTICE_REQUIRE_HELPER is set" if ENV["MINEPRACTICE_REQUIRE_HELPER"] == "1"
    skip "mp-helper isn't built (cd helpers/d && dub build)"
  end

  def helper = MinePractice::Helper.new(command: @command)

  def test_status
    assert_equal({ available: true, version: MinePractice::VERSION, reason: nil }, helper.status)
  end

  def test_reads_a_servers_dat
    Dir.mktmpdir do |dir|
      path = File.join(dir, "servers.dat")
      File.binwrite(path, ServersDat.build([
        { "ip" => "mc.example.com", "name" => "我的服务器", "acceptTextures" => 1 },
        { "ip" => "hidden.example.com", "name" => "Hidden", "hidden" => 1 },
        { "ip" => "10.0.0.2:25570", "name" => "LAN" },
      ]))

      assert_equal [{ "name" => "我的服务器", "address" => "mc.example.com" }, { "name" => "LAN", "address" => "10.0.0.2:25570" }],
                   helper.call("servers.read", { path: path })["servers"]
    end
  end

  def test_damaged_servers_dat
    Dir.mktmpdir do |dir|
      path = File.join(dir, "servers.dat")
      File.binwrite(path, ServersDat.build([{ "ip" => "a", "name" => "b" }])[0, 15])

      error = assert_raises(MinePractice::HelperError) { helper.call("servers.read", { path: path }) }
      assert_equal "bad_file", error.code
    end
  end

  def test_pings_a_server
    server = FakeMinecraftServer.new(version: { name: "1.21.4", protocol: 769 }, players: { max: 20, online: 3 },
                                     description: { text: "§6Hello", extra: [" world"] })
    status = helper.call("server.ping", { address: "127.0.0.1:#{server.port}" })
    server.stop

    assert_equal "1.21.4", status["version"]
    assert_equal({ "online" => 3, "max" => 20 }, status["players"])
    assert_equal "Hello world", status["motd"]
    assert_kind_of Integer, status["latency_ms"]
  end

  def test_draws_the_face_of_a_skin
    Dir.mktmpdir do |dir|
      path = File.join(dir, "skin.png")
      File.binwrite(path, TestPng.rgba(64, 64) { |x, y| x.between?(8, 15) && y.between?(8, 15) ? [200, 10, 10, 255] : [0, 0, 0, 0] })
      png = helper.call("skin.head", { path: path, size: 96 })["png"].unpack1("m0")

      assert png.start_with?("\x89PNG\r\n\x1A\n".b)
      assert_equal [96, 96], png.byteslice(16, 8).unpack("NN") # IHDR width and height
    end
  end

  def test_refuses_what_isnt_a_skin
    Dir.mktmpdir do |dir|
      path = File.join(dir, "skin.png")
      File.binwrite(path, "not a png")

      error = assert_raises(MinePractice::HelperError) { helper.call("skin.head", { path: path }) }
      assert_equal "bad_file", error.code
    end
  end

  def test_unreachable_server
    port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
    error = assert_raises(MinePractice::HelperError) { helper.call("server.ping", { address: "127.0.0.1:#{port}" }) }

    assert_equal "server_unreachable", error.code
  end
end
