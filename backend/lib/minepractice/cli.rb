# frozen_string_literal: true

require "json"
require "optparse"
require_relative "api"
require_relative "errors"
require_relative "loaders"
require_relative "paths"
require_relative "server"
require_relative "version"
require_relative "cli/commands"
require_relative "cli/completion"
require_relative "cli/console"
require_relative "cli/help"
require_relative "cli/path_setup"
require_relative "cli/picker"
require_relative "cli/suggest"
require_relative "cli/text"

module MinePractice
  # The `mp` command line. Returns an exit status instead of exiting, so tests
  # can call it directly: 0 when it worked, 1 when it couldn't be done, 2 when
  # the command line itself was wrong.
  #
  # Results go to stdout; progress, questions, warnings and errors to stderr.
  # Every command is described in CLI::Commands, which the parser, the help,
  # the suggestions and the shell completions all read.
  class CLI
    # The command line was wrong. +command+ is the one whose usage helps.
    class UsageError < StandardError
      attr_reader :command, :hint

      def initialize(message, command: nil, hint: nil)
        super(message)
        @command = command
        @hint = hint
      end
    end

    # The player cancelled a question; the picker already said so.
    class Cancelled < StandardError; end

    # Commands that never ask about PATH afterwards.
    QUIET = %w[serve completions __complete __refresh-shim].freeze

    def initialize(api: Api.new, out: $stdout, err: $stderr, input: $stdin, env: ENV, console: nil, keys: nil,
                   windows_path: nil)
      @api = api
      @out = out
      @err = err
      @input = input
      @env = env
      @given_console = console
      @keys = keys
      @windows_path = windows_path
    end

    def run(argv)
      args = argv.dup
      globals = args.first == "__complete" ? {} : extract_globals(args)
      setup(globals)
      status = dispatch(args)
      offer_path_setup(args.first) if status.zero?
      status
    rescue UsageError => e
      usage_error(e)
    rescue Cancelled
      1
    rescue Error => e
      @err.puts("#{@err_style.paint('mp:', :red, :bold)} #{@text.describe(e)}")
      1
    end

    private

    # --- Setting up ------------------------------------------------------

    # Options for every command, wherever they are (up to a --): --lang and
    # --no-color. Taken out before the command's own options are read.
    def extract_globals(args)
      globals = {}
      index = 0
      while index < args.size
        arg = args[index]
        break if arg == "--"

        if arg == "--no-color"
          globals[:no_color] = true
          args.delete_at(index)
        elsif arg == "--lang" || arg.start_with?("--lang=")
          value = arg == "--lang" ? args.delete_at(index + 1) : arg.delete_prefix("--lang=")
          args.delete_at(index)
          globals[:lang] = language_flag(value)
        else
          index += 1
        end
      end
      globals
    end

    def language_flag(value)
      @text ||= Text.new(:en)
      @err_style ||= Style.new(false)
      case value.to_s.downcase
      when "en", /\Aen[-_]/ then :en
      when "zh", /\Azh[-_]/ then :zh
      when "" then raise UsageError, @text[:needs_value, option: "--lang", example: "--lang zh"]
      else raise UsageError, @text[:bad_value, option: "--lang", value: value.inspect, values: "en, zh"]
      end
    end

    def setup(globals)
      @text = Text.new(Text.detect(flag: globals[:lang], env: @env, saved: saved_language))
      @console = @given_console || Console.new(input: @input, out: @out, err: @err, env: @env,
                                               color: !globals[:no_color])
      @style = @console.style(@out)
      @err_style = @console.style(@err)
    end

    # The language chosen in the launcher's window, which matters where the
    # environment names none (Windows, usually).
    def saved_language
      return nil if %w[LC_ALL LC_MESSAGES LANG].any? { |k| @env[k] && !@env[k].empty? }

      @api.call("settings.get")[:language]
    rescue StandardError
      nil
    end

    # --- Finding the command ---------------------------------------------

    def dispatch(args)
      return say(help.top) if args.empty?
      if args.take_while { |a| a != "--" }.any? { |a| help_flag?(a) }
        return show_help(args.reject { |a| help_flag?(a) || a.start_with?("-") }, strict: false)
      end

      case args.first
      when "--version", "-v" then return say(VERSION)
      when "help" then return show_help(args.drop(1))
      end

      command = Commands.find(args.first) || unknown_command(args.first)
      return run_command(command, args.drop(1)) unless command.group?

      word = args[1]
      return run_command(command.default_subcommand, args.drop(1)) if word.nil? || word.start_with?("-")

      sub = command.subcommand(word) || unknown_subcommand(command, word)
      run_command(sub, args.drop(2))
    end

    def help_flag?(arg) = %w[--help -h].include?(arg)

    def unknown_command(word)
      candidates = Commands.visible.map(&:name)
      hint = word.start_with?("-") ? nil : Suggest.closest(word, candidates)
      hint = @text[:did_you_mean, suggestion: "mp #{hint}"] if hint
      raise UsageError.new(@text[:unknown_command, command: word], hint: hint || @text[:see_help])
    end

    def unknown_subcommand(command, word)
      hint = Suggest.closest(word, command.subcommands.map(&:name))
      raise UsageError.new(@text[:unknown_subcommand, command: command.name, sub: word],
                           command: command, hint: hint && @text[:did_you_mean, suggestion: "mp #{command.name} #{hint}"])
    end

    # `mp help WORDS` must name a command exactly; `mp launch x --help`
    # shows launch's help whatever else is on the line.
    def show_help(words, strict: true)
      return say(help.top) if words.empty?

      command, used = Commands.resolve(words)
      if command.nil? || command.hidden || (strict && used < words.size)
        bad = command.nil? ? words.first : words[used]
        candidates = command&.group? ? command.subcommands.map(&:name) : Commands.visible.map(&:name)
        hint = Suggest.closest(bad, candidates)
        hint &&= @text[:did_you_mean, suggestion: "mp help #{[*command&.path&.take(used), hint].join(' ')}"]
        raise UsageError.new(@text[:no_help, command: words.join(" ").inspect], hint: hint || @text[:see_help])
      end
      say(help.command(command))
    end

    def help = Help.new(@text, @style)

    # --- Reading a command's options ---------------------------------------

    HANDLERS = {
      "launch" => :launch, "install" => :install, "versions" => :versions,
      "instances list" => :list_instances, "instances create" => :create_instance,
      "instances delete" => :delete_instance, "instances prepare-mods" => :prepare_mods,
      "instances remove-loader" => :remove_loader, "instances prepare-shaders" => :prepare_shaders,
      "instances remove-shader" => :remove_shader, "loaders" => :loaders, "shaders" => :shaders,
      "mods list" => :list_mods, "mods search" => :search_mods, "mods add" => :add_mod, "mods enable" => :enable_mod,
      "mods disable" => :disable_mod, "mods remove" => :remove_mod, "modpacks search" => :search_modpacks,
      "modpacks import" => :import_modpack,
      "accounts list" => :list_accounts, "accounts add" => :add_account, "accounts use" => :use_account,
      "accounts remove" => :remove_account, "settings show" => :show_settings, "settings set" => :set_setting,
      "servers" => :servers, "ping" => :ping, "paths" => :paths, "completions" => :completions,
      "serve" => :serve, "version" => :version, "__complete" => :complete, "__refresh-shim" => :refresh_shim
    }.freeze

    def run_command(command, args)
      if command.name == "__complete"
        @command = command
        return complete({}, args)
      end

      @command = command
      options, positional = parse(command, args)
      if positional.size > command.args.size
        extra = positional.drop(command.args.size).join(" ")
        message = if command.args.empty? then @text[:no_arguments, command: command.full_name, extra: extra]
                  else @text[:too_many, command: command.full_name, count: command.args.join(" "), extra: extra]
                  end
        raise UsageError.new(message, command: command)
      end
      send(HANDLERS.fetch(command.full_name), options, positional)
    end

    def parse(command, args)
      options = {}
      parser = OptionParser.new
      parser.base.long.clear # no built-in --help, --version or completion options: mp has its own
      parser.require_exact = true
      command.options.each do |o|
        spec = o.switch? ? o.flags : o.flags.map { |f| "#{f} #{o.arg}" }
        spec << o.values if o.values
        parser.on(*spec) { |value| options[o.key] = o.switch? ? true : value }
      end
      positional = parser.parse(args)
      [options, positional]
    rescue OptionParser::ParseError => e
      raise option_error(command, e)
    end

    def option_error(command, error)
      flag = error.args.first.to_s.split("=").first
      option = command.option(flag)
      message = case error
                when OptionParser::MissingArgument
                  @text[:needs_value, option: flag, example: option_example(option)]
                when OptionParser::InvalidArgument
                  value = error.args.last.to_s.sub(/\A#{Regexp.escape(flag)}=?/, "")
                  return bad_value_error(command, option, value) if option
                  @text[:unknown_option, command: command.full_name, option: flag]
                when OptionParser::AmbiguousOption, OptionParser::InvalidOption
                  @text[:unknown_option, command: command.full_name, option: flag]
                else error.message
                end
      hint = Suggest.closest(flag, command.options.flat_map(&:flags) + %w[--lang --no-color --help])
      UsageError.new(message, command: command, hint: hint && @text[:did_you_mean, suggestion: hint])
    end

    def bad_value_error(command, option, value)
      if option.values == Integer
        return UsageError.new(@text[:bad_number, option: option.long, example: option_example(option)], command: command)
      end

      values = option.values.map(&:to_s)
      hint = Suggest.closest(value, values)
      UsageError.new(@text[:bad_value, option: option.long, value: value.inspect, values: @text.list(values, :or)],
                     command: command, hint: hint && @text[:did_you_mean, suggestion: "#{option.long} #{hint}"])
    end

    def option_example(option)
      return "" unless option

      value = if option.values.is_a?(Array) then option.values.first
              elsif option.values == Integer then "4096"
              else option.arg
              end
      "#{option.long} #{value}"
    end

    # --- Arguments, asked for in a terminal --------------------------------

    def example = @command.examples.first&.first || "mp #{@command.full_name}"

    def picker = Picker.new(@console, @text, keys: @keys)

    def instance_arg(positional)
      return positional.first if positional.first
      unless @console.interactive?
        raise UsageError.new(@text[:needs_instance, command: @command.full_name, example: example], command: @command)
      end

      list = @api.call("instances.list")[:instances]
      if list.empty?
        @err.puts(@style.commands(@text[:no_instances]))
        raise Cancelled
      end
      index = picker.choose(@text[:choose_instance], list.map { |i| instance_row(i) }, labels: list.map { |i| i[:name] })
      index ? list[index][:id] : raise(Cancelled)
    end

    def account_arg(positional)
      return positional.first if positional.first
      unless @console.interactive?
        raise UsageError.new(@text[:needs_account, command: @command.full_name, example: example], command: @command)
      end

      data = @api.call("accounts.list")
      ids = [@command.name == "use" ? "offline" : nil, *data[:accounts].map { |a| a[:id] }].compact
      rows = account_rows(data, offline: @command.name == "use")
      labels = ids.map { |id| id == "offline" ? @text[:playing_offline] : data[:accounts].find { |a| a[:id] == id }[:name] }
      index = picker.choose(@text[:choose_account], rows, labels: labels)
      index ? ids[index] : raise(Cancelled)
    end

    def instance_row(i)
      version = i[:loader] ? "#{i[:version]} (#{i[:loader]['name']})" : i[:version]
      format("%-20s %-24s %-12s %s", i[:id], i[:name], version, i[:game_dir])
    end

    def account_rows(data, offline: true)
      rows = data[:accounts].map do |a|
        format("%s %-18s %-16s %s", a[:selected] ? "*" : " ", a[:id], a[:name], a[:server_name])
      end
      offline ? [format("%s %-18s %-16s %s", data[:selected].nil? ? "*" : " ", "offline", "", @text[:offline_row]), *rows] : rows
    end

    # --- The commands -------------------------------------------------------

    def versions(options, _positional)
      type = options[:all] ? nil : options.fetch(:type, "release")
      data = @api.call("versions.list", type ? { "type" => type } : {})
      return print_json(data) if options[:json]

      latest = data[:latest].values
      data[:versions].each do |v|
        mark = latest.include?(v[:id]) ? "  #{@style.green(@text[:latest])}" : ""
        @out.puts(format("%-24s %-10s %s%s", v[:id], v[:type], v[:release_time][0, 10], mark))
      end
      0
    end

    def install(_options, positional)
      id = positional.first or
        raise UsageError.new(@text[:needs_version, command: "install", example: example], command: @command)
      reporter = Reporter.new(@out, @err, @console, @text)
      result = @api.call("version.install", { "id" => id }, reporter)
      reporter.done
      say(@text[:installed, id: result[:id], java: result[:java]])
    end

    def launch(options, positional)
      params = {}
      if options[:name]
        params["player_name"] = options[:name]
        params["account"] = "offline"
      end
      params["account"] = options[:account] if options[:account]
      params["memory_mb"] = options[:memory] if options[:memory]
      id = instance_arg(positional)

      reporter = Reporter.new(@out, @err, @console, @text)
      result = @api.call("game.launch", params.merge("instance" => id), reporter)
      reporter.done
      if result[:exit_code]
        @err.puts(@text[:exited, code: result[:exit_code], log: result[:log_file]])
      else
        @err.puts(@text[:exited_signal, signal: result[:signal], log: result[:log_file]])
      end
      result[:exit_code].to_i.zero? && result[:exit_code] ? 0 : 1
    end

    def list_instances(options, _positional)
      data = @api.call("instances.list")
      return print_json(data) if options[:json]
      return say(@style.commands(@text[:no_instances])) if data[:instances].empty?

      data[:instances].each { |i| @out.puts(instance_row(i)) }
      0
    end

    def create_instance(options, positional)
      version = positional.first or
        raise UsageError.new(@text[:needs_version, command: "instances create", example: example], command: @command)
      params = { "version" => version }
      params["name"] = options[:name] if options[:name]
      created = @api.call("instances.create", params)
      say(@text[:created, name: created[:name], id: created[:id], version: created[:version]])
    end

    # Says exactly what goes (the folder, and the worlds in it) and asks
    # first; scripts say --yes instead.
    def delete_instance(options, positional)
      instance = find_instance(instance_arg(positional))
      own = own_folder(instance)
      @err.puts(*deletion_summary(instance, own))
      unless options[:yes]
        unless @console.interactive?
          raise UsageError.new(@text[:delete_needs_yes], command: @command, hint: @text[:delete_anyway, command: "mp instances delete #{instance[:id]} --yes"])
        end

        answer = picker.choose(@text[:delete_ask, name: instance[:name]], [@text[:delete_keep], @text[:delete_yes]])
        unless answer == 1
          @err.puts(@text[:kept])
          return 1
        end
      end
      deleted = @api.call("instances.delete", { "id" => instance[:id] })
      say(@text[own ? :deleted_with_folder : :deleted, name: deleted[:name]])
    end

    def find_instance(id)
      list = @api.call("instances.list")[:instances]
      list.find { |i| i[:id] == id } || list.find { |i| i[:name] == id } or
        raise InvalidRequestError, @text[:no_instance, id: id]
    end

    # The instance's own game folder, which goes with it, if there is one.
    def own_folder(instance)
      dir = Paths::Layout.new(root: @api.call("paths")[:data_dir]).instance_game_dir(instance[:id])
      File.directory?(dir) ? dir : nil
    end

    def deletion_summary(instance, own)
      unless own
        key = instance[:folder] == "custom" ? :delete_custom : :delete_shared
        return [@text[key, name: instance[:name], dir: instance[:game_dir]]]
      end

      saves = File.join(own, "saves")
      worlds = File.directory?(saves) ? Dir.children(saves).select { |w| File.directory?(File.join(saves, w)) }.sort : []
      worlds_line = case worlds.size
                    when 0 then @text[:delete_no_worlds]
                    when 1 then @text[:delete_one_world, names: worlds.first]
                    else @text[:delete_worlds, count: worlds.size, names: @text.list(worlds)]
                    end
      [@style.yellow(@text[:delete_own, name: instance[:name], dir: own]), worlds_line]
    end

    def prepare_mods(options, positional)
      instance = find_instance(instance_arg(positional))
      resolutions = {}
      unless instance[:loader] || instance[:folder] != "shared"
        plan = @api.call("instances.folder_plan", { "id" => instance[:id], "folder" => "own" })
        conflicts = plan[:worlds].select { |w| w[:conflict] }.map { |w| w[:name] }
        answer = options[:on_conflict] && Commands::CONFLICTS.fetch(options[:on_conflict])
        answer ||= ask_conflict(instance, conflicts) if conflicts.any?
        resolutions = conflicts.to_h { |name| [name, answer] }
      end

      params = { "id" => instance[:id], "loader" => options.fetch(:loader, "fabric"), "resolutions" => resolutions,
                 "operation" => "cli-#{Process.pid}" }
      params["loader_version"] = options[:loader_version] if options[:loader_version]
      reporter = Reporter.new(@out, @err, @console, @text)
      result = with_cancel_on_interrupt(params["operation"]) { @api.call("instances.prepare_mods", params, reporter) }
      reporter.done
      updated = result[:instance]
      result[:backups].each { |b| @err.puts(@text[:replaced_world, world: b[:world], path: b[:path]]) }
      result[:renamed].each { |from, to| @err.puts(@text[:copied_as, from: from, to: to]) }
      say(@text[:prepared, name: updated[:name], loader: updated[:loader]["name"], dir: updated[:game_dir]])
    end

    def ask_conflict(instance, conflicts)
      worlds = @text.list(conflicts)
      unless @console.interactive?
        @err.puts(@text[:conflict_needs_answer, name: instance[:name], worlds: worlds])
        raise Cancelled
      end

      answers = %w[keep_both replace skip]
      rows = [@text[:conflict_keep_both], @text[:conflict_replace], @text[:conflict_skip]]
      index = picker.choose(@text[:choose_conflict, name: instance[:name], worlds: worlds], rows)
      index ? answers[index] : raise(Cancelled)
    end

    def remove_loader(_options, positional)
      id = instance_arg(positional)
      updated = @api.call("instances.update", { "id" => id, "loader" => nil })
      say(@text[:removed_loader, name: updated[:name], dir: updated[:game_dir]])
    end

    def prepare_shaders(options, positional)
      instance = find_instance(instance_arg(positional))
      resolutions = {}
      unless instance[:folder] != "shared"
        plan = @api.call("instances.folder_plan", { "id" => instance[:id], "folder" => "own" })
        conflicts = plan[:worlds].select { |w| w[:conflict] }.map { |w| w[:name] }
        answer = options[:on_conflict] && Commands::CONFLICTS.fetch(options[:on_conflict])
        answer ||= ask_conflict(instance, conflicts) if conflicts.any?
        resolutions = conflicts.to_h { |name| [name, answer] }
      end

      params = { "id" => instance[:id], "shader" => options.fetch(:shader, "iris"), "resolutions" => resolutions,
                 "operation" => "cli-#{Process.pid}" }
      params["shader_version"] = options[:shader_version] if options[:shader_version]
      reporter = Reporter.new(@out, @err, @console, @text)
      result = with_cancel_on_interrupt(params["operation"]) { @api.call("instances.prepare_shaders", params, reporter) }
      reporter.done
      updated = result[:instance]
      result[:backups].each { |b| @err.puts(@text[:replaced_world, world: b[:world], path: b[:path]]) }
      result[:renamed].each { |from, to| @err.puts(@text[:copied_as, from: from, to: to]) }
      say(@text[:prepared_shaders, name: updated[:name], shader: updated[:shader]["name"], dir: updated[:game_dir]])
    end

    def remove_shader(_options, positional)
      id = instance_arg(positional)
      updated = @api.call("instances.update", { "id" => id, "shader" => nil })
      say(@text[:removed_shader, name: updated[:name], dir: updated[:game_dir]])
    end

    def list_mods(options, positional)
      instance = find_instance(instance_arg(positional))
      data = @api.call("content.list", { "id" => instance[:id] })
      return print_json(data) if options[:json]

      @err.puts(@err_style.yellow(@text[:mods_offline])) if data[:offline]
      @out.puts(@text[:from_pack, name: data[:pack]["name"], number: data[:pack]["number"]]) if data[:pack]
      return say(@text[:no_mods, name: instance[:name]]) if data[:mods].empty?

      data[:mods].each do |m|
        off = m[:enabled] ? "" : "  #{@style.yellow(@text[:mod_off])}"
        @out.puts(format("%-36s %-24s %s%s", m[:title], m[:number], m[:filename], off))
      end
      0
    end

    def search_mods(options, positional)
      id = positional.first or raise UsageError.new(@text[:needs_instance, command: @command.full_name, example: example], command: @command)
      search(options, "type" => "mod", "query" => positional[1].to_s, "instance" => find_instance(id)[:id])
    end

    def search_modpacks(options, positional)
      search(options, "type" => "modpack", "query" => positional.first.to_s)
    end

    def search(options, params)
      data = @api.call("content.search", params)
      return print_json(data) if options[:json]
      return say(@text[:nothing_found]) if data[:results].empty?

      data[:results].each do |r|
        mark = r[:installed] ? "  #{@style.green(@text[:mod_installed])}" : ""
        @out.puts("#{r[:slug]}  #{r[:title]}#{mark}", "    #{r[:summary]}")
      end
      0
    end

    def mod_args(positional)
      if positional.size < 2
        raise UsageError.new(@text[:needs_mod, command: @command.full_name, example: example], command: @command)
      end

      [find_instance(positional[0]), positional[1]]
    end

    def add_mod(options, positional)
      instance, mod = mod_args(positional)
      params = { "id" => instance[:id], "project" => mod }
      params["version_id"] = options[:mod_version] if options[:mod_version]
      plan = @api.call("content.plan", params)
      return say(@text[:mod_already, mod: mod, name: instance[:name]]) if plan[:additions].empty?

      show_plan(plan)
      more = plan[:additions].size > 1 || plan[:replaced].any?
      if more && !options[:yes] && @console.interactive?
        answer = picker.choose(@text[:add_ask], [@text[:add_yes], @text[:add_no]])
        raise Cancelled if answer.nil?
        unless answer.zero?
          @err.puts(@text[:nothing_changed])
          return 1
        end
      end

      params["operation"] = "cli-#{Process.pid}"
      reporter = Reporter.new(@out, @err, @console, @text)
      done = with_cancel_on_interrupt(params["operation"]) { @api.call("content.install", params, reporter) }
      reporter.done
      say(@text[:mods_added, mods: @text.list(done[:additions].map { |a| a[:title] }), name: instance[:name]])
    end

    def show_plan(plan)
      plan[:additions].each do |a|
        why = a[:needed_by] ? "  #{@text[:needed_by, mod: a[:needed_by]]}" : ""
        @err.puts(format("+ %s %s (%.1f MB)%s", a[:title], a[:number], a[:bytes].to_i / Reporter::MB, why))
      end
      plan[:replaced].each { |r| @err.puts("- #{r[:title]} #{r[:number]}") }
      plan[:kept].each do |k|
        @err.puts(@err_style.yellow(@text[:keeps_version, mod: k[:title], number: k[:number]])) if k[:other_version_wanted]
        @err.puts(@err_style.yellow(@text[:needed_but_off, mod: k[:title]])) unless k[:enabled]
      end
      @err.puts(@text[:goes_well_with, mods: @text.list(plan[:optional].map { |o| o[:title] })]) if plan[:optional].any?
    end

    def enable_mod(_options, positional) = switch_mod(positional, true)
    def disable_mod(_options, positional) = switch_mod(positional, false)

    def switch_mod(positional, enabled)
      instance, mod = mod_args(positional)
      result = @api.call("content.set_enabled", { "id" => instance[:id], "mod" => find_mod(instance, mod), "enabled" => enabled })
      warn_needed(result)
      say(@text[enabled ? :mod_enabled : :mod_disabled, mod: result[:mod][:title]])
    end

    def remove_mod(_options, positional)
      instance, mod = mod_args(positional)
      result = @api.call("content.remove", { "id" => instance[:id], "mod" => find_mod(instance, mod) })
      warn_needed(result)
      say(@text[:mod_removed, mod: result[:mod][:title], name: instance[:name]])
    end

    # Modrinth's short names ("modmenu") work for adding, so they have to
    # work here too; mods are remembered by id.
    def find_mod(instance, name)
      mods = @api.call("content.list", { "id" => instance[:id] })[:mods]
      return name if mods.any? { |m| [m[:project], m[:filename]].include?(name) || m[:title].casecmp?(name) }

      squeeze = ->(text) { text.downcase.gsub(/[^[:alnum:]]/, "") }
      same = mods.select { |m| squeeze.call(m[:title]) == squeeze.call(name) }
      same.size == 1 ? same.first[:filename] : name
    end

    def warn_needed(result)
      return if result[:needed_by].empty?

      @err.puts(@err_style.yellow(@text[:still_needed, mod: result[:mod][:title], mods: @text.list(result[:needed_by])]))
    end

    def import_modpack(options, positional)
      pack = positional.first or
        raise UsageError.new(@text[:needs_pack, command: @command.full_name, example: example], command: @command)
      params = pack.downcase.end_with?(".mrpack") ? { "file" => File.expand_path(pack) } : { "project" => pack }
      params["version_id"] = options[:pack_version] if options[:pack_version]
      params["name"] = options[:name] if options[:name]
      params["optional"] = true if options[:with_optional]
      params["operation"] = "cli-#{Process.pid}"
      reporter = Reporter.new(@out, @err, @console, @text)
      result = with_cancel_on_interrupt(params["operation"]) { @api.call("modpack.import", params, reporter) }
      reporter.done
      about = result[:pack]
      @err.puts(@err_style.yellow(@text[:override_jars, count: about[:override_jars]])) if about[:override_jars].positive?
      if about[:optional].any? && !options[:with_optional]
        @err.puts(@text[:optional_left_out, files: @text.list(about[:optional].map { |o| o[:path] })])
      end
      made = result[:instance]
      say(@text[:imported, name: made[:name], id: made[:id], version: made[:version]])
    end

    # Ctrl+C cancels the operation instead of ending mp in the middle of it.
    def with_cancel_on_interrupt(operation)
      api = @api
      previous = trap("INT") { Thread.new { api.call("operations.cancel", { "operation" => operation }) } }
      yield
    ensure
      trap("INT", previous || "DEFAULT")
    end

    def loaders(options, positional)
      version = positional.first or
        raise UsageError.new(@text[:needs_version, command: "loaders", example: example], command: @command)
      data = @api.call("loaders.list", { "minecraft" => version })
      return print_json(data) if options[:json]

      @err.puts(@err_style.yellow(@text[:cached_loaders])) if data[:cached]
      data[:loaders].each do |l|
        next @out.puts("#{l[:name]}: #{l[:reason]}") unless l[:available]

        newest = l[:versions].first(5).map { |b| b[:stable] ? b[:version] : "#{b[:version]} (#{@text[:beta]})" }
        @out.puts(@text[:loader_line, name: l[:name], latest: l[:latest], count: l[:versions].size,
                                      newest: newest.join(", ")])
      end
      0
    end

    def shaders(options, positional)
      version = positional.first or
        raise UsageError.new(@text[:needs_version, command: "shaders", example: example], command: @command)
      params = { "minecraft" => version }
      params["loader"] = options[:loader] if options[:loader]
      data = @api.call("shaders.list", params)
      return print_json(data) if options[:json]

      @err.puts(@err_style.yellow(@text[:cached_loaders])) if data[:cached]
      data[:shaders].each do |s|
        next @out.puts("#{s[:name]}: #{s[:reason]}") unless s[:available]

        newest = s[:versions].first(5).map { |b| b[:stable] ? b[:version] : "#{b[:version]} (#{@text[:beta]})" }
        @out.puts(@text[:loader_line, name: s[:name], latest: s[:latest], count: s[:versions].size,
                                      newest: newest.join(", ")])
      end
      0
    end

    def list_accounts(options, _positional)
      data = @api.call("accounts.list")
      return print_json(data) if options[:json]
      return say(@style.commands(@text[:no_accounts])) if data[:accounts].empty?

      account_rows(data).each { |row| @out.puts(row.start_with?("*") ? "#{@style.green('*')}#{row[1..]}" : row) }
      0
    end

    def add_account(options, positional)
      server = positional.first || "littleskin"
      return add_account_in_browser("accounts.login_microsoft", {}) if server.casecmp?("microsoft")
      return add_account_in_browser("accounts.login_browser", { "server" => server }) if options[:browser]
      raise UsageError.new(@text[:needs_user], command: @command) unless options[:user]

      password = read_password
      params = { "server" => server, "username" => options[:user], "password" => password }
      result = @api.call("accounts.login", params)
      if (profiles = result[:profiles])
        wanted = options[:profile] && profiles.find { |p| [p["id"], p["name"]].include?(options[:profile]) }
        wanted ||= choose_profile(options[:user], profiles)
        result = @api.call("accounts.login", params.merge("profile" => wanted["id"]))
      end
      say(@text[:signed_in, name: result[:account][:name], server: result[:account][:server_name]])
    end

    def choose_profile(user, profiles)
      unless @console.interactive?
        @err.puts(@text[:several_players, user: user], *profiles.map { |p| "  #{p['name']}" })
        raise Cancelled
      end

      index = picker.choose(@text[:choose_player, user: user], profiles.map { |p| p["name"] })
      index ? profiles[index] : raise(Cancelled)
    end

    def add_account_in_browser(method, params)
      shower = Object.new
      err = @err
      text = @text
      shower.define_singleton_method(:progress) { |**| nil }
      shower.define_singleton_method(:event) do |name, **data|
        next unless name == "device_code"

        err.puts(text[:open_and_enter, uri: data[:verification_uri_complete] || data[:verification_uri],
                                       code: data[:user_code]])
      end
      account = @api.call(method, params, shower)[:account]
      say(@text[:signed_in, name: account[:name], server: account[:server_name]])
    end

    # Reads a password without showing it, if the input is a terminal.
    def read_password
      if Console.tty?(@input)
        require "io/console"
        @err.print(@text[:password])
        password = @input.noecho(&:gets)
        @err.puts
      else
        password = @input.gets
      end
      password.to_s.chomp
    end

    def use_account(_options, positional)
      id = account_arg(positional)
      id = find_account(id) unless id == "offline"
      @api.call("accounts.select", { "id" => id })
      say(id == "offline" ? @text[:playing_offline] : @text[:playing_as, name: account_name(id)])
    end

    def remove_account(_options, positional)
      id = find_account(account_arg(positional))
      name = account_name(id)
      @api.call("accounts.remove", { "id" => id })
      say(@text[:signed_out, name: name])
    end

    def find_account(id_or_name)
      list = @api.call("accounts.list")[:accounts]
      account = list.find { |a| a[:id] == id_or_name } || list.find { |a| a[:name] == id_or_name }
      account ? account[:id] : raise(InvalidRequestError, @text[:no_account, id: id_or_name])
    end

    def account_name(id)
      account = @api.call("accounts.list")[:accounts].find { |a| a[:id] == id }
      "#{account[:name]} (#{account[:server_name]})"
    end

    def show_settings(options, _positional)
      data = @api.call("settings.get")
      return print_json(data) if options[:json]

      data.each { |key, value| @out.puts("#{key}: #{value}") }
      0
    end

    def set_setting(_options, positional)
      key, value = positional
      raise UsageError.new(@text[:needs_key_value], command: @command) unless key && value

      value = Integer(value, exception: false) || value if key == "memory_mb"
      @api.call("settings.set", { key => value })
      say(@text[:set, key: key, value: value])
    end

    def servers(options, positional)
      id = instance_arg(positional)
      data = @api.call("servers.list", { "instance" => id })
      return print_json(data) if options[:json]
      return say(@text[:no_servers, file: data[:file]]) if data[:servers].empty?

      # Pinged all at once: each one can take seconds if the server is down.
      rows = data[:servers].map { |s| Thread.new { [s, ping_line(s["address"])] } }.map(&:value)
      rows.each { |s, line| @out.puts(format("%-24s %-28s %s", s["name"], s["address"], line)) }
      0
    end

    def ping(options, positional)
      address = positional.first or raise UsageError.new(@text[:needs_address], command: @command)
      status = @api.call("server.ping", { "address" => address })
      return print_json(status) if options[:json]

      @out.puts("#{status['host']}:#{status['port']}", status_line(status), *status["motd"].to_s.lines.map(&:chomp))
      0
    end

    def ping_line(address)
      status_line(@api.call("server.ping", { "address" => address }))
    rescue Error => e
      @text[:unreachable, message: e.message]
    end

    def status_line(status)
      players = status["players"] || {}
      @text[:status_line, online: players["online"], max: players["max"], version: status["version"],
                          latency: status["latency_ms"]]
    end

    def paths(options, _positional)
      data = @api.call("paths")
      return print_json(data) if options[:json]

      data.each { |name, path| @out.puts("#{name}: #{path}") }
      0
    end

    def completions(_options, positional)
      shell = positional.first
      script = shell && Completion.new(@api).script(shell)
      unless script
        hint = shell && Suggest.closest(shell, Commands::SHELLS)
        raise UsageError.new(@text[:needs_shell, shells: Commands::SHELLS.join(", ")], command: @command,
                                                                                         hint: hint && @text[:did_you_mean, suggestion: "mp completions #{hint}"])
      end
      @out.print(script)
      0
    end

    # The candidates for tab completion, one per line. Never fails loudly: a
    # shell shows nothing rather than an error in the middle of the line.
    def complete(_options, words)
      Completion.new(@api).candidates(words).each { |c| @out.puts(c) }
      0
    rescue StandardError
      0
    end

    def refresh_shim(_options, _positional)
      path_setup.refresh_shim
      0
    end

    def serve(_options, _positional)
      Server.new(api: @api, input: @input, output: @out, log: @err).run
      0
    end

    def version(_options, _positional) = say(VERSION)

    # --- After the command -------------------------------------------------

    def offer_path_setup(command)
      return if QUIET.include?(command) || !@console.interactive?

      path_setup.offer
    rescue StandardError => e
      @err.puts("mp: #{e.message}") # the command itself worked; never fail it for this
    end

    def path_setup
      layout = Paths::Layout.new(root: @api.call("paths")[:data_dir])
      PathSetup.new(env: @env, layout: layout, text: @text, err: @err, picker: picker, windows_path: @windows_path)
    end

    # --- Output ---------------------------------------------------------------

    def print_json(data)
      say(JSON.pretty_generate(data))
    end

    def say(text)
      @out.puts(text)
      0
    end

    # The fault, what to do about it, and the usage that applies, in a few
    # lines; the whole help is a `mp help` away.
    def usage_error(error)
      style = @err_style || Style.new(false)
      @text ||= Text.new(:en)
      @err.puts("#{style.paint('mp:', :red, :bold)} #{error.message}")
      @err.puts(style.commands(error.hint)) if error.hint
      if (command = error.command)
        usage = Help.new(@text, Style.new(false)).usage(command)
        @err.puts(style.commands(@text[:see_command_help, usage: usage, command: command.full_name]))
      end
      2
    end

    # Shows a request's events in the terminal: progress on one updating line
    # of stderr, game log lines on stdout.
    class Reporter
      MB = 1024.0 * 1024

      def initialize(out, err, console = nil, text = Text.new(:en))
        @out = out
        @err = err
        @console = console
        @text = text
        @status_shown = false
        @width = 0
        @started = {}
      end

      def progress(stage:, **data)
        text = case stage
               when "downloading" then @text[:downloading, files: files(data), size: size(stage, data)]
               when "copying" then @text[:copying, files: files(data), size: size(stage, data)]
               else @text[:stage, stage: stage.capitalize.tr("_", " ")]
               end
        status(text)
      end

      def event(name, **data)
        case name
        when "progress" then progress(**data)
        when "started"
          done
          @err.puts(@text[:started, pid: data[:pid]])
        when "log"
          done
          @out.puts(format_log(data))
        end
      end

      # Ends the status line so later output starts on a fresh line.
      def done
        @err.puts if @status_shown
        @status_shown = false
        @width = 0
      end

      private

      def files(data) = "#{data[:files_done]}/#{data[:files_total]}"

      # "12.3/80.1 MB, 4.5 MB/s": the speed once there has been a moment to
      # measure it.
      def size(stage, data)
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        first_time, first_bytes = (@started[stage] ||= [now, data[:bytes_done]])
        text = format("%.1f/%.1f MB", data[:bytes_done] / MB, data[:bytes_total] / MB)
        elapsed = now - first_time
        elapsed >= 1 ? format("%s, %.1f MB/s", text, (data[:bytes_done] - first_bytes) / MB / elapsed) : text
      end

      # On a terminal, one line that is rewritten; where escape sequences
      # don't work, the carriage return alone, with spaces over the rest of
      # the old text. Piped, one plain line each.
      def status(text)
        unless Console.tty?(@err)
          @err.puts(text)
          return
        end

        if @console.nil? || @console.ansi?
          @err.print("\r\e[K#{text}")
        else
          @err.print("\r#{text}#{' ' * [@width - text.length, 0].max}")
          @width = [@width, text.length].max
        end
        @status_shown = true
      end

      def format_log(entry)
        return entry[:message] unless entry[:level]

        time = entry[:time] ? Time.iso8601(entry[:time]).localtime.strftime("%H:%M:%S") : "--:--:--"
        "[#{time}] [#{entry[:thread]}/#{entry[:level]}]: #{entry[:message]}"
      end
    end
  end
end
