# frozen_string_literal: true

require_relative "platform"
require_relative "rules"
require_relative "version"

module MinePractice
  # Builds the command line that starts Minecraft: the Java executable, JVM
  # options, the main class and the game's arguments, with every ${placeholder}
  # from the version file filled in.
  class LaunchCommand
    # Launcher features the argument rules ask about. None are supported yet.
    FEATURES = {
      is_demo_user: false,
      has_custom_resolution: false,
      has_quick_plays_support: false,
      is_quick_play_singleplayer: false,
      is_quick_play_multiplayer: false,
      is_quick_play_realms: false,
    }.freeze

    # +account+ is an OfflineAccount, a MicrosoftAccount or a SkinServerAccount; its own JVM
    # arguments (authlib-injector's) come first. +extra_jvm_args+ come from
    # the player's settings. They go before the version's own JVM arguments,
    # after -Xmx, so they can override it.
    def initialize(installed:, account:, game_dir:, memory_mb: 2048, extra_jvm_args: [], platform: Platform.current)
      @installed = installed
      @account = account
      @game_dir = game_dir
      @memory_mb = memory_mb
      @extra_jvm_args = extra_jvm_args
      @platform = platform
    end

    def argv
      details = @installed.details
      [@installed.java_path, "-Xmx#{@memory_mb}M", *@account.jvm_arguments, *@extra_jvm_args, *jvm_arguments,
       *logging_argument,
       details.main_class, *game_arguments]
    end

    def classpath
      layout = @installed.layout
      entries = @installed.libraries.filter_map { |lib| lib.artifact && File.join(layout.libraries, lib.artifact.path) }
      entries << layout.client_jar(@installed.details.jar_id)
      entries.join(@platform.classpath_separator)
    end

    private

    def jvm_arguments
      template = @installed.details.jvm_arguments
      if template.nil?
        # Old version files don't list JVM arguments; these are what the official launcher used.
        template = ["-Djava.library.path=${natives_directory}", "-cp", "${classpath}"]
        template.unshift("-XstartOnFirstThread") if @platform.os == "osx"
      end
      # Forge and NeoForge name the client jar as "${version_name}.jar" here, to
      # keep it off the module path. Theirs is the vanilla jar, not one named
      # after the loader's version.
      jar_name = File.basename(@installed.layout.client_jar(@installed.details.jar_id), ".jar")
      expand(template.map { |arg| name_client_jar(arg, jar_name) }, features: {})
    end

    def name_client_jar(arg, jar_name)
      case arg
      when String then arg.gsub("${version_name}.jar") { "#{jar_name}.jar" }
      when Hash then arg.merge("value" => Array(arg["value"]).map { |value| name_client_jar(value, jar_name) })
      else arg
      end
    end

    def game_arguments
      details = @installed.details
      template = details.modern_arguments? ? details.game_arguments : details.legacy_arguments.to_s.split
      expand(template, features: FEATURES)
    end

    def logging_argument
      argument, file = @installed.details.logging
      return [] unless argument

      [argument.gsub("${path}", @installed.layout.log_config(file.path))]
    end

    # Applies each conditional entry's rules, then fills in placeholders.
    def expand(template, features:)
      template.flat_map do |entry|
        if entry.is_a?(String)
          [entry]
        elsif Rules.allows?(entry["rules"], platform: @platform, features: features)
          Array(entry["value"])
        else
          []
        end
      end.map { |arg| substitute(arg) }
    end

    def substitute(arg)
      arg.gsub(/\$\{(\w+)\}/) { variables.fetch(Regexp.last_match(1).to_sym) { Regexp.last_match(0) } }
    end

    def variables
      @variables ||= begin
        details = @installed.details
        layout = @installed.layout
        {
          auth_player_name: @account.name,
          auth_uuid: @account.uuid,
          auth_access_token: @account.access_token,
          auth_session: @account.access_token,
          auth_xuid: "0",
          clientid: "0",
          user_type: @account.user_type,
          user_properties: "{}",
          version_name: details.id,
          version_type: details.type,
          game_directory: @game_dir,
          assets_root: layout.assets,
          game_assets: @installed.asset_index.game_assets_dir(layout),
          assets_index_name: details.asset_index_id,
          natives_directory: layout.natives_dir(details.id),
          library_directory: layout.libraries,
          classpath: classpath,
          classpath_separator: @platform.classpath_separator,
          launcher_name: "MinePractice",
          launcher_version: VERSION,
        }
      end
    end
  end
end
