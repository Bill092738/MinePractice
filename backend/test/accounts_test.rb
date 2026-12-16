# frozen_string_literal: true

require_relative "test_helper"
require_relative "helper_test"
require_relative "installer_test"

# A skin server for FakeHttp: an Yggdrasil API at https://skins.example/api,
# with one user who has the players given.
module FakeSkinServer
  API = "https://skins.example/api"
  OPENID = "https://auth.skins.example/.well-known/openid-configuration"
  ISSUER = "https://auth.skins.example"
  STEVE = { "id" => "0123456789abcdef0123456789abcdef", "name" => "Steve" }
  ALEX = { "id" => "fedcba9876543210fedcba9876543210", "name" => "Alex" }

  module_function

  def metadata(connect: false)
    meta = { "serverName" => "Example Skins", "links" => { "register" => "https://skins.example/register" } }
    meta["feature.openid_configuration_url"] = OPENID if connect
    { "meta" => meta, "skinDomains" => ["skins.example", ".cdn.example"], "signaturePublickey" => "KEY" }
  end

  # Responses for a user "steve@example.com" with password "secret".
  def responses(profiles: [STEVE], connect: false)
    {
      API => metadata(connect: connect),
      "POST #{API}/authserver/authenticate" => lambda do |body|
        next FakeHttp::Reply.new(403, { "error" => "ForbiddenOperationException", "errorMessage" => "Wrong password." }) unless body[:password] == "secret"

        answer = { "accessToken" => "token-1", "clientToken" => body[:clientToken], "availableProfiles" => profiles }
        answer["selectedProfile"] = profiles.first if profiles.size == 1
        answer
      end,
      "POST #{API}/authserver/refresh" => lambda do |body|
        profile = body[:selectedProfile] || STEVE
        { "accessToken" => "token-2", "clientToken" => body[:clientToken], "selectedProfile" => profile }
      end,
      "POST #{API}/authserver/validate" => FakeHttp::Reply.new(204),
      "POST #{API}/authserver/invalidate" => FakeHttp::Reply.new(204),
    }
  end

  # An ID token (unsigned: the backend doesn't check signatures) for +profile+.
  def id_token(profile, issuer: ISSUER, audience: "mp-client", exp: Time.now.to_i + 3600)
    payload = { "iss" => issuer, "aud" => audience, "exp" => exp, "selectedProfile" => profile }
    ["{}", JSON.generate(payload), "sig"].map { |part| [part].pack("m0").tr("+/", "-_").delete("=") }.join(".")
  end

  # +minecraft_token+: the server makes Minecraft tokens from OAuth tokens, as LittleSkin does.
  def connect_responses(shared_client_id: "mp-client", token: nil, minecraft_token: false)
    scopes = %w[openid offline_access Yggdrasil.PlayerProfiles.Select Yggdrasil.Server.Join]
    scopes << "Yggdrasil.MinecraftToken.Create" if minecraft_token
    {
      OPENID => { "issuer" => ISSUER, "device_authorization_endpoint" => "#{ISSUER}/device",
                  "token_endpoint" => "#{ISSUER}/token", "shared_client_id" => shared_client_id,
                  "scopes_supported" => scopes }.compact,
      "POST #{ISSUER}/device" => { "device_code" => "dev-1", "user_code" => "ABCD-1234",
                                   "verification_uri" => "#{ISSUER}/link", "expires_in" => 30, "interval" => 1 },
      "POST #{ISSUER}/token" => token,
    }.compact
  end
end

class YggdrasilServerTest < Minitest::Test
  def test_finds_the_api_through_its_location_header
    http = FakeHttp.new({ "https://skins.example" => FakeHttp::Reply.new(200, "<html>", { "x-authlib-injector-api-location" => "/api" }),
                          FakeSkinServer::API => FakeSkinServer.metadata })
    server = MinePractice::Yggdrasil::Server.resolve(http, "skins.example")

    assert_equal FakeSkinServer::API, server.api_root
    assert_equal "Example Skins", server.name
    assert_equal "https://skins.example/register", server.register_url
  end

  def test_presets
    http = FakeHttp.new({ MinePractice::Yggdrasil::LITTLESKIN => { "meta" => { "serverName" => "LittleSkin" } } })

    assert_equal "LittleSkin", MinePractice::Yggdrasil::Server.resolve(http, "LittleSkin").name
  end

  def test_refuses_what_isnt_a_skin_server
    http = FakeHttp.new({ "https://example.com" => "<html>hello</html>" })

    error = assert_raises(MinePractice::BadResponseError) { MinePractice::Yggdrasil::Server.resolve(http, "example.com") }
    assert_match(/isn't a skin server/, error.message)
  end

  def test_only_https
    error = assert_raises(MinePractice::InvalidRequestError) do
      MinePractice::Yggdrasil::Server.resolve(FakeHttp.new, "http://skins.example/api")
    end
    assert_match(/HTTPS/, error.message)
    assert_raises(MinePractice::InvalidRequestError) { MinePractice::Yggdrasil::Server.resolve(FakeHttp.new, "  ") }
  end

  def test_skin_domains
    server = MinePractice::Yggdrasil::Server.new(FakeSkinServer::API, FakeSkinServer.metadata)

    assert server.skin_allowed?("https://skins.example/textures/abc")
    assert server.skin_allowed?("https://eu.cdn.example/abc")
    refute server.skin_allowed?("https://cdn.example.evil/abc")
    refute server.skin_allowed?("https://evil.example/abc")
    refute server.skin_allowed?("file:///etc/passwd")
  end

  def test_skin_url_from_a_profile
    textures = { "textures" => { "SKIN" => { "url" => "https://skins.example/t/1" } } }
    profile = { "properties" => [{ "name" => "textures", "value" => [JSON.generate(textures)].pack("m0") }] }

    assert_equal "https://skins.example/t/1", MinePractice::Yggdrasil::Client.skin_url(profile)
    assert_nil MinePractice::Yggdrasil::Client.skin_url({ "properties" => [] })
    assert_nil MinePractice::Yggdrasil::Client.skin_url(nil)
  end
end

class AccountsApiTest < Minitest::Test
  def setup
    @dir = temp_data_dir
  end

  def api(responses, helper: FakeHelper.helper("skin"), opener: nil)
    @http = FakeHttp.new(responses)
    MinePractice::Api.new(http: @http, env: { "MINEPRACTICE_HOME" => @dir }, helper: helper, sleeper: ->(_) {},
                          opener: opener)
  end

  def login(a, **params)
    a.call("accounts.login", { "server" => FakeSkinServer::API, "username" => "steve@example.com", "password" => "secret" }
      .merge(params.transform_keys(&:to_s)))
  end

  def test_signing_in_saves_and_selects_the_account
    a = api(FakeSkinServer.responses)
    account = login(a)[:account]

    assert_equal "Steve", account[:name]
    assert_equal FakeSkinServer::STEVE["id"], account[:uuid]
    assert_equal "Example Skins", account[:server_name]
    assert_equal "password", account[:method]
    assert account[:selected]

    list = a.call("accounts.list")
    assert_equal account[:id], list[:selected]
    assert_equal [account[:id]], list[:accounts].map { |x| x[:id] }
    refute_match(/token/, JSON.generate(list)) # tokens never leave the backend

    saved = JSON.parse(File.read(File.join(@dir, "accounts.json")))
    assert_equal "token-1", saved["accounts"].first["access_token"]
    refute_match(/secret/, File.read(File.join(@dir, "accounts.json"))) # the password isn't kept
    assert_equal 0o600, File.stat(File.join(@dir, "accounts.json")).mode & 0o777 unless Gem.win_platform?
  end

  def test_a_wrong_password
    error = assert_raises(MinePractice::AuthError) { login(api(FakeSkinServer.responses), password: "nope") }

    assert_equal "auth_failed", error.code
    assert_equal "Wrong password.", error.message
  end

  def test_an_account_without_players
    error = assert_raises(MinePractice::AuthError) { login(api(FakeSkinServer.responses(profiles: []))) }

    assert_match(/no player on Example Skins yet/, error.message)
  end

  def test_several_players_are_offered_then_one_is_picked
    a = api(FakeSkinServer.responses(profiles: [FakeSkinServer::STEVE, FakeSkinServer::ALEX]))
    offered = login(a)

    assert_equal [FakeSkinServer::STEVE, FakeSkinServer::ALEX], offered[:profiles]
    assert(@http.sent.any? { |m, url, _| m == :post && url.end_with?("/invalidate") }, "the unused token is signed out")
    assert_empty a.call("accounts.list")[:accounts]

    account = login(a, profile: FakeSkinServer::ALEX["id"])[:account]
    assert_equal "Alex", account[:name]
    _, _, body = @http.sent.reverse.find { |_, url, _| url.end_with?("/refresh") }
    assert_equal FakeSkinServer::ALEX, body[:selectedProfile]
    assert_equal "token-2", JSON.parse(File.read(File.join(@dir, "accounts.json")))["accounts"].first["access_token"]
  end

  def test_signing_in_again_replaces_the_account
    a = api(FakeSkinServer.responses)
    first = login(a)[:account]
    again = login(a)[:account]

    assert_equal first[:id], again[:id]
    assert_equal first[:added_at], again[:added_at]
    assert_equal 1, a.call("accounts.list")[:accounts].size
  end

  def test_select_and_remove
    a = api(FakeSkinServer.responses)
    id = login(a)[:account][:id]

    assert_nil a.call("accounts.select", { "id" => "offline" })[:selected]
    assert_equal id, a.call("accounts.select", { "id" => id })[:selected]
    assert_raises(MinePractice::InvalidRequestError) { a.call("accounts.select", { "id" => "nope" }) }

    list = a.call("accounts.remove", { "id" => id })
    assert_empty list[:accounts]
    assert_nil list[:selected]
    _, _, body = @http.sent.last
    assert_equal({ accessToken: "token-1", clientToken: body[:clientToken] }, body) # signed out at the server
  end

  def test_a_damaged_accounts_file_means_no_accounts
    File.write(File.join(@dir, "accounts.json"), "{not json")
    assert_equal({ selected: nil, accounts: [] }, api({}).call("accounts.list"))

    File.write(File.join(@dir, "accounts.json"), JSON.generate({ "selected" => "x", "accounts" => [{ "id" => "x" }, 3] }))
    assert_equal({ selected: nil, accounts: [] }, api({}).call("accounts.list"))
  end

  def test_check_server
    info = api(FakeSkinServer.responses).call("accounts.check_server", { "server" => FakeSkinServer::API })

    assert_equal FakeSkinServer::API, info[:server]
    assert_equal "Example Skins", info[:name]
    refute info[:browser_login]
    assert_match(/doesn't offer signing in through the browser/, info[:browser_reason])
  end

  def test_browser_sign_in_needs_a_client_id
    responses = FakeSkinServer.responses(connect: true).merge(FakeSkinServer.connect_responses(shared_client_id: nil))
    info = api(responses).call("accounts.check_server", { "server" => FakeSkinServer::API })

    refute info[:browser_login]
    assert_match(/isn't registered with Example Skins/, info[:browser_reason])
  end

  def test_signing_in_through_the_browser
    polls = 0
    token = lambda do |body|
      assert_equal "urn:ietf:params:oauth:grant-type:device_code", body[:grant_type]
      polls += 1
      next FakeHttp::Reply.new(400, { "error" => "authorization_pending" }) if polls < 3

      { "access_token" => "oauth-1", "refresh_token" => "refresh-1", "expires_in" => 3600,
        "id_token" => FakeSkinServer.id_token(FakeSkinServer::STEVE) }
    end
    a = api(FakeSkinServer.responses(connect: true).merge(FakeSkinServer.connect_responses(token: token)))
    assert a.call("accounts.check_server", { "server" => FakeSkinServer::API })[:browser_login]

    recorder = InstallerTest::Recorder.new
    account = a.call("accounts.login_browser", { "server" => FakeSkinServer::API, "login" => "l1" }, recorder)[:account]

    name, code = recorder.events.first
    assert_equal "device_code", name
    assert_equal({ login: "l1", user_code: "ABCD-1234", verification_uri: "#{FakeSkinServer::ISSUER}/link",
                   verification_uri_complete: nil, expires_in: 30 }, code)
    assert_equal 3, polls
    assert_equal "Steve", account[:name]
    assert_equal "browser", account[:method]
    saved = JSON.parse(File.read(File.join(@dir, "accounts.json")))["accounts"].first
    assert_equal %w[oauth-1 refresh-1 mp-client], saved.values_at("access_token", "refresh_token", "client_id")
  end

  def test_browser_sign_in_with_a_minecraft_token
    token = { "access_token" => "oauth-1", "expires_in" => 259_200, "id_token" => FakeSkinServer.id_token(FakeSkinServer::STEVE) }
    minecraft = { "accessToken" => "mc-1", "clientToken" => "ct-1", "selectedProfile" => FakeSkinServer::STEVE }
    responses = FakeSkinServer.responses(connect: true)
                              .merge(FakeSkinServer.connect_responses(token: token, minecraft_token: true))
                              .merge("POST #{FakeSkinServer::API}/authserver/oauth" => minecraft)
    a = api(responses)
    account = a.call("accounts.login_browser", { "server" => FakeSkinServer::API })[:account]

    _, _, device = @http.sent.find { |_, url, _| url.end_with?("/device") }
    assert_equal "openid Yggdrasil.PlayerProfiles.Select Yggdrasil.Server.Join Yggdrasil.MinecraftToken.Create", device[:scope]
    _, _, body, headers = @http.sent.find { |_, url, _| url.end_with?("/authserver/oauth") }
    assert_equal({ uuid: FakeSkinServer::STEVE["id"] }, body)
    assert_equal({ "Authorization" => "Bearer oauth-1" }, headers)

    assert_equal "browser", account[:method]
    saved = JSON.parse(File.read(File.join(@dir, "accounts.json")))["accounts"].first
    assert_equal ["mc-1", "ct-1", nil], saved.values_at("access_token", "client_token", "refresh_token")
  end

  def test_browser_sign_in_refused_or_expired
    denied = FakeSkinServer.connect_responses(token: FakeHttp::Reply.new(400, { "error" => "access_denied" }))
    a = api(FakeSkinServer.responses(connect: true).merge(denied))
    error = assert_raises(MinePractice::AuthError) { a.call("accounts.login_browser", { "server" => FakeSkinServer::API }) }
    assert_match(/didn't allow/, error.message)

    pending = FakeSkinServer.connect_responses(token: FakeHttp::Reply.new(400, { "error" => "authorization_pending" }))
    a = api(FakeSkinServer.responses(connect: true).merge(pending))
    error = assert_raises(MinePractice::AuthError) { a.call("accounts.login_browser", { "server" => FakeSkinServer::API }) }
    assert_match(/expired/, error.message)
  end

  def test_an_app_the_server_hasnt_allowed
    refused = FakeSkinServer.connect_responses.merge(
      "POST #{FakeSkinServer::ISSUER}/device" => FakeHttp::Reply.new(400, { "error" => "invalid_client" })
    )
    a = api(FakeSkinServer.responses(connect: true).merge(refused))

    info = a.call("accounts.check_server", { "server" => FakeSkinServer::API })
    refute info[:browser_login]
    assert_match(/hasn't allowed MinePractice/, info[:browser_reason])

    error = assert_raises(MinePractice::UnsupportedError) { a.call("accounts.login_browser", { "server" => FakeSkinServer::API }) }
    assert_match(/hasn't allowed MinePractice/, error.message)
  end

  def test_an_id_token_for_another_app_is_refused
    token = { "access_token" => "x", "id_token" => FakeSkinServer.id_token(FakeSkinServer::STEVE, audience: "someone-else") }
    a = api(FakeSkinServer.responses(connect: true).merge(FakeSkinServer.connect_responses(token: token)))

    error = assert_raises(MinePractice::BadResponseError) { a.call("accounts.login_browser", { "server" => FakeSkinServer::API }) }
    assert_match(/another app/, error.message)
  end

  def test_cancelling_a_browser_sign_in
    pending = FakeSkinServer.connect_responses(token: FakeHttp::Reply.new(400, { "error" => "authorization_pending" }))
    started = Queue.new
    a = MinePractice::Api.new(http: FakeHttp.new(FakeSkinServer.responses(connect: true).merge(pending)),
                              env: { "MINEPRACTICE_HOME" => @dir }, sleeper: ->(_) { sleep 0.01 })
    context = Object.new
    context.define_singleton_method(:event) { |*| started << true }
    waiting = Thread.new do
      Thread.current.report_on_exception = false
      a.call("accounts.login_browser", { "server" => FakeSkinServer::API, "login" => "l2" }, context)
    end
    started.pop

    assert_equal({ cancelled: true }, a.call("accounts.cancel_login", { "login" => "l2" }))
    error = assert_raises(MinePractice::CancelledError) { waiting.value }
    assert_equal "cancelled", error.code
    assert_equal({ cancelled: false }, a.call("accounts.cancel_login", { "login" => "l2" }))
  end

  def skin_responses(skin_url: "https://skins.example/textures/steve")
    textures = { "textures" => { "SKIN" => { "url" => skin_url } } }
    profile = { "id" => FakeSkinServer::STEVE["id"], "name" => "Steve",
                "properties" => [{ "name" => "textures", "value" => [JSON.generate(textures)].pack("m0") }] }
    FakeSkinServer.responses.merge("#{FakeSkinServer::API}/sessionserver/session/minecraft/profile/#{FakeSkinServer::STEVE['id']}?unsigned=true" => profile,
                                   skin_url => "SKIN BYTES")
  end

  def test_avatar_from_the_skin
    a = api(skin_responses)
    id = login(a)[:account][:id]
    avatar = a.call("accounts.avatar", { "id" => id })

    assert_equal File.join(@dir, "skins", "#{id}-face.png"), avatar[:path]
    assert_equal "face of SKIN BYTES", File.binread(avatar[:path]) # made by the (fake) helper
    assert_equal avatar[:path], a.call("accounts.list")[:accounts].first[:avatar]
    assert_equal avatar, a.call("accounts.avatar", { "id" => id, "cached" => true })
  end

  def test_avatar_offline_keeps_the_last_picture
    a = api(skin_responses)
    id = login(a)[:account][:id]
    path = a.call("accounts.avatar", { "id" => id })[:path]

    offline = MinePractice::Api.new(http: FakeHttp.new({}), env: { "MINEPRACTICE_HOME" => @dir }, helper: FakeHelper.helper("skin"))
    assert_equal path, offline.call("accounts.avatar", { "id" => id })[:path]
  end

  def test_avatar_for_the_default_skin
    responses = FakeSkinServer.responses.merge(
      "#{FakeSkinServer::API}/sessionserver/session/minecraft/profile/#{FakeSkinServer::STEVE['id']}?unsigned=true" => FakeHttp::Reply.new(204)
    )
    a = api(responses)
    id = login(a)[:account][:id]

    assert_nil a.call("accounts.avatar", { "id" => id })[:path]
  end

  def test_avatar_refuses_skins_from_elsewhere
    a = api(skin_responses(skin_url: "https://evil.example/skin.png"))
    id = login(a)[:account][:id]

    error = assert_raises(MinePractice::BadResponseError) { a.call("accounts.avatar", { "id" => id }) }
    assert_match(/isn't one of its skin domains/, error.message)
  end

  def test_avatar_without_the_helper
    a = api(skin_responses, helper: MinePractice::Helper.new(command: ["/nonexistent/mp-helper"]))
    id = login(a)[:account][:id]

    error = assert_raises(MinePractice::HelperUnavailableError) { a.call("accounts.avatar", { "id" => id }) }
    assert_equal "helper_unavailable", error.code
    assert_nil a.call("accounts.list")[:accounts].first[:avatar] # the UI shows a stand-in
  end

  def test_browser_open
    opened = []
    a = api({}, opener: ->(url) { opened << url })
    a.call("browser.open", { "url" => "https://skins.example/link" })

    assert_equal ["https://skins.example/link"], opened
    assert_raises(MinePractice::InvalidRequestError) { MinePractice::Browser.open("file:///etc/passwd") }
    assert_raises(MinePractice::InvalidRequestError) { MinePractice::Browser.open("javascript:alert(1)") }
  end

  def test_browser_command
    assert_equal ["xdg-open", "https://a/?b&c"], MinePractice::Browser.command("https://a/?b&c", LINUX)
    assert_equal ["rundll32", "url.dll,FileProtocolHandler", "https://a/?b&c"],
                 MinePractice::Browser.command("https://a/?b&c", WINDOWS)
  end
end

# Playing with a skin-server account, end to end with InstallerTest's made-up version.
class AccountLaunchTest < Minitest::Test
  JAR = "authlib-injector jar"
  LATEST = { "version" => "1.2.8", "download_url" => "https://authlib-injector.yushi.moe/artifact/56/authlib-injector-1.2.8.jar",
             "checksums" => { "sha256" => Digest::SHA256.hexdigest(JAR) } }.freeze

  def setup
    @dir = temp_data_dir
    @runner = InstallerTest::FakeRunner.new
  end

  def responses(extra = {})
    InstallerTest.new("x").responses.merge(FakeSkinServer.responses)
                 .merge(MinePractice::AuthlibInjector::LATEST_URL => LATEST, LATEST["download_url"] => JAR).merge(extra)
  end

  def api(responses)
    @http = FakeHttp.new(responses)
    MinePractice::Api.new(http: @http, env: { "MINEPRACTICE_HOME" => @dir }, platform: LINUX,
                          downloader: make_downloader(@http), game_runner: @runner, helper: FakeHelper.helper("ok"))
  end

  def sign_in(a)
    a.call("instances.create", { "version" => "test-1" })
    a.call("accounts.login", { "server" => FakeSkinServer::API, "username" => "steve@example.com", "password" => "secret" })
  end

  def saved_token = JSON.parse(File.read(File.join(@dir, "accounts.json")))["accounts"].first["access_token"]

  def test_plays_with_authlib_injector
    a = api(responses)
    sign_in(a)
    recorder = InstallerTest::Recorder.new
    a.call("game.launch", { "instance" => "test-1", "player_name" => "Ignored" }, recorder)

    jar = File.join(@dir, "authlib-injector", "authlib-injector-1.2.8.jar")
    assert_equal JAR, File.read(jar)
    argv = @runner.argv
    assert_equal "-javaagent:#{jar}=#{FakeSkinServer::API}", argv[2]
    prefetched = argv.find { |x| x.start_with?("-Dauthlibinjector.yggdrasil.prefetched=") }.split("=", 2).last
    assert_equal FakeSkinServer.metadata, JSON.parse(prefetched.unpack1("m0"))
    assert_equal "Steve", argv[argv.index("--username") + 1]
    stages = recorder.events.filter_map { |name, data| data[:stage] if name == "progress" }
    assert_equal %w[account authlib_injector downloading], stages.first(3)
  end

  def test_the_second_launch_downloads_nothing
    a = api(responses)
    sign_in(a)
    a.call("game.launch", { "instance" => "test-1" })
    downloads = @http.requested.count(LATEST["download_url"])
    a.call("game.launch", { "instance" => "test-1" })

    assert_equal downloads, @http.requested.count(LATEST["download_url"])
  end

  def test_offline_uses_the_saved_sign_in_and_jar
    sign_in(api(responses))
    api(responses).call("game.launch", { "instance" => "test-1" })

    down = MinePractice::HttpError.new("offline")
    offline = api(responses("POST #{FakeSkinServer::API}/authserver/validate" => down, FakeSkinServer::API => down,
                            MinePractice::AuthlibInjector::LATEST_URL => down))
    offline.call("game.launch", { "instance" => "test-1" })

    assert(@runner.argv.any? { |x| x.start_with?("-javaagent:") })
    assert_equal "token-1", saved_token
  end

  def test_without_authlib_injector_and_offline
    down = MinePractice::HttpError.new("offline")
    a = api(responses(MinePractice::AuthlibInjector::LATEST_URL => down))
    sign_in(a)

    error = assert_raises(MinePractice::HttpError) { a.call("game.launch", { "instance" => "test-1" }) }
    assert_match(/authlib-injector, which skin-server accounts need, could not be downloaded/, error.message)
  end

  def test_a_bad_jar_is_refused
    a = api(responses(LATEST["download_url"] => "something else"))
    sign_in(a)

    error = assert_raises(MinePractice::DownloadError) { a.call("game.launch", { "instance" => "test-1" }) }
    assert_match(/checksum mismatch/, error.message)
  end

  def test_an_old_token_is_refreshed
    a = api(responses("POST #{FakeSkinServer::API}/authserver/validate" => FakeHttp::Reply.new(403)))
    sign_in(a)
    a.call("game.launch", { "instance" => "test-1" })

    assert_equal "token-2", saved_token
  end

  def test_an_expired_sign_in
    expired = FakeHttp::Reply.new(403, { "error" => "ForbiddenOperationException", "errorMessage" => "Invalid token." })
    a = api(responses("POST #{FakeSkinServer::API}/authserver/validate" => FakeHttp::Reply.new(403),
                      "POST #{FakeSkinServer::API}/authserver/refresh" => expired))
    sign_in(a)

    error = assert_raises(MinePractice::AccountExpiredError) { a.call("game.launch", { "instance" => "test-1" }) }
    assert_equal "account_expired", error.code
    assert_match(/sign in again/, error.message)
    refute a.call("instances.list")[:instances].first[:running]
  end

  def test_offline_can_still_be_chosen
    a = api(responses)
    sign_in(a)
    a.call("game.launch", { "instance" => "test-1", "account" => "offline", "player_name" => "Alex" })

    refute(@runner.argv.any? { |x| x.start_with?("-javaagent:") })
    assert_equal "Alex", @runner.argv[@runner.argv.index("--username") + 1]
  end

  def test_a_browser_sign_in_is_refreshed_when_it_expires
    a = api(responses("POST #{FakeSkinServer::ISSUER}/token" => { "access_token" => "oauth-2", "refresh_token" => "refresh-2",
                                                                  "expires_in" => 3600 }))
    a.call("instances.create", { "version" => "test-1" })
    file = File.join(@dir, "accounts.json")
    account = { "id" => "b1", "server" => FakeSkinServer::API, "server_name" => "Example Skins", "method" => "browser",
                "profile_id" => FakeSkinServer::STEVE["id"], "profile_name" => "Steve", "access_token" => "oauth-1",
                "refresh_token" => "refresh-1", "expires_at" => Time.now.to_i - 10, "client_id" => "mp-client",
                "issuer" => FakeSkinServer::ISSUER, "token_endpoint" => "#{FakeSkinServer::ISSUER}/token",
                "metadata" => FakeSkinServer.metadata }
    File.write(file, JSON.generate({ "selected" => "b1", "accounts" => [account] }))
    a.call("game.launch", { "instance" => "test-1" })

    saved = JSON.parse(File.read(file))["accounts"].first
    assert_equal %w[oauth-2 refresh-2], saved.values_at("access_token", "refresh_token")
    _, _, body = @http.sent.find { |_, url, _| url.end_with?("/token") }
    assert_equal({ grant_type: "refresh_token", client_id: "mp-client", refresh_token: "refresh-1" }, body)
  end
end
