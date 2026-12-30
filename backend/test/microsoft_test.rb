# frozen_string_literal: true

require_relative "test_helper"
require_relative "accounts_test"
require_relative "cli_ux_test"

# Microsoft's, Xbox Live's and Minecraft's servers for FakeHttp.
module FakeMicrosoft
  AUTHORITY = MinePractice::Microsoft::Login::AUTHORITY
  XBOX = MinePractice::Microsoft::Minecraft::XBOX_LIVE
  XSTS = MinePractice::Microsoft::Minecraft::XSTS
  MINECRAFT = MinePractice::Microsoft::SERVER
  UUID = "0123456789abcdef0123456789abcdef"
  ID = "00000000-1111-2222-3333-444444444444"

  module_function

  def responses(extra = {})
    {
      "POST #{AUTHORITY}/devicecode" => { "device_code" => "dev-1", "user_code" => "ABCD1234", "expires_in" => 30, "interval" => 1,
                                          "verification_uri" => "https://www.microsoft.com/link", "message" => "..." },
      "POST #{AUTHORITY}/token" => { "access_token" => "ms-1", "refresh_token" => "refresh-1", "expires_in" => 3600 },
      "POST #{XBOX}" => { "Token" => "xbl-1", "DisplayClaims" => { "xui" => [{ "uhs" => "hash" }] } },
      "POST #{XSTS}" => { "Token" => "xsts-1", "DisplayClaims" => { "xui" => [{ "uhs" => "hash" }] } },
      "POST #{MINECRAFT}/authentication/login_with_xbox" => { "access_token" => "mc-1", "expires_in" => 86_400 },
      "#{MINECRAFT}/minecraft/profile" => { "id" => UUID, "name" => "Steve", "skins" => [] },
    }.merge(extra)
  end
end

class MicrosoftTest < Minitest::Test
  include CliRunner
  F = FakeMicrosoft

  def setup
    @dir = temp_data_dir
    @runner = InstallerTest::FakeRunner.new
  end

  # String keys in the call are +more+ responses.
  def api(extra = {}, client_id: F::ID, **more)
    responses = InstallerTest.new("x").responses.merge(F.responses(extra.merge(more)))
    @http = FakeHttp.new(responses)
    env = { "MINEPRACTICE_HOME" => @dir }
    env["MINEPRACTICE_MICROSOFT_CLIENT_ID"] = client_id if client_id
    MinePractice::Api.new(http: @http, env: env, platform: LINUX, downloader: make_downloader(@http), game_runner: @runner,
                          helper: FakeHelper.helper("ok"), sleeper: ->(_) {})
  end

  def sign_in(a = api, context = InstallerTest::Recorder.new) = a.call("accounts.login_microsoft", { "login" => "l1" }, context)[:account]
  def file = File.join(@dir, "accounts.json")
  def saved = JSON.parse(File.read(file))["accounts"].first
  def refused(status, body = {}) = FakeHttp::Reply.new(status, body)

  def change_saved(**values)
    data = JSON.parse(File.read(file))
    data["accounts"].first.merge!(values.transform_keys(&:to_s))
    File.write(file, JSON.generate(data))
  end

  def test_isnt_offered_until_there_is_a_client_id
    skip "there is a client id now: test that it is offered" if MinePractice::Microsoft::CLIENT_ID
    a = api(client_id: nil)
    feature = a.call("features.list")[:features].find { |f| f[:id] == "microsoft_accounts" }
    refute feature[:available]
    assert_match(/isn't registered with Microsoft yet/, feature[:reason])
    assert_equal "unsupported", assert_raises(MinePractice::UnsupportedError) { sign_in(a) }.code
    assert_empty @http.requested
    assert api.call("features.list")[:features].find { |f| f[:id] == "microsoft_accounts" }[:available]
  end

  def test_the_whole_way_from_a_code_to_a_player
    polls = 0
    pending = lambda do |_|
      polls += 1
      polls < 3 ? refused(400, { "error" => %w[slow_down authorization_pending][polls - 1] }) : { "access_token" => "ms-1", "refresh_token" => "refresh-1" }
    end
    recorder = InstallerTest::Recorder.new
    account = sign_in(api("POST #{F::AUTHORITY}/token" => pending), recorder)

    name, code = recorder.events.first
    assert_equal ["device_code", "ABCD1234", "https://www.microsoft.com/link"], [name, code[:user_code], code[:verification_uri]]
    assert_equal ["Steve", F::UUID, "Microsoft", "microsoft", true], account.values_at(:name, :uuid, :server_name, :method, :selected)
    refute account.keys.any? { |k| k.to_s.include?("token") }
    assert_equal ["mc-1", "refresh-1", nil, F::ID], saved.values_at("access_token", "refresh_token", "client_token", "client_id")

    bodies = @http.sent.to_h { |_, url, body, _| [url, body] }
    assert_equal({ client_id: F::ID, scope: "XboxLive.signin offline_access" }, bodies["#{F::AUTHORITY}/devicecode"])
    assert_equal "d=ms-1", bodies[F::XBOX]["Properties"]["RpsTicket"]
    assert_equal [["xbl-1"], "rp://api.minecraftservices.com/"], [bodies[F::XSTS]["Properties"]["UserTokens"], bodies[F::XSTS]["RelyingParty"]]
    assert_equal({ "identityToken" => "XBL3.0 x=hash;xsts-1" }, bodies["#{F::MINECRAFT}/authentication/login_with_xbox"])
    assert_equal({ "Authorization" => "Bearer mc-1" }, @http.sent.last[3])
  end

  def test_says_why_an_account_cant_play
    {
      { "POST #{F::AUTHORITY}/devicecode" => refused(400, { "error" => "unauthorized_client", "error_description" => "AADSTS700038: not valid. Trace ID: x" }) } => /Microsoft refused: AADSTS700038: not valid\.$/,
      { "POST #{F::AUTHORITY}/token" => refused(400, { "error" => "authorization_declined" }) } => /didn't allow/,
      { "POST #{F::AUTHORITY}/token" => refused(400, { "error" => "expired_token" }) } => /code expired/,
      { "POST #{F::XBOX}" => refused(401, "") } => /Xbox Live refused the sign-in$/,
      { "POST #{F::XSTS}" => refused(401, { "XErr" => 2_148_916_233 }) } => /no Xbox profile/,
      { "POST #{F::XSTS}" => refused(401, { "XErr" => 2_148_916_238 }) } => /child's account/,
      { "POST #{F::XSTS}" => refused(401, { "XErr" => 7 }) } => /refused the sign-in \(7\)/,
      { "POST #{F::MINECRAFT}/authentication/login_with_xbox" => refused(403, { "errorMessage" => "Invalid app registration" }) } => /Mojang hasn't allowed MinePractice/,
      { "#{F::MINECRAFT}/minecraft/profile" => refused(404, { "error" => "NOT_FOUND" }) } => /doesn't own Minecraft/,
    }.each do |extra, message|
      error = assert_raises(MinePractice::AuthError) { sign_in(api(extra)) }
      assert_match message, error.message
      refute File.exist?(file), "nothing is saved"
    end
  end

  def test_answers_that_make_no_sense
    [{ "POST #{F::XBOX}" => { "Token" => "x" } }, { "POST #{F::XSTS}" => [] }, { "POST #{F::AUTHORITY}/devicecode" => "<html>" },
     { "POST #{F::MINECRAFT}/authentication/login_with_xbox" => {} }, { "#{F::MINECRAFT}/minecraft/profile" => { "id" => "../x", "name" => "a" } }].each do |extra|
      assert_raises(MinePractice::BadResponseError) { sign_in(api(extra)) }
    end
    assert_raises(MinePractice::HttpError) { sign_in(api("POST #{F::XBOX}" => refused(503))) }
  end

  def play(a)
    a.call("instances.create", { "version" => "test-1" }) if a.call("instances.list")[:instances].empty?
    a.call("game.launch", { "instance" => "test-1" })
    @runner.argv
  end

  def test_plays_without_authlib_injector
    a = api
    sign_in(a)
    argv = play(a)
    refute(argv.any? { |x| x.start_with?("-javaagent:") })
    assert_equal "Steve", argv[argv.index("--username") + 1]
    assert_equal 1, @http.requested.count("POST #{F::XBOX}"), "a token that still works isn't replaced"
    assert_equal "msa", MinePractice::MicrosoftAccount.for(MinePractice::Accounts.new(file).all.first).user_type
  end

  def test_an_old_token_is_replaced_and_the_new_name_kept
    sign_in
    change_saved(expires_at: Time.now.to_i - 5)
    renew = lambda do |body|
      assert_equal %w[refresh_token refresh-1], body.values_at(:grant_type, :refresh_token)
      { "access_token" => "ms-2", "refresh_token" => "refresh-2" }
    end
    argv = play(api("POST #{F::AUTHORITY}/token" => renew, "POST #{F::MINECRAFT}/authentication/login_with_xbox" => { "access_token" => "mc-2" },
                    "#{F::MINECRAFT}/minecraft/profile" => { "id" => F::UUID, "name" => "NewName" }))
    assert_equal "NewName", argv[argv.index("--username") + 1]
    assert_equal %w[mc-2 refresh-2 NewName], saved.values_at("access_token", "refresh_token", "profile_name")
  end

  def test_an_expired_sign_in_and_no_connection
    sign_in
    change_saved(expires_at: 1)
    play(api("POST #{F::AUTHORITY}/token" => MinePractice::HttpError.new("offline")))
    assert_equal "mc-1", saved["access_token"]
    error = assert_raises(MinePractice::AccountExpiredError) { play(api("POST #{F::AUTHORITY}/token" => refused(400, { "error" => "invalid_grant" }))) }
    assert_match(/sign in again/, error.message)
  end

  def test_the_face_comes_from_mojang_over_https
    account = sign_in
    profile = lambda do |url|
      { "properties" => [{ "name" => "textures", "value" => [JSON.generate({ "textures" => { "SKIN" => { "url" => url } } })].pack("m0") }] }
    end
    session = "https://sessionserver.mojang.com/session/minecraft/profile/#{F::UUID}"
    a = api(session => profile.call("http://textures.minecraft.net/texture/abc"), "https://textures.minecraft.net/texture/abc" => "a skin")
    assert a.call("accounts.avatar", { "id" => account[:id] })[:path]
    a = api(session => profile.call("http://evil.example/texture/abc"))
    assert_raises(MinePractice::BadResponseError) { a.call("accounts.avatar", { "id" => account[:id] }) }
    assert_nil api(session => refused(204, "")).call("accounts.avatar", { "id" => account[:id] })[:path]
  end

  def test_removing_the_account_asks_no_server
    a = api
    account = sign_in(a)
    sent = @http.sent.size
    assert_empty a.call("accounts.remove", { "id" => account[:id] })[:accounts]
    assert_equal sent, @http.sent.size
  end

  def test_on_the_command_line
    status, out, err = mp(api, "accounts", "add", "microsoft")
    assert_equal 0, status
    assert_match(/Signed in as Steve on Microsoft/, out)
    assert_match(%r{https://www\.microsoft\.com/link\nand enter the code ABCD1234}, err)
    skip if MinePractice::Microsoft::CLIENT_ID
    status, _, err = mp(api(client_id: nil), "accounts", "add", "microsoft")
    assert_equal 1, status
    assert_match(/isn't registered with Microsoft yet/, err)
  end
end
