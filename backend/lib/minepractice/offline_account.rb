# frozen_string_literal: true

require "digest"
require_relative "errors"

module MinePractice
  # A player without a Microsoft or skin-server account. Works for singleplayer
  # and for servers in offline mode.
  class OfflineAccount
    NAME_PATTERN = /\A[A-Za-z0-9_]{3,16}\z/

    attr_reader :name

    def initialize(name)
      unless NAME_PATTERN.match?(name.to_s)
        raise InvalidRequestError, "player names are 3 to 16 letters, digits or underscores (got #{name.inspect})"
      end

      @name = name
    end

    # The UUID servers in offline mode give this name: a version 3 UUID of
    # "OfflinePlayer:<name>", the same as Java's UUID.nameUUIDFromBytes. Without dashes,
    # as the game's --uuid argument expects.
    def uuid
      bytes = Digest::MD5.digest("OfflinePlayer:#{name}").bytes
      bytes[6] = (bytes[6] & 0x0f) | 0x30
      bytes[8] = (bytes[8] & 0x3f) | 0x80
      bytes.map { |b| format("%02x", b) }.join
    end

    # Offline accounts have no real token; the game only needs something non-empty.
    def access_token = "0"

    def user_type = "legacy"

    def jvm_arguments = []
  end

  # A Microsoft account as the game is started with it: the game's own way,
  # so nothing has to be added.
  MicrosoftAccount = Data.define(:name, :uuid, :access_token) do
    def self.for(account) = new(name: account.profile_name, uuid: account.profile_id, access_token: account.access_token)

    def user_type = "msa"

    def jvm_arguments = []
  end

  # A skin-server account as the game is started with it: authlib-injector
  # as a Java agent, pointed at the server, with the server's metadata
  # passed along so the game doesn't fetch it again.
  SkinServerAccount = Data.define(:name, :uuid, :access_token, :jvm_arguments) do
    def self.for(account, jar)
      server = account.yggdrasil_server
      new(name: account.profile_name, uuid: account.profile_id, access_token: account.access_token,
          jvm_arguments: ["-javaagent:#{jar}=#{server.api_root}",
                          "-Dauthlibinjector.yggdrasil.prefetched=#{server.prefetched}"])
    end

    # What authlib-injector's launcher specification asks for.
    def user_type = "mojang"
  end
end
