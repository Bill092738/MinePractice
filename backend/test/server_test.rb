# frozen_string_literal: true

require_relative "test_helper"
require_relative "installer_test"

class ServerTest < Minitest::Test
  # Runs the server over the given request lines and returns every message it wrote.
  def serve(*lines, api: fake_api)
    output = StringIO.new
    log = StringIO.new
    MinePractice::Server.new(api: api, input: StringIO.new(lines.join("\n")), output: output, log: log).run
    output.string.lines.map { |l| JSON.parse(l) }
  end

  def test_announces_ready_first
    ready = serve.first

    assert_equal "ready", ready["event"]
    assert_equal MinePractice::PROTOCOL_VERSION, ready["data"]["protocol"]
    assert_equal MinePractice::PROTOCOL_MINOR, ready["data"]["protocol_minor"]
  end

  def test_hello_says_which_versions_and_methods_it_serves
    result = serve('{"id": 1, "method": "hello", "params": {"protocol": 2, "protocol_minor": 9}}')
             .find { |m| m.key?("result") }["result"]

    assert_equal [2, 3, 2], result.values_at("protocol", "protocol_minor", "protocol_oldest")
    assert_equal MinePractice::Api::METHODS.keys, result["methods"]
    assert_includes result["methods"], "instances.prepare_mods"
    assert_includes result["methods"], "instances.prepare_shaders"
    assert_includes result["methods"], "shaders.list"
  end

  def test_hello_refuses_a_version_that_isnt_a_number
    error = serve('{"id": 1, "method": "hello", "params": {"protocol": "2.1"}}').find { |m| m.key?("error") }["error"]

    assert_equal "invalid_request", error["code"]
  end

  def test_answers_with_the_request_id
    messages = serve('{"id": 7, "method": "hello"}')
    response = messages.find { |m| m["id"] == 7 && m.key?("result") }

    assert_equal "minepractice", response["result"]["name"]
  end

  def test_sends_progress_then_result
    messages = serve('{"id": 1, "method": "versions.list", "params": {"type": "release"}}')
    for_request = messages.select { |m| m["id"] == 1 }

    assert_equal "progress", for_request.first["event"]
    assert_equal %w[1.21.4 1.8.9], for_request.last["result"]["versions"].map { |v| v["id"] }
  end

  def test_unknown_method
    error = serve('{"id": 2, "method": "nope"}').find { |m| m["id"] == 2 }["error"]

    assert_equal "unknown_method", error["code"]
  end

  def test_invalid_json
    error = serve("{not json").find { |m| m.key?("error") }

    assert_nil error["id"]
    assert_equal "parse_error", error["error"]["code"]
  end

  def test_missing_id
    error = serve('{"method": "hello"}').find { |m| m.key?("error") }["error"]

    assert_equal "invalid_request", error["code"]
  end

  def test_http_failure_becomes_error_response
    api = fake_api({ MinePractice::VersionManifest::URL => MinePractice::HttpError.new("offline") })
    error = serve('{"id": 3, "method": "versions.list"}', api: api).find { |m| m["id"] == 3 && m["error"] }

    assert_equal({ "code" => "http_error", "message" => "offline" }, error["error"])
  end

  def test_handles_several_requests
    messages = serve('{"id": 1, "method": "hello"}', "", '{"id": 2, "method": "paths"}')
    ids = messages.select { |m| m.key?("result") }.map { |m| m["id"] }.sort

    assert_equal [1, 2], ids
  end

  def test_loader_and_folder_methods_message_shapes
    responses = LoaderInstallTest.new("x").responses
    http = FakeHttp.new(responses)
    dir = temp_data_dir
    api = MinePractice::Api.new(http: http, env: { "MINEPRACTICE_HOME" => dir }, platform: LINUX,
                                downloader: make_downloader(http), folder_opener: ->(_) {})
    api.call("instances.create", { "name" => "M", "version" => "1.21.4" })
    messages = serve('{"id": 1, "method": "loaders.list", "params": {"minecraft": "1.21.4"}}',
                     '{"id": 2, "method": "instances.folder_plan", "params": {"id": "m", "folder": "own"}}',
                     '{"id": 3, "method": "operations.cancel", "params": {"operation": "nope"}}',
                     '{"id": 4, "method": "instances.open_folder", "params": {"id": "m", "folder": "mods"}}',
                     api: api)
    # Alone: requests run at the same time, and this one changes the instance's folder.
    messages += serve('{"id": 5, "method": "instances.prepare_mods", "params": {"id": "m", "loader": "fabric", "operation": "p"}}',
                      api: api)
    result = ->(id) { messages.find { |m| m["id"] == id && m.key?("result") }&.fetch("result") }

    assert_equal %w[minecraft loaders all cached], result.(1).keys
    assert_equal %w[type name available reason reason_code latest versions], result.(1)["loaders"].first.keys
    assert_equal %w[type name version stable rank], result.(1)["all"].first.keys
    assert_equal({ "worlds" => [], "bytes" => 0, "files" => 0, "large" => false, "mods_left_behind" => 0 }, result.(2))
    assert_equal({ "cancelled" => false }, result.(3))
    assert_equal File.join(dir, "game", "mods"), result.(4)["path"]
    assert_equal %w[instance backups renamed], result.(5).keys
    assert_equal({ "type" => "fabric", "version" => "0.20.1", "name" => "Fabric 0.20.1" }, result.(5)["instance"]["loader"])
    assert(messages.any? { |m| m["id"] == 5 && m["event"] == "progress" && m["data"]["stage"] == "loader" })
  end
end
