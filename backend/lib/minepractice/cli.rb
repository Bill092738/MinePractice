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
  end
end
