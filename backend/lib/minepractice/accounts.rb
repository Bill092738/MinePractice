# frozen_string_literal: true

require "digest"
require "time"
require_relative "errors"
require_relative "json_file"
require_relative "microsoft"
require_relative "yggdrasil"

module MinePractice
  # A Microsoft or skin-server account: one player (profile) on one server,
  # with the tokens that let it play. The password is never kept.
  #
  # +method+ is "password" (Yggdrasil's authserver: access and client token)
  # "browser" (Yggdrasil Connect: access and refresh token, client id) or
  # "microsoft" (a Minecraft access token, and Microsoft's refresh token).
  Account = Data.define(:id, :server, :server_name, :method, :username, :profile_id, :profile_name,
                        :access_token, :client_token, :refresh_token, :expires_at, :client_id, :issuer,
                        :token_endpoint, :metadata, :added_at) do
    # An account is its server, the name it signs in with and its player
    # (authlib-injector's launcher specification), so the id is made of those.
    def self.id_for(server, username, profile_id) = Digest::SHA1.hexdigest("#{server}\n#{username}\n#{profile_id}")[0, 16]

    def self.from_file(data)
      values = members.to_h { |m| [m, data[m.to_s]] }
      account = new(**values)
      required = %i[id server method profile_id profile_name access_token]
      required.all? { |m| account.public_send(m).is_a?(String) && !account.public_send(m).empty? } ? account : nil
    rescue ArgumentError
      nil
    end

    def microsoft? = method == Microsoft::METHOD

    def to_file = to_h.transform_keys(&:to_s)

    def yggdrasil_server = Yggdrasil::Server.new(server, metadata.is_a?(Hash) ? metadata : {})

    # What the protocol shows: no tokens.
    def to_public
      { id: id, name: profile_name, uuid: profile_id, server: server, server_name: server_name,
        method: method, username: username, added_at: added_at }
    end
  end

  # The accounts, in accounts.json in the data dir, and which one is used to
  # play (none: offline). The file holds tokens in plain text, so on Linux
  # only its owner may read it. Not thread-safe; the Api serializes changes.
  class Accounts
    OFFLINE = "offline"

    def initialize(path)
      @path = path
    end

    # Every account, in the order they were added.
    def all
      list = data["accounts"]
      list.is_a?(Array) ? list.filter_map { |a| a.is_a?(Hash) ? Account.from_file(a) : nil } : []
    end

    # The id of the account used to play, or nil for offline.
    def selected_id
      id = data["selected"]
      id.is_a?(String) && all.any? { |a| a.id == id } ? id : nil
    end

    # The account with this id, or else with this player name. Raises
    # InvalidRequestError if there is none.
    def find(id_or_name)
      list = all
      list.find { |a| a.id == id_or_name } || list.find { |a| a.profile_name == id_or_name } or
        raise InvalidRequestError, "there is no account #{id_or_name.inspect}"
    end

    # Adds +account+, or replaces the one with its id.
    def save(account)
      list = all
      index = list.index { |a| a.id == account.id }
      index ? list[index] = account : list << account
      write(list, data["selected"])
      account
    end

    def remove(id)
      account = find(id)
      selected = selected_id == account.id ? nil : data["selected"]
      write(all.reject { |a| a.id == account.id }, selected)
      account
    end

    # Plays with +id+ from now on; nil or "offline" for offline.
    def select(id)
      id = nil if id == OFFLINE
      account = id && find(id)
      write(all, account&.id)
    end

    private

    def data
      saved = JsonFile.read(@path)
      saved.is_a?(Hash) ? saved : {}
    end

    def write(list, selected)
      JsonFile.write(@path, { "selected" => selected, "accounts" => list.map(&:to_file) }, private: true)
    end
  end
end
