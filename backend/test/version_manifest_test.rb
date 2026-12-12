# frozen_string_literal: true

require_relative "test_helper"

class VersionManifestTest < Minitest::Test
  def manifest
    MinePractice::VersionManifest.parse(fixture_json("version_manifest_v2.json"))
  end

  def test_parses_latest_versions
    assert_equal "1.21.4", manifest.latest_release
    assert_equal "25w02a", manifest.latest_snapshot
  end

  def test_sorts_newest_first
    assert_equal %w[25w02a 1.21.4 1.8.9 b1.7.3], manifest.versions.map(&:id)
  end

  def test_filters_by_type
    assert_equal %w[1.21.4 1.8.9], manifest.of_type("release").map(&:id)
    assert_equal 4, manifest.of_type(nil).size
  end

  def test_rejects_unknown_type
    assert_raises(MinePractice::InvalidRequestError) { manifest.of_type("bogus") }
  end

  def test_find
    version = manifest.find("1.8.9")

    assert_equal "release", version.type
    assert_equal Time.utc(2015, 12, 3, 9, 24, 39), version.release_time
    assert_nil manifest.find("0.0.0")
  end

  def test_to_h_is_json_friendly
    data = manifest.to_h(type: "release")

    assert_equal({ release: "1.21.4", snapshot: "25w02a" }, data[:latest])
    assert_equal "2024-12-03T10:12:57Z", data[:versions].first[:release_time]
  end

  def test_bad_format_raises_bad_response
    assert_raises(MinePractice::BadResponseError) { MinePractice::VersionManifest.parse({ "versions" => [] }) }
    assert_raises(MinePractice::BadResponseError) { MinePractice::VersionManifest.parse([]) }
  end

  def test_fetch_uses_mojang_url
    http = FakeHttp.new(MinePractice::VersionManifest::URL => fixture_json("version_manifest_v2.json"))
    MinePractice::VersionManifest.fetch(http: http)

    assert_equal [MinePractice::VersionManifest::URL], http.requested
  end
end
