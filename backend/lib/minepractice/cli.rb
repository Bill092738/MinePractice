# frozen_string_literal: true

require "json"
require "optparse"
require_relative "api"
require_relative "errors"
require_relative "loaders"
require_relative "server"
require_relative "version"

module MinePractice
  # The `mp` command line. Returns an exit status instead of exiting, so tests
  # can call it directly.
  class CLI
    USAGE = <<~TEXT
      Usage: mp <command> [options]

      Commands:
        versions [--type TYPE | --all] [--json]     List Minecraft versions (default: releases)
        install VERSION                              Download everything VERSION needs, including Java
        instances [--json]                           List instances
        instances create VERSION [--name NAME]       Make an instance that plays VERSION
        instances delete INSTANCE                    Delete an instance (and its own game folder, if any)
        instances prepare-mods INSTANCE [--loader fabric|quilt] [--loader-version V]
                  [--on-conflict keep-both|replace|skip]
                                                     Install a mod loader (default Fabric, its latest version);
                                                     an instance on the shared folder gets its own, with its worlds
        instances remove-loader INSTANCE             Remove the mod loader (the instance keeps its folder)
        loaders VERSION [--json]                     List the Fabric and Quilt versions for a Minecraft version
        launch INSTANCE [--name NAME] [--memory MB]  Install if needed, then play (offline account NAME)
        launch INSTANCE --account ACCOUNT            Play with a skin-server account (or "offline")
        accounts [--json]                            List skin-server accounts (* plays)
        accounts add [SERVER] --user NAME [--profile PLAYER]
                                                     Sign in to SERVER (default LittleSkin); asks for the password
        accounts add [SERVER] --browser              Sign in through the browser, where the server offers it
        accounts use ACCOUNT                         Play with ACCOUNT, or "offline"
        accounts remove ACCOUNT                      Sign out and forget ACCOUNT
        settings [--json]                            Show the settings
        settings set KEY VALUE                       Change a setting
        servers INSTANCE [--json]                    List the servers in INSTANCE's multiplayer list, with their status
        ping ADDRESS [--json]                        Show a server's status (MOTD, players, version)
        paths [--json]                               Show where the launcher keeps its data
        serve                                        Speak the JSON-lines protocol on stdin/stdout
        version                                      Print the backend version
        help                                         Show this message

      INSTANCE is an instance's id or name, ACCOUNT an account's id or player
      name. Without --name, --account and --memory, launch uses the settings
      and the account chosen with `accounts use`.
    TEXT

    def initialize(api: Api.new, out: $stdout, err: $stderr, input: $stdin)
      @api = api
      @out = out
      @err = err
      @input = input
    end

    def run(argv)
      args = argv.dup
      command = args.shift
      case command
      when "versions" then versions(args)
      when "install" then install(args)
      when "launch" then launch(args)
      when "instances" then instances(args)
      when "loaders" then loaders(args)
      when "accounts" then accounts(args)
      when "settings" then settings(args)
      when "servers" then servers(args)
      when "ping" then ping(args)
      when "paths" then paths(args)
      when "serve" then serve
      when "version", "--version", "-v" then say(VERSION)
      when nil, "help", "--help", "-h" then say(USAGE)
      else usage_error("unknown command #{command.inspect}")
      end
    rescue OptionParser::ParseError => e
      usage_error(e.message)
    rescue Error => e
      @err.puts("mp: #{e.message}")
      1
    end

    private

    def versions(args)
      options = { type: "release", json: false }
      OptionParser.new do |o|
        o.on("--type TYPE", VersionManifest::TYPES) { |t| options[:type] = t }
        o.on("--all") { options[:type] = nil }
        o.on("--json") { options[:json] = true }
      end.parse!(args)

      data = @api.call("versions.list", options[:type] ? { "type" => options[:type] } : {})
      return print_json(data) if options[:json]

      latest = data[:latest].values
      data[:versions].each do |v|
        mark = latest.include?(v[:id]) ? "  (latest)" : ""
        @out.puts(format("%-24s %-10s %s%s", v[:id], v[:type], v[:release_time][0, 10], mark))
      end
      0
    end

    def install(args)
      id = args.shift or return usage_error("install needs a version, e.g. `mp install 1.21.4`")
      reporter = Reporter.new(@out, @err)
      result = @api.call("version.install", { "id" => id }, reporter)
      reporter.done
      @out.puts("Installed #{result[:id]} (Java: #{result[:java]})")
      0
    end

    def launch(args)
      options = {}
      OptionParser.new do |o|
        o.on("--name NAME") do |n|
          options["player_name"] = n
          options["account"] ||= "offline"
        end
        o.on("--account ACCOUNT") { |a| options["account"] = a }
        o.on("--memory MB", Integer) { |m| options["memory_mb"] = m }
      end.parse!(args)
      id = args.shift or return usage_error("launch needs an instance, e.g. `mp launch 1.21.4`")

      reporter = Reporter.new(@out, @err)
      result = @api.call("game.launch", options.merge("instance" => id), reporter)
      reporter.done
      @err.puts("Minecraft exited with code #{result[:exit_code] || "signal #{result[:signal]}"}. Log: #{result[:log_file]}")
      result[:exit_code].to_i.zero? ? 0 : 1
    end

    def instances(args)
      case args.first
      when "create" then create_instance(args.drop(1))
      when "delete"
        id = args[1] or return usage_error("instances delete needs an instance")
        deleted = @api.call("instances.delete", { "id" => id })
        say("Deleted #{deleted[:name]}")
      when "prepare-mods" then prepare_mods(args.drop(1))
      when "remove-loader"
        id = args[1] or return usage_error("instances remove-loader needs an instance")
        updated = @api.call("instances.update", { "id" => id, "loader" => nil })
        say("Removed the mod loader from #{updated[:name]}; it still plays in #{updated[:game_dir]}")
      else list_instances(args)
      end
    end

    def list_instances(args)
      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      data = @api.call("instances.list")
      return print_json(data) if json
      return say("No instances yet. Make one with `mp instances create VERSION`.") if data[:instances].empty?

      data[:instances].each do |i|
        version = i[:loader] ? "#{i[:version]} (#{i[:loader]['name']})" : i[:version]
        @out.puts(format("%-20s %-24s %-12s %s", i[:id], i[:name], version, i[:game_dir]))
      end
      0
    end

    def loaders(args)
      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      version = args.shift or return usage_error("loaders needs a Minecraft version, e.g. `mp loaders 1.21.4`")
      data = @api.call("loaders.list", { "minecraft" => version })
      return print_json(data) if json

      @err.puts("(no connection: these are the lists saved last time)") if data[:cached]
      data[:loaders].each do |l|
        next @out.puts("#{l[:name]}: #{l[:reason]}") unless l[:available]

        newest = l[:versions].first(5).map { |b| b[:stable] ? b[:version] : "#{b[:version]} (beta)" }
        @out.puts("#{l[:name]}: latest #{l[:latest]}; #{l[:versions].size} versions, newest #{newest.join(', ')}")
      end
      0
    end

    CONFLICTS = { "keep-both" => "keep_both", "replace" => "replace", "skip" => "skip" }.freeze

    def prepare_mods(args)
      options = { loader: "fabric" }
      OptionParser.new do |o|
        o.on("--loader LOADER", Loaders::IDS) { |l| options[:loader] = l }
        o.on("--loader-version VERSION") { |v| options[:version] = v }
        o.on("--on-conflict ANSWER", CONFLICTS.keys) { |c| options[:conflict] = CONFLICTS.fetch(c) }
      end.parse!(args)
      id = args.shift or return usage_error("instances prepare-mods needs an instance")

      list = @api.call("instances.list")[:instances]
      instance = list.find { |i| i[:id] == id } || list.find { |i| i[:name] == id } or
        raise InvalidRequestError, "there is no instance #{id.inspect}"
      resolutions = {}
      unless instance[:loader] || instance[:folder] != "shared"
        plan = @api.call("instances.folder_plan", { "id" => instance[:id], "folder" => "own" })
        conflicts = plan[:worlds].select { |w| w[:conflict] }.map { |w| w[:name] }
        if conflicts.any? && options[:conflict].nil?
          @err.puts("#{instance[:name]}'s own folder already has worlds called #{conflicts.join(', ')}.",
                    "Say what to do with them: --on-conflict keep-both, replace (the old one is kept " \
                    "in minepractice-backups) or skip.")
          return 1
        end
        resolutions = conflicts.to_h { |name| [name, options[:conflict]] }
      end

      params = { "id" => instance[:id], "loader" => options[:loader], "resolutions" => resolutions,
                 "operation" => "cli-#{Process.pid}" }
      params["loader_version"] = options[:version] if options[:version]
      reporter = Reporter.new(@out, @err)
      result = with_cancel_on_interrupt(params["operation"]) { @api.call("instances.prepare_mods", params, reporter) }
      reporter.done
      updated = result[:instance]
      result[:backups].each { |b| @err.puts("Replaced #{b[:world]}; the old one is in #{b[:path]}") }
      result[:renamed].each { |from, to| @err.puts("Copied #{from} as #{to}") }
      say("#{updated[:name]} has #{updated[:loader]['name']} and plays in #{updated[:game_dir]}. " \
          "Put mods in its mods folder.")
    end

    # Ctrl+C cancels the operation instead of ending mp in the middle of it.
    def with_cancel_on_interrupt(operation)
      api = @api
      previous = trap("INT") { Thread.new { api.call("operations.cancel", { "operation" => operation }) } }
      yield
    ensure
      trap("INT", previous || "DEFAULT")
    end

    def create_instance(args)
      options = {}
      OptionParser.new { |o| o.on("--name NAME") { |n| options["name"] = n } }.parse!(args)
      version = args.shift or return usage_error("instances create needs a version, e.g. `mp instances create 1.21.4`")
      created = @api.call("instances.create", options.merge("version" => version))
      say("Created #{created[:name]} (id #{created[:id]}, Minecraft #{created[:version]})")
    end

    def accounts(args)
      case args.first
      when "add" then add_account(args.drop(1))
      when "use"
        id = args[1] or return usage_error("accounts use needs an account, or \"offline\"")
        id = find_account(id) unless id == "offline"
        @api.call("accounts.select", { "id" => id })
        say(id == "offline" ? "Playing offline" : "Playing as #{account_name(id)}")
      when "remove"
        id = find_account(args[1] || (return usage_error("accounts remove needs an account")))
        name = account_name(id)
        @api.call("accounts.remove", { "id" => id })
        say("Signed out and removed #{name}")
      else list_accounts(args)
      end
    end

    def list_accounts(args)
      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      data = @api.call("accounts.list")
      return print_json(data) if json
      return say("No accounts: playing offline. Add one with `mp accounts add --user NAME`.") if data[:accounts].empty?

      @out.puts(format("%s %-18s %-16s %s", data[:selected].nil? ? "*" : " ", "offline", "", "(a name of your choice)"))
      data[:accounts].each do |a|
        @out.puts(format("%s %-18s %-16s %s", a[:selected] ? "*" : " ", a[:id], a[:name], a[:server_name]))
      end
      0
    end

    def add_account(args)
      options = { browser: false }
      OptionParser.new do |o|
        o.on("--user NAME") { |n| options[:user] = n }
        o.on("--profile PLAYER") { |p| options[:profile] = p }
        o.on("--browser") { options[:browser] = true }
      end.parse!(args)
      server = args.shift || "littleskin"
      return add_account_in_browser(server) if options[:browser]
      return usage_error("accounts add needs --user NAME (or --browser)") unless options[:user]

      password = read_password
      params = { "server" => server, "username" => options[:user], "password" => password }
      result = @api.call("accounts.login", params)
      if (profiles = result[:profiles])
        wanted = options[:profile] && profiles.find { |p| [p["id"], p["name"]].include?(options[:profile]) }
        unless wanted
          @err.puts("#{options[:user]} has several players. Choose one with --profile:", *profiles.map { |p| "  #{p['name']}" })
          return 1
        end
        result = @api.call("accounts.login", params.merge("profile" => wanted["id"]))
      end
      say("Signed in as #{result[:account][:name]} on #{result[:account][:server_name]}; it plays from now on")
    end

    def add_account_in_browser(server)
      shower = Object.new
      err = @err
      shower.define_singleton_method(:progress) { |**| nil }
      shower.define_singleton_method(:event) do |name, **data|
        next unless name == "device_code"

        err.puts("Open #{data[:verification_uri_complete] || data[:verification_uri]}",
                 "and enter the code #{data[:user_code]}. Waiting...")
      end
      account = @api.call("accounts.login_browser", { "server" => server }, shower)[:account]
      say("Signed in as #{account[:name]} on #{account[:server_name]}; it plays from now on")
    end

    # Reads a password without showing it, if the input is a terminal.
    def read_password
      if @input.respond_to?(:tty?) && @input.tty?
        require "io/console"
        @err.print("Password: ")
        password = @input.noecho(&:gets)
        @err.puts
      else
        password = @input.gets
      end
      password.to_s.chomp
    end

    def find_account(id_or_name)
      list = @api.call("accounts.list")[:accounts]
      account = list.find { |a| a[:id] == id_or_name } || list.find { |a| a[:name] == id_or_name }
      account ? account[:id] : raise(InvalidRequestError, "there is no account #{id_or_name.inspect}")
    end

    def account_name(id)
      account = @api.call("accounts.list")[:accounts].find { |a| a[:id] == id }
      "#{account[:name]} (#{account[:server_name]})"
    end

    def settings(args)
      if args.first == "set"
        key, value = args[1], args[2]
        return usage_error("settings set needs a KEY and a VALUE") unless key && value

        value = Integer(value, exception: false) || value if key == "memory_mb"
        @api.call("settings.set", { key => value })
        return say("#{key} = #{value}")
      end

      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      data = @api.call("settings.get")
      return print_json(data) if json

      data.each { |key, value| @out.puts("#{key}: #{value}") }
      0
    end

    def servers(args)
      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      id = args.shift or return usage_error("servers needs an instance, e.g. `mp servers 1.21.4`")
      data = @api.call("servers.list", { "instance" => id })
      return print_json(data) if json
      return say("No servers in #{data[:file]} yet: add some in the game's Multiplayer screen.") if data[:servers].empty?

      # Pinged all at once: each one can take seconds if the server is down.
      rows = data[:servers].map { |s| Thread.new { [s, ping_line(s["address"])] } }.map(&:value)
      rows.each { |s, line| @out.puts(format("%-24s %-28s %s", s["name"], s["address"], line)) }
      0
    end

    def ping(args)
      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      address = args.shift or return usage_error("ping needs a server address, e.g. `mp ping mc.example.com`")
      return print_json(@api.call("server.ping", { "address" => address })) if json

      status = @api.call("server.ping", { "address" => address })
      @out.puts("#{status['host']}:#{status['port']}", status_line(status), *status["motd"].to_s.lines.map(&:chomp))
      0
    end

    def ping_line(address)
      status_line(@api.call("server.ping", { "address" => address }))
    rescue Error => e
      "unreachable: #{e.message}"
    end

    def status_line(status)
      players = status["players"] || {}
      "#{players['online']}/#{players['max']} players, #{status['version']}, #{status['latency_ms']} ms"
    end

    def paths(args)
      json = false
      OptionParser.new { |o| o.on("--json") { json = true } }.parse!(args)
      data = @api.call("paths")
      return print_json(data) if json

      data.each { |name, path| @out.puts("#{name}: #{path}") }
      0
    end

    def serve
      Server.new(api: @api, input: @input, output: @out, log: @err).run
      0
    end

    def print_json(data)
      say(JSON.pretty_generate(data))
    end

    def say(text)
      @out.puts(text)
      0
    end

    def usage_error(message)
      @err.puts("mp: #{message}", "", USAGE)
      2
    end

    # Shows a request's events in the terminal: progress on one updating line
    # of stderr, game log lines on stdout.
    class Reporter
      MB = 1024.0 * 1024

      def initialize(out, err)
        @out = out
        @err = err
        @status_shown = false
      end

      def progress(stage:, **data)
        text = if stage == "downloading"
                 format("Downloading: %d/%d files, %.1f/%.1f MB", data[:files_done], data[:files_total],
                        data[:bytes_done] / MB, data[:bytes_total] / MB)
               elsif stage == "copying"
                 format("Copying worlds: %d/%d files, %.1f/%.1f MB", data[:files_done], data[:files_total],
                        data[:bytes_done] / MB, data[:bytes_total] / MB)
               else
                 "#{stage.capitalize}..."
               end
        status(text)
      end

      def event(name, **data)
        case name
        when "progress" then progress(**data)
        when "started"
          done
          @err.puts("Started Minecraft (pid #{data[:pid]})")
        when "log"
          done
          @out.puts(format_log(data))
        end
      end

      # Ends the status line so later output starts on a fresh line.
      def done
        @err.puts if @status_shown
        @status_shown = false
      end

      private

      def status(text)
        if @err.respond_to?(:tty?) && @err.tty?
          @err.print("\r\e[K#{text}")
          @status_shown = true
        else
          @err.puts(text)
        end
      end

      def format_log(entry)
        return entry[:message] unless entry[:level]

        time = entry[:time] ? Time.iso8601(entry[:time]).localtime.strftime("%H:%M:%S") : "--:--:--"
        "[#{time}] [#{entry[:thread]}/#{entry[:level]}]: #{entry[:message]}"
      end
    end
  end
end
