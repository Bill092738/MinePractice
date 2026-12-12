# frozen_string_literal: true

require_relative "test_helper"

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
end
