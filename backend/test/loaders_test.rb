# frozen_string_literal: true

require_relative "test_helper"

# The Fabric and Quilt meta servers, faked with answers saved from the real ones.
class LoadersTest < Minitest::Test
  FABRIC = "https://meta.fabricmc.net/v2"
  QUILT = "https://meta.quiltmc.org/v3"

  def self.responses
    {
      "#{FABRIC}/versions/loader" => fixture_json("loaders/fabric-loader.json"),
      "#{FABRIC}/versions/game" => fixture_json("loaders/fabric-game.json"),
      "#{QUILT}/versions/loader" => fixture_json("loaders/quilt-loader.json"),
      "#{QUILT}/versions/game" => fixture_json("loaders/quilt-game.json"),
      "#{FABRIC}/versions/loader/1.21.4/0.20.1/profile/json" => fixture_json("loaders/fabric-profile-1.21.4.json"),
      "#{QUILT}/versions/loader/1.21.4/0.30.2/profile/json" => fixture_json("loaders/quilt-profile-1.21.4.json"),
      MinePractice::Loaders::NEOFORGE_METADATA_URL => "<metadata><versioning><versions><version>21.4.120-beta</version><version>21.4.121</version><version>26.4.1.7-beta</version><version>21.1.269</version></versions></versioning></metadata>",
      MinePractice::Loaders::FORGE_METADATA_URL => "<metadata><versioning><versions><version>1.21.4-54.1.21</version><version>1.21.4-54.1.22</version><version>1.12.2-14.23.5.2859</version><version>1.12.2-14.23.5.2864</version></versions></versioning></metadata>",
      MinePractice::Loaders::FORGE_PROMOTIONS_URL => { "promos" => { "1.21.4-recommended" => "54.1.22", "1.12.2-recommended" => "14.23.5.2859" } },
      "https://maven.fabricmc.net/net/fabricmc/intermediary/1.21.4/intermediary-1.21.4.jar.sha1" =>
        "de610a8c6216662541bf345ba07ab8d099e1ec25",
      "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar.sha1" =>
        "7c7f9831e9f27b303d5d08decb5f4258a9f03296\n",
    }
  end

  def loaders(responses = self.class.responses, layout: nil)
    http = FakeHttp.new(responses)
    [MinePractice::Loaders.new(http: MinePractice::SourcedHttp.new(http, MinePractice::DownloadSource::MOJANG),
                               layout: layout), http]
  end

  def layout = MinePractice::Paths::Layout.new(root: temp_data_dir)

  def test_lists_both_loaders_for_a_version_they_support
    data = loaders.first.list("1.21.4")
    fabric, forge, neoforge, quilt = data[:loaders]

    assert_equal %w[fabric forge neoforge quilt], data[:loaders].map { |l| l[:type] }
    assert_equal ["Fabric", true, nil, "0.20.1"], fabric.values_at(:name, :available, :reason, :latest)
    assert_equal 12, fabric[:versions].size
    assert_equal ["Forge", true, "54.1.22"], forge.values_at(:name, :available, :latest)
    assert_equal ["NeoForge", true, "21.4.121"], neoforge.values_at(:name, :available, :latest)
    assert_equal ["Quilt", true, "0.30.2"], quilt.values_at(:name, :available, :latest)
    refute data[:cached]
  end

  # Fabric marks only its newest release stable; older ones are releases too.
  def test_fabric_versions_older_than_the_stable_one_are_stable
    fabric = loaders.first.list("1.21.4")[:loaders].first

    assert(fabric[:versions].all?(&:stable))
    entries = [{ "version" => "0.21.0-beta.1", "stable" => false }, { "version" => "0.20.1", "stable" => true },
               { "version" => "0.20.0", "stable" => false }]
    data = loaders(self.class.responses.merge("#{FABRIC}/versions/loader" => entries)).first.list("1.21.4")
    builds = data[:loaders].first[:versions]

    assert_equal [false, true, true], builds.map(&:stable)
    assert_equal "0.20.1", data[:loaders].first[:latest]
  end

  def test_quilt_betas_are_not_latest
    quilt = loaders.first.list("1.21.4")[:loaders].last

    assert_equal "0.31.0-beta.6", quilt[:versions].first.version
    refute quilt[:versions].first.stable
    assert_equal "0.30.2", quilt[:latest]
  end

  def test_no_build_for_a_version
    data = loaders.first.list("26.4.1")
    fabric, forge, neoforge, quilt = data[:loaders]

    assert fabric[:available]
    refute forge[:available]
    assert neoforge[:available]
    refute quilt[:available]
    assert_equal "Quilt has no build for 26.4.1 yet.", quilt[:reason]
    assert_equal "no_build", quilt[:reason_code]
    assert_nil fabric[:reason_code]
    assert_empty quilt[:versions]
    assert_nil quilt[:latest]
    assert_equal %w[fabric neoforge], data[:all].map { |b| b[:type] }.uniq
  end

  def test_all_takes_turns_newest_first
    all = loaders.first.list("1.21.4")[:all]

    assert_equal 28, all.size
    assert_equal [%w[fabric 0.20.1 1], %w[forge 54.1.22 1], %w[neoforge 21.4.121 1], %w[quilt 0.31.0-beta.6 1]],
                 all.first(4).map { |b| [b[:type], b[:version], b[:rank].to_s] }
    assert_equal({ type: "quilt", name: "Quilt", version: "0.30.2", stable: true, rank: 2 }, all[7])
  end

  def test_a_loader_that_runs_out_drops_out
    short = fixture_json("loaders/quilt-loader.json").first(2)
    all = loaders(self.class.responses.merge("#{QUILT}/versions/loader" => short)).first.list("1.21.4")[:all]

    assert_equal %w[fabric forge neoforge quilt fabric forge neoforge quilt], all.first(8).map { |b| b[:type] }
    assert_equal 18, all.size
    assert_equal 12, all.last[:rank]
  end

  def test_saved_lists_are_used_offline
    dirs = layout
    loaders(layout: dirs).first.list("1.21.4")
    data = loaders({}, layout: dirs).first.list("1.16.5")

    assert data[:cached]
    assert_equal [true, false, false, true], data[:loaders].map { |l| l[:available] }
    assert_equal "0.20.1", data[:loaders].first[:latest]
    refute loaders({}, layout: dirs).first.list("1.8.9")[:loaders].first[:available]
  end

  def test_offline_without_saved_lists
    assert_raises(MinePractice::HttpError) { loaders({}).first.list("1.21.4") }
  end

  def test_one_server_down_leaves_the_other
    responses = self.class.responses.reject { |url, _| url.start_with?(QUILT) }
    data = loaders(responses).first.list("1.21.4")
    quilt = data[:loaders].last

    refute quilt[:available]
    assert_match(/Quilt's server can't be reached/, quilt[:reason])
    assert_equal "unreachable", quilt[:reason_code]
    assert_equal %w[fabric forge neoforge], data[:all].map { |b| b[:type] }.uniq
  end

  def test_latest
    assert_equal "0.20.1", loaders.first.latest("fabric", "1.21.4")
    error = assert_raises(MinePractice::InvalidRequestError) { loaders.first.latest("quilt", "26.4.1") }
    assert_equal "no_loader_build", error.code
    assert_raises(MinePractice::InvalidRequestError) { loaders.first.latest("liteloader", "1.21.4") }
  end

  def test_profile_fills_in_missing_checksums
    loader, http = loaders
    profile = loader.profile("fabric", "1.21.4", "0.20.1")
    libs = profile["libraries"].to_h { |l| [l["name"], l["sha1"]] }

    assert_equal "de610a8c6216662541bf345ba07ab8d099e1ec25", libs["net.fabricmc:intermediary:1.21.4"]
    assert_equal "7c7f9831e9f27b303d5d08decb5f4258a9f03296", libs["net.fabricmc:fabric-loader:0.20.1"]
    assert_equal "ada2141c0cc52ee8f5c48cd5fa4ce0e794f22236", libs["org.ow2.asm:asm:9.10.1"]
    assert_equal 2, http.requested.grep(/\.sha1\z/).size
  end

  def test_a_library_without_a_checksum_on_its_maven_stays_without
    responses = self.class.responses.merge(
      "https://maven.fabricmc.net/net/fabricmc/intermediary/1.21.4/intermediary-1.21.4.jar.sha1" => FakeHttp::Reply.new(404)
    )
    profile = loaders(responses).first.profile("fabric", "1.21.4", "0.20.1")

    assert_nil profile["libraries"].find { |l| l["name"].include?("intermediary") }["sha1"]
  end

  def test_quilt_profile
    responses = self.class.responses
    fixture_json("loaders/quilt-profile-1.21.4.json")["libraries"].each do |lib|
      responses["#{lib['url'].chomp('/')}/#{MinePractice::Maven.path(lib['name'])}.sha1"] = "a" * 40
    end
    profile = loaders(responses).first.profile("quilt", "1.21.4", "0.30.2")

    assert_equal "org.quiltmc.loader.impl.launch.knot.KnotClient", profile["mainClass"]
    assert(profile["libraries"].all? { |l| l["sha1"] == "a" * 40 })
  end

  def test_unknown_loader_version
    responses = self.class.responses.merge(
      "#{FABRIC}/versions/loader/1.21.4/0.0.1/profile/json" => FakeHttp::Reply.new(400, "no loader version found for 0.0.1")
    )
    error = assert_raises(MinePractice::InvalidRequestError) { loaders(responses).first.profile("fabric", "1.21.4", "0.0.1") }

    assert_equal "no_loader_build", error.code
    assert_match(/Fabric has no version 0\.0\.1 for Minecraft 1\.21\.4/, error.message)
  end

  def test_profile_for_another_version_is_refused
    url = "#{FABRIC}/versions/loader/1.21.1/0.20.1/profile/json"
    responses = self.class.responses.merge(url => fixture_json("loaders/fabric-profile-1.21.4.json"))
    error = assert_raises(MinePractice::BadResponseError) { loaders(responses).first.profile("fabric", "1.21.1", "0.20.1") }

    assert_match(/is for "1\.21\.4", not 1\.21\.1/, error.message)
  end

  def test_versions_are_escaped_in_urls
    url = "#{FABRIC}/versions/loader/1.21.4/0.3.0%2Bbuild.5/profile/json"
    http = FakeHttp.new(url => FakeHttp::Reply.new(404))
    loader = MinePractice::Loaders.new(http: MinePractice::SourcedHttp.new(http, MinePractice::DownloadSource::MOJANG))

    assert_raises(MinePractice::InvalidRequestError) { loader.profile("fabric", "1.21.4", "0.3.0+build.5") }
    assert_equal [url], http.requested
  end
end
