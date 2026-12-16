# frozen_string_literal: true

require "json"
require "uri"
require_relative "errors"

module MinePractice
  # A skin server refused to sign in: a wrong password, or the player said no
  # in the browser. The message is the server's own.
  class AuthError < Error
    def code = "auth_failed"
  end

  # A saved sign-in doesn't work any more (the password was changed, or it
  # wasn't used for too long). The player has to sign in again.
  class AccountExpiredError < Error
    def code = "account_expired"
  end

  # The player cancelled a sign-in that was waiting for the browser.
  class CancelledError < Error
    def code = "cancelled"
  end

  # Skin servers such as LittleSkin speak Yggdrasil, the protocol of Mojang's
  # old account servers, as authlib-injector describes it:
  # https://github.com/yushijinhun/authlib-injector/wiki/Yggdrasil-服务端技术规范
  #
  # Servers that support Yggdrasil Connect also let players sign in through
  # the browser (OAuth 2.0 device authorization with OpenID Connect):
  # https://github.com/yushijinhun/authlib-injector/issues/268
  # LittleSkin implements it with one difference from the draft: the OAuth
  # token is exchanged for an ordinary Yggdrasil token ("Minecraft token",
  # scope Yggdrasil.MinecraftToken.Create), which is then refreshed like one
  # from a password sign-in:
  # https://manual.littlesk.in/advanced/oauth2/device-authorization-grant
  module Yggdrasil
    LITTLESKIN = "https://littleskin.cn/api/yggdrasil"
    PRESETS = { "littleskin" => LITTLESKIN }.freeze

    # OAuth client ids MinePractice has at Yggdrasil Connect servers, by the
    # server's OpenID issuer. A server can also offer one client id to every
    # launcher (shared_client_id in its OpenID configuration); without
    # either, signing in through the browser isn't offered there.
    #
    # LittleSkin only lets apps on its device code flow whitelist use it. Until
    # MinePractice is on it, Connect#start raises UnsupportedError and players
    # are offered the password only. The client id isn't a secret (the device flow uses
    # none); the app's client secret must never be put here.
    CLIENT_IDS = { "https://open.littleskin.cn" => "1811" }.freeze

    # authlib-injector's API Location Indication: any page of a skin server
    # can point at its API with this header.
    API_LOCATION_HEADER = "x-authlib-injector-api-location"

    # An authentication server: where its API is, and its API metadata (its
    # name, the domains its skins come from, its public key...), which
    # authlib-injector also needs.
    class Server
      attr_reader :api_root, :metadata

      # The server at +address+: a preset name ("littleskin"), the API's URL,
      # or the URL of any page that points at the API. "https://" may be
      # left out. Only HTTPS is used: passwords go to these servers.
      def self.resolve(http, address)
        url = PRESETS.fetch(address.to_s.strip.downcase) { normalize(address) }
        response = http.fetch(url)
        if (location = response.headers[API_LOCATION_HEADER]) && !location.empty?
          api = normalize(URI.join(url, location).to_s)
          if api.chomp("/") != url.chomp("/")
            url = api
            response = http.fetch(url)
          end
        end

        metadata = response.success? ? response.json : nil
        unless metadata.is_a?(Hash) && (metadata.key?("meta") || metadata.key?("signaturePublickey"))
          raise BadResponseError, "#{url} isn't a skin server: there is no Yggdrasil API there"
        end

        new(url.chomp("/"), metadata)
      rescue URI::Error
        raise InvalidRequestError, "#{address.inspect} isn't a web address"
      end

      def self.normalize(address)
        text = address.to_s.strip
        raise InvalidRequestError, "the skin server's address is empty" if text.empty?

        text = "https://#{text}" unless text.match?(%r{\A[a-z][a-z0-9+.-]*://}i)
        uri = URI(text)
        raise InvalidRequestError, "#{address.inspect} isn't a web address" unless uri.host && !uri.host.empty?
        unless uri.scheme&.downcase == "https"
          raise InvalidRequestError, "#{address} doesn't use HTTPS, so your password would be sent unencrypted; " \
                                     "MinePractice only signs in to skin servers over HTTPS"
        end

        uri.to_s
      end

      def initialize(api_root, metadata)
        @api_root = api_root
        @metadata = metadata
      end

      def name
        name = @metadata.dig("meta", "serverName")
        name.is_a?(String) && !name.empty? ? name : URI(@api_root).host
      end

      def register_url
        url = @metadata.dig("meta", "links", "register")
        url.is_a?(String) && url.start_with?("https://", "http://") ? url : nil
      end

      def openid_configuration_url
        url = @metadata.dig("meta", "feature.openid_configuration_url")
        url.is_a?(String) && url.start_with?("https://") ? url : nil
      end

      # Whether a skin at +url+ may be loaded: its host must be one of the
      # server's skin domains ("example.com", or ".example.com" for any
      # subdomain), as authlib-injector requires in the game.
      def skin_allowed?(url)
        uri = URI(url)
        return false unless %w[http https].include?(uri.scheme) && uri.host

        host = uri.host.downcase
        Array(@metadata["skinDomains"]).any? do |domain|
          domain = domain.to_s.downcase
          domain.start_with?(".") ? host.end_with?(domain) : host == domain
        end
      rescue URI::Error
        false
      end

      # The metadata as authlib-injector takes it on the command line, so the
      # game doesn't have to fetch it again.
      def prefetched = [JSON.generate(@metadata)].pack("m0")
    end

    # Signing in with a password: Yggdrasil's authserver API.
    class Client
      def initialize(http, api_root)
        @http = http
        @api_root = api_root
      end

      # Returns the server's answer: "accessToken", "clientToken",
      # "availableProfiles" and maybe "selectedProfile". Raises AuthError for
      # a wrong password.
      def authenticate(username, password, client_token)
        post("authserver/authenticate", { agent: { name: "Minecraft", version: 1 }, username: username,
                                          password: password, clientToken: client_token, requestUser: true })
      end

      # A new access token for the old one. With +profile+ ({"id", "name"}),
      # binds a token that has no profile yet to that one. Raises AuthError if
      # the token can't be refreshed.
      #
      # (Also refreshes the tokens #oauth_token makes.)
      def refresh(access_token, client_token, profile: nil)
        body = { accessToken: access_token, clientToken: client_token, requestUser: true }
        body[:selectedProfile] = profile if profile
        post("authserver/refresh", body)
      end

      # An ordinary Yggdrasil token for +uuid+, made from an OAuth access
      # token with the scope Yggdrasil.MinecraftToken.Create (LittleSkin's
      # authserver/oauth). Answers like #authenticate.
      def oauth_token(oauth_access_token, uuid)
        post("authserver/oauth", { uuid: uuid }, headers: { "Authorization" => "Bearer #{oauth_access_token}" })
      end

      def valid?(access_token, client_token)
        response = @http.fetch(url("authserver/validate"), method: :post,
                                                           json: { accessToken: access_token, clientToken: client_token })
        return true if response.success?
        return false if [401, 403].include?(response.status)

        raise HttpError, "#{url('authserver/validate')} failed: HTTP #{response.status}"
      end

      # Signs the token out. Errors are ignored: the account is forgotten anyway.
      def invalidate(access_token, client_token)
        @http.fetch(url("authserver/invalidate"), method: :post,
                                                  json: { accessToken: access_token, clientToken: client_token })
        nil
      rescue Error
        nil
      end

      # The player's profile with its textures, or nil if the server has none.
      def profile(uuid)
        response = @http.fetch(url("sessionserver/session/minecraft/profile/#{uuid}?unsigned=true"))
        return nil if [204, 404].include?(response.status)
        raise HttpError, "could not get #{uuid}'s profile: HTTP #{response.status}" unless response.success?

        data = response.json
        raise BadResponseError, "the skin server sent a profile that isn't JSON" unless data.is_a?(Hash)

        data
      end

      # The URL of the skin in a +profile+ (from #profile), or nil for the default skin.
      def self.skin_url(profile)
        property = Array(profile&.dig("properties")).find { |p| p.is_a?(Hash) && p["name"] == "textures" }
        return nil unless property

        textures = JSON.parse(property["value"].to_s.unpack1("m").force_encoding(Encoding::UTF_8))
        url = textures.dig("textures", "SKIN", "url")
        url.is_a?(String) && !url.empty? ? url : nil
      rescue JSON::ParserError
        nil
      end

      private

      def url(path) = "#{@api_root}/#{path}"

      def post(path, body, headers: {})
        response = @http.fetch(url(path), method: :post, json: body, headers: headers)
        data = response.json
        return data if response.success? && data.is_a?(Hash)
        raise BadResponseError, "#{url(path)} did not return valid JSON" if response.success?

        message = data.is_a?(Hash) ? data["errorMessage"] || data["error"] : nil
        if [401, 403].include?(response.status) || (data.is_a?(Hash) && data["error"].to_s.end_with?("Exception"))
          raise AuthError, message.to_s.empty? ? "the skin server refused (HTTP #{response.status})" : message.to_s
        end

        raise HttpError, "POST #{url(path)} failed: HTTP #{response.status}#{": #{message}" if message}"
      end
    end

    # Signing in through the browser: Yggdrasil Connect's device
    # authorization. The launcher shows a code; the player opens the server's
    # page, signs in there, enters the code and picks a player. Meanwhile the
    # launcher asks the token endpoint whether that has happened.
    class Connect
      REQUIRED_SCOPES = %w[openid Yggdrasil.PlayerProfiles.Select Yggdrasil.Server.Join].freeze
      MINECRAFT_TOKEN_SCOPE = "Yggdrasil.MinecraftToken.Create"
      # Asked for when the server makes Minecraft tokens (LittleSkin): the
      # game then uses one of those, so no refresh token is needed.
      MINECRAFT_TOKEN_SCOPES = [*REQUIRED_SCOPES, MINECRAFT_TOKEN_SCOPE].join(" ")
      # Otherwise the OAuth access token itself plays, and is refreshed.
      DRAFT_SCOPES = ["openid", "offline_access", *REQUIRED_SCOPES.drop(1)].join(" ")
      DEVICE_GRANT = "urn:ietf:params:oauth:grant-type:device_code"

      attr_reader :issuer, :client_id, :token_endpoint

      # How +server+ offers signing in through the browser. Raises
      # UnsupportedError, saying why, if it doesn't.
      def self.for(http, server, client_ids: CLIENT_IDS)
        url = server.openid_configuration_url
        raise UnsupportedError, "#{server.name} doesn't offer signing in through the browser" unless url

        response = http.fetch(url)
        config = response.success? ? response.json : nil
        raise BadResponseError, "#{server.name}'s OpenID configuration can't be read" unless config.is_a?(Hash)

        device = config["device_authorization_endpoint"]
        token = config["token_endpoint"]
        scopes = Array(config["scopes_supported"])
        unless [device, token].all? { |u| u.is_a?(String) && u.start_with?("https://") } && (REQUIRED_SCOPES - scopes).empty?
          raise UnsupportedError, "#{server.name} doesn't offer signing in through the browser to launchers"
        end

        issuer = config["issuer"].to_s
        client_id = config["shared_client_id"] || client_ids[issuer]
        unless client_id.is_a?(String) && !client_id.empty?
          raise UnsupportedError, "MinePractice isn't registered with #{server.name} for signing in through " \
                                  "the browser yet; sign in with your password instead"
        end

        new(http, issuer: issuer, client_id: client_id, device_endpoint: device, token_endpoint: token,
                  minecraft_token: scopes.include?(MINECRAFT_TOKEN_SCOPE))
      end

      def initialize(http, issuer:, client_id:, device_endpoint:, token_endpoint:, minecraft_token: false)
        @http = http
        @issuer = issuer
        @client_id = client_id
        @device_endpoint = device_endpoint
        @token_endpoint = token_endpoint
        @minecraft_token = minecraft_token
      end

      # Whether the OAuth token is exchanged for a Minecraft token (Client#oauth_token).
      def minecraft_token? = @minecraft_token

      # Asks for a code to show. Returns "device_code", "user_code",
      # "verification_uri", "verification_uri_complete" (may be nil),
      # "expires_in" and "interval" (seconds).
      def start
        scope = @minecraft_token ? MINECRAFT_TOKEN_SCOPES : DRAFT_SCOPES
        response = @http.fetch(@device_endpoint, method: :post, form: { client_id: @client_id, scope: scope })
        data = response.json
        if data.is_a?(Hash) && data["error"] == "invalid_client"
          # LittleSkin: the app isn't (yet) on its device code flow whitelist.
          raise UnsupportedError, "the skin server hasn't allowed MinePractice to sign in through the browser yet; " \
                                  "sign in with your password instead"
        end
        raise_oauth_error(response, data) unless response.success?
        unless data.is_a?(Hash) && %w[device_code user_code verification_uri].all? { |k| data[k].is_a?(String) }
          raise BadResponseError, "the skin server's sign-in code can't be read"
        end

        {
          "device_code" => data["device_code"],
          "user_code" => data["user_code"],
          "verification_uri" => data["verification_uri"],
          "verification_uri_complete" => data["verification_uri_complete"].is_a?(String) ? data["verification_uri_complete"] : nil,
          "expires_in" => positive(data["expires_in"], 300),
          "interval" => positive(data["interval"], 5),
        }
      end

      # Asks once whether the player has finished. Returns :pending,
      # :slow_down or the tokens (see #tokens). Raises AuthError if the
      # player said no or the code expired.
      def poll(device_code)
        response = @http.fetch(@token_endpoint, method: :post,
                                                form: { grant_type: DEVICE_GRANT, client_id: @client_id, device_code: device_code })
        data = response.json
        return tokens(data) if response.success?

        case data.is_a?(Hash) && data["error"]
        when "authorization_pending" then :pending
        when "slow_down" then :slow_down
        when "access_denied" then raise AuthError, "you didn't allow MinePractice to sign in"
        when "expired_token" then raise AuthError, "the code expired before you signed in; try again"
        else raise_oauth_error(response, data)
        end
      end

      # New tokens for a refresh token. Raises AccountExpiredError if the
      # server doesn't take it any more.
      def refresh(refresh_token)
        response = @http.fetch(@token_endpoint, method: :post,
                                                form: { grant_type: "refresh_token", client_id: @client_id, refresh_token: refresh_token })
        data = response.json
        return tokens(data) if response.success?

        if data.is_a?(Hash) && %w[invalid_grant invalid_token access_denied].include?(data["error"])
          raise AccountExpiredError, "the sign-in has expired; sign in again"
        end

        raise_oauth_error(response, data)
      end

      # The player the tokens are for, from the ID token's selectedProfile:
      # {"id", "name"}.
      #
      # The ID token's signature isn't checked: it came straight from the
      # token endpoint over HTTPS, and OpenID Connect Core (3.1.3.7, item 6)
      # lets the TLS check of the server stand in for it. Its issuer,
      # audience and expiry are checked.
      def profile(id_token)
        part = id_token.to_s.split(".")[1].to_s.tr("-_", "+/")
        payload = JSON.parse((part + ("=" * (-part.size % 4))).unpack1("m0").force_encoding(Encoding::UTF_8))
        raise BadResponseError, "the skin server's ID token can't be read" unless payload.is_a?(Hash)
        raise BadResponseError, "the ID token is from another server" unless payload["iss"] == @issuer
        raise BadResponseError, "the ID token is for another app" unless Array(payload["aud"]).include?(@client_id)
        raise BadResponseError, "the ID token has expired" if payload["exp"].is_a?(Numeric) && payload["exp"] < Time.now.to_i

        selected = payload["selectedProfile"]
        unless selected.is_a?(Hash) && selected["id"].is_a?(String) && selected["name"].is_a?(String)
          raise BadResponseError, "the skin server didn't say which player you picked"
        end

        { "id" => selected["id"], "name" => selected["name"] }
      rescue ArgumentError, JSON::ParserError
        raise BadResponseError, "the skin server's ID token can't be read"
      end

      private

      # "access_token", "refresh_token" (may be nil), "id_token" (may be nil)
      # and "expires_at" (Unix time).
      def tokens(data)
        raise BadResponseError, "the skin server sent no access token" unless data.is_a?(Hash) && data["access_token"].is_a?(String)

        {
          "access_token" => data["access_token"],
          "refresh_token" => data["refresh_token"].is_a?(String) ? data["refresh_token"] : nil,
          "id_token" => data["id_token"].is_a?(String) ? data["id_token"] : nil,
          "expires_at" => Time.now.to_i + positive(data["expires_in"], 3600),
        }
      end

      def positive(value, default) = value.is_a?(Integer) && value.positive? ? value : default

      def raise_oauth_error(response, data)
        detail = data.is_a?(Hash) ? data["error_description"] || data["error"] : nil
        if response.status == 400 || response.status == 401
          raise AuthError, "the skin server refused#{": #{detail}" if detail}"
        end

        raise HttpError, "the skin server's sign-in failed: HTTP #{response.status}#{": #{detail}" if detail}"
      end
    end
  end
end
