# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "stringio"
require_relative "../lib/minepractice"

FIXTURES = File.expand_path("fixtures", __dir__)

def fixture_json(name)
  JSON.parse(File.read(File.join(FIXTURES, name)))
end

# Stands in for MinePractice::Http so tests never touch the network.
class FakeHttp
  attr_reader :requested

  def initialize(responses = {})
    @responses = responses
    @requested = []
  end

  def get_json(url)
    @requested << url
    response = @responses.fetch(url) { raise MinePractice::HttpError, "no fake response for #{url}" }
    raise response if response.is_a?(Exception)

    response
  end
end

def fake_api(responses = { MinePractice::VersionManifest::URL => fixture_json("version_manifest_v2.json") })
  MinePractice::Api.new(http: FakeHttp.new(responses), env: { "MINEPRACTICE_HOME" => "/tmp/mp-test" })
end
