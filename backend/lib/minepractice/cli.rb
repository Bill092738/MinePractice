# frozen_string_literal: true

require "json"
require "optparse"
require_relative "api"
require_relative "errors"
require_relative "server"
require_relative "version"

module MinePractice
  # The `mp` command line. Returns an exit status instead of exiting, so tests
  # can call it directly.
  class CLI
    USAGE = <<~TEXT
      Usage: mp <command> [options]

      Commands:
        versions [--type TYPE | --all] [--json]   List Minecraft versions (default: releases)
        install VERSION                            Download everything VERSION needs, including Java
        launch VERSION [--name NAME] [--memory MB] Install if needed, then play (offline account)
        paths [--json]                             Show where the launcher keeps its data
        serve                                      Speak the JSON-lines protocol on stdin/stdout
        version                                    Print the backend version
        help                                       Show this message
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
      options = { "player_name" => "Player" }
      OptionParser.new do |o|
        o.on("--name NAME") { |n| options["player_name"] = n }
        o.on("--memory MB", Integer) { |m| options["memory_mb"] = m }
      end.parse!(args)
      id = args.shift or return usage_error("launch needs a version, e.g. `mp launch 1.21.4`")

      reporter = Reporter.new(@out, @err)
      result = @api.call("game.launch", options.merge("version" => id), reporter)
      reporter.done
      @err.puts("Minecraft exited with code #{result[:exit_code] || "signal #{result[:signal]}"}. Log: #{result[:log_file]}")
      result[:exit_code].to_i.zero? ? 0 : 1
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
