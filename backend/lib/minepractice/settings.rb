# frozen_string_literal: true

require_relative "download_source"
require_relative "errors"
require_relative "json_file"
require_relative "offline_account"

module MinePractice
  # The launcher's settings, kept in settings.json in the data dir. Every
  # setting has a default, so a missing or damaged file just means defaults.
  # Keys this version doesn't know (from a newer launcher) are kept as they are.
  class Settings
    DEFAULTS = {
      "player_name" => "Player",
      "memory_mb" => 2048,
      "jvm_args" => "",
      "download_source" => DownloadSource::MOJANG.name,
      "language" => "en",
    }.freeze

    # Languages the UI is translated into. Only the UI uses this setting.
    LANGUAGES = %w[en zh-CN].freeze

    MEMORY_RANGE = (512..65_536)

    def self.load(path)
      saved = JsonFile.read(path)
      new(saved.is_a?(Hash) ? saved : {})
    end

    # +values+ as read from the file. Values that are no longer valid fall
    # back to their default, so a hand-edited file can't stop the launcher.
    def initialize(values)
      @values = DEFAULTS.merge(values) do |key, default, value|
        valid?(key, value) ? value : default
      end.freeze
    end

    def player_name = @values["player_name"]
    def memory_mb = @values["memory_mb"]
    def jvm_args = @values["jvm_args"]
    def download_source = DownloadSource.named(@values["download_source"])

    def jvm_argument_list = Settings.split_arguments(jvm_args)

    # Splits a command-line string at spaces. Single or double quotes group
    # words with spaces. Backslashes are kept as they are, so Windows paths
    # work. Raises ArgumentError for an unmatched quote.
    def self.split_arguments(text)
      args = []
      current = nil
      quote = nil
      text.each_char do |c|
        if quote
          c == quote ? quote = nil : current << c
        elsif c == '"' || c == "'"
          quote = c
          current ||= +""
        elsif c.match?(/\s/)
          args << current if current
          current = nil
        else
          (current ||= +"") << c
        end
      end
      raise ArgumentError, "a #{quote} quote is never closed" if quote

      args << current if current
      args
    end

    # A copy with +changes+ (String keys) applied. Raises InvalidRequestError
    # for unknown keys or invalid values.
    def update(changes)
      changes.each do |key, value|
        raise InvalidRequestError, "unknown setting #{key.inspect}" unless DEFAULTS.key?(key)

        check!(key, value)
      end
      Settings.new(@values.merge(changes))
    end

    def save(path) = JsonFile.write(path, @values)

    # What the protocol sends: the known settings only.
    def to_h = @values.slice(*DEFAULTS.keys).transform_keys(&:to_sym)

    private

    def valid?(key, value)
      check!(key, value)
      true
    rescue InvalidRequestError
      false
    end

    def check!(key, value)
      case key
      when "player_name" then OfflineAccount.new(value)
      when "memory_mb"
        unless value.is_a?(Integer) && MEMORY_RANGE.cover?(value)
          raise InvalidRequestError, "Memory (memory_mb) must be a whole number of MB between 512 and 65536"
        end
      when "jvm_args"
        raise InvalidRequestError, "\"jvm_args\" must be a string" unless value.is_a?(String)

        begin
          Settings.split_arguments(value)
        rescue ArgumentError => e
          raise InvalidRequestError, "The extra Java arguments (jvm_args) can't be read: #{e.message}"
        end
      when "language"
        raise InvalidRequestError, "\"language\" must be one of #{LANGUAGES.join(', ')}" unless LANGUAGES.include?(value)
      when "download_source"
        unless DownloadSource::NAMES.include?(value)
          raise InvalidRequestError, "\"download_source\" must be one of #{DownloadSource::NAMES.join(', ')}"
        end
      end
    end
  end
end
