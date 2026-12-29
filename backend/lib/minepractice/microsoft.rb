# frozen_string_literal: true

require "uri"
require_relative "errors"
require_relative "yggdrasil"

module MinePractice
  # Signing in with a Microsoft account, which is what Minecraft itself uses.
  # The design, and what has to be applied for, is in docs/MICROSOFT.md.
  #
  # The player enters a code on Microsoft's page (OAuth 2.0 device
  # authorization). The token from that is exchanged three times: for an Xbox
  # Live token, for an XSTS token, and for the Minecraft token that plays.
  module Microsoft
    # The id of MinePractice's app at Microsoft. nil until there is one that
    # Mojang has approved: signing in isn't offered then. It isn't a secret (the
    # device flow uses none); a client secret must never be put here.
    CLIENT_ID = nil
    # Stands in for CLIENT_ID, to try an app before a release has it.
    CLIENT_ID_VARIABLE = "MINEPRACTICE_MICROSOFT_CLIENT_ID"

    SERVER = "https://api.minecraftservices.com"
    SERVER_NAME = "Microsoft"
    METHOD = "microsoft"
    NOT_READY = "MinePractice isn't registered with Microsoft yet, so signing in with a Microsoft account doesn't work"

    # The client id to use, or nil if there is none.
    def self.client_id(env)
      id = env[CLIENT_ID_VARIABLE].to_s.strip
      id.empty? ? CLIENT_ID : id
    end

    # Microsoft's part: the code, and the tokens for it. Has the methods of
    # Yggdrasil::Connect that a sign-in through the browser uses.
    class Login
      # Personal accounts only: work and school accounts can't own Minecraft.
      AUTHORITY = "https://login.microsoftonline.com/consumers/oauth2/v2.0"
      SCOPE = "XboxLive.signin offline_access"

      attr_reader :client_id

      def initialize(http, client_id)
        @http = http
        @client_id = client_id
      end

      # Like Yggdrasil::Connect#start.
      def start
        data = post("devicecode", client_id: @client_id, scope: SCOPE) { |_, error| refuse(error) }
        unless %w[device_code user_code verification_uri].all? { |k| data[k].is_a?(String) }
          raise BadResponseError, "Microsoft's sign-in code can't be read"
        end

        { "device_code" => data["device_code"], "user_code" => data["user_code"], "verification_uri" => data["verification_uri"],
          "verification_uri_complete" => data["verification_uri_complete"].is_a?(String) ? data["verification_uri_complete"] : nil,
          "expires_in" => positive(data["expires_in"], 900), "interval" => positive(data["interval"], 5) }
      end

      # Like Yggdrasil::Connect#poll: :pending, :slow_down or #tokens.
      def poll(device_code)
        data = post("token", client_id: @client_id, grant_type: Yggdrasil::Connect::DEVICE_GRANT, device_code: device_code) do |code, error|
          case code
          when "authorization_pending" then return :pending
          when "slow_down" then return :slow_down
          when "authorization_declined", "access_denied" then raise AuthError, "you didn't allow MinePractice to sign in"
          when "expired_token" then raise AuthError, "the code expired before you signed in; try again"
          else refuse(error)
          end
        end
        tokens(data)
      end

      # New tokens for a refresh token, which may itself be replaced.
      def refresh(refresh_token)
        data = post("token", client_id: @client_id, grant_type: "refresh_token", refresh_token: refresh_token, scope: SCOPE) do |code, error|
          raise AccountExpiredError, "the sign-in has expired; sign in again" if %w[invalid_grant interaction_required].include?(code)

          refuse(error)
        end
        tokens(data)
      end

      private

      # The answer to a form. The block gets the OAuth error of a refusal and
      # its description; other failures raise HttpError.
      def post(path, **form)
        response = @http.fetch("#{AUTHORITY}/#{path}", method: :post, form: form)
        data = response.json
        if response.success?
          raise BadResponseError, "Microsoft's answer can't be read" unless data.is_a?(Hash)

          return data
        end
        unless [400, 401].include?(response.status) && data.is_a?(Hash) && data["error"].is_a?(String)
          raise HttpError, "Microsoft's sign-in failed: HTTP #{response.status}"
        end

        yield data["error"], data["error_description"].to_s.lines.first.to_s.split(" Trace ID:").first.to_s.strip
      end

      def refuse(description)
        raise AuthError, "Microsoft refused#{": #{description}" unless description.empty?}"
      end

      def tokens(data)
        raise BadResponseError, "Microsoft sent no access token" unless data["access_token"].is_a?(String)

        { "access_token" => data["access_token"], "refresh_token" => data["refresh_token"].is_a?(String) ? data["refresh_token"] : nil }
      end

      def positive(value, default) = value.is_a?(Integer) && value.positive? ? value : default
    end

    # The rest of the way: from Microsoft's token to a player who can play.
    class Minecraft
      XBOX_LIVE = "https://user.auth.xboxlive.com/user/authenticate"
      XSTS = "https://xsts.auth.xboxlive.com/xsts/authorize"
      # Why XSTS refuses an account ("XErr").
      REASONS = {
        2_148_916_227 => "Xbox has banned this account",
        2_148_916_229 => "a parent has to allow this account to play online first, at https://account.microsoft.com/family",
        2_148_916_233 => "this Microsoft account has no Xbox profile yet: make one at https://www.xbox.com, then try again",
        2_148_916_235 => "Xbox Live isn't available in this account's country",
        2_148_916_236 => "this account has to prove its age first, at https://www.xbox.com",
        2_148_916_237 => "this account has to prove its age first, at https://www.xbox.com",
        2_148_916_238 => "this is a child's account: an adult has to add it to a family first, at https://account.microsoft.com/family",
      }.freeze

      def initialize(http)
        @http = http
      end

      # The Minecraft token for a Microsoft access token: "access_token" and
      # "expires_at" (Unix time).
      def token(microsoft_token)
        user_token, = xbox(XBOX_LIVE, { "AuthMethod" => "RPS", "SiteName" => "user.auth.xboxlive.com", "RpsTicket" => "d=#{microsoft_token}" },
                           "http://auth.xboxlive.com")
        xsts_token, hash = xbox(XSTS, { "SandboxId" => "RETAIL", "UserTokens" => [user_token] }, "rp://api.minecraftservices.com/")
        response = @http.fetch("#{SERVER}/authentication/login_with_xbox", method: :post, json: { "identityToken" => "XBL3.0 x=#{hash};#{xsts_token}" })
        data = response.json
        # Mojang only lets apps it has approved do this.
        raise AuthError, "Mojang hasn't allowed MinePractice to sign players in yet" if response.status == 403
        raise AuthError, "Minecraft refused the sign-in (HTTP 401)" if response.status == 401
        raise HttpError, "Minecraft's sign-in failed: HTTP #{response.status}" unless response.success?
        raise BadResponseError, "Minecraft sent no access token" unless data.is_a?(Hash) && data["access_token"].is_a?(String)

        lasts = data["expires_in"].is_a?(Integer) && data["expires_in"].positive? ? data["expires_in"] : 3600
        { "access_token" => data["access_token"], "expires_at" => Time.now.to_i + lasts }
      end

      # The player a Minecraft token is for: {"id", "name"}. An account that
      # doesn't own the game has none.
      def profile(token)
        response = @http.fetch("#{SERVER}/minecraft/profile", headers: { "Authorization" => "Bearer #{token}" })
        if response.status == 404
          raise AuthError, "this Microsoft account doesn't own Minecraft: Java Edition, or hasn't picked a player name yet " \
                           "(at https://www.minecraft.net)"
        end
        raise AuthError, "Minecraft refused the sign-in (HTTP #{response.status})" if [401, 403].include?(response.status)
        raise HttpError, "could not get the player: HTTP #{response.status}" unless response.success?

        data = response.json
        unless data.is_a?(Hash) && data["id"].to_s.match?(/\A\h{32}\z/) && data["name"].is_a?(String) && !data["name"].empty?
          raise BadResponseError, "Minecraft sent a player that can't be read"
        end

        { "id" => data["id"].downcase, "name" => data["name"] }
      end

      private

      # A token from one of Xbox's servers, and the user hash that goes with it.
      def xbox(url, properties, relying_party)
        response = @http.fetch(url, method: :post, headers: { "Accept" => "application/json" },
                                    json: { "Properties" => properties, "RelyingParty" => relying_party, "TokenType" => "JWT" })
        data = response.json
        if [400, 401, 403].include?(response.status)
          error = data.is_a?(Hash) ? data["XErr"] : nil
          raise AuthError, REASONS.fetch(error) { "Xbox Live refused the sign-in#{" (#{error})" if error}" }
        end
        raise HttpError, "Xbox Live's sign-in failed: HTTP #{response.status}" unless response.success?

        token = data.is_a?(Hash) ? data["Token"] : nil
        claims = data.is_a?(Hash) && data["DisplayClaims"].is_a?(Hash) ? data["DisplayClaims"]["xui"] : nil
        hash = claims.is_a?(Array) && claims.first.is_a?(Hash) ? claims.first["uhs"] : nil
        raise BadResponseError, "Xbox Live's answer can't be read" unless token.is_a?(String) && hash.is_a?(String)

        [token, hash]
      end
    end

    # Where Minecraft's own skins are: anyone may look them up, and they come
    # from one host. Mojang gives the URLs as http://.
    SESSION_SERVER = "https://sessionserver.mojang.com/session/minecraft/profile"
    SKIN_HOST = "textures.minecraft.net"

    # The https:// URL of the player's skin, or nil for the default one.
    def self.skin_url(http, uuid)
      response = http.fetch("#{SESSION_SERVER}/#{uuid}")
      return nil if [204, 404].include?(response.status)
      raise HttpError, "could not get #{uuid}'s profile: HTTP #{response.status}" unless response.success?

      url = Yggdrasil::Client.skin_url(response.json) or return nil
      uri = URI(url)
      raise BadResponseError, "Mojang sent a skin from #{uri.host}, not #{SKIN_HOST}" unless uri.host == SKIN_HOST && uri.path.start_with?("/texture/")

      "https://#{SKIN_HOST}#{uri.path}"
    rescue URI::Error
      raise BadResponseError, "Mojang sent a skin address that can't be read"
    end
  end
end
