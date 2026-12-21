# frozen_string_literal: true

require_relative "commands"

module MinePractice
  class CLI
    # Tab completion. The shell scripts are thin: they hand the words typed
    # so far to `mp __complete` and offer what it prints, one candidate per
    # line. So every shell completes the same way, from the command table,
    # with instance and account ids read from the data folder (no network).
    class Completion
      def initialize(api)
        @api = api
      end

      # Candidates for the last of +words+ (the one being typed, maybe "").
      def candidates(words)
        *before, current = words
        current = current.to_s.delete_prefix("@")
        global = Commands::GLOBAL.find { |o| !o.switch? && o.flags.include?(before.last) }
        return global.values.select { |v| v.start_with?(current) } if global

        before = before.reject.with_index { |w, i| global_value?(before, i) || global_flag?(w) }
        list = complete(before, current)
        list.select { |c| c.start_with?(current) }.uniq
      end

      def script(shell)
        case shell
        when "bash" then BASH
        when "zsh" then ZSH
        when "fish" then FISH
        when "powershell" then POWERSHELL
        end
      end

      private

      def complete(before, current)
        if (value_of = value_option(before))
          return values(value_of)
        end
        return Commands.visible.map(&:name) if before.empty?

        command, used = Commands.resolve(before)
        return [] unless command

        return Commands.visible.map(&:name) if command.name == "help" && before.size == 1
        return options(command) if current.start_with?("-")

        positional = before.drop(used).reject { |w| w.start_with?("-") }
        positional = drop_option_values(command, before.drop(used), positional)
        if command.group? && used == 1 && positional.empty?
          return command.subcommands.map(&:name) + options(command.default_subcommand)
        end

        arg = command.args[positional.size]&.delete("[]")
        arg ? argument(arg, positional) : []
      end

      def options(command) = ((command&.options || []) + Commands::GLOBAL).flat_map(&:flags)

      # The option whose value is being typed, if the word before is one.
      def value_option(before)
        flag = before.last
        return nil unless flag&.start_with?("-")

        command, = Commands.resolve(before)
        option = command&.option(flag) || Commands::GLOBAL.find { |o| o.flags.include?(flag) }
        option && !option.switch? ? option : nil
      end

      def values(option)
        return option.values if option.values.is_a?(Array)

        case option.arg
        when "ACCOUNT" then accounts
        when "INSTANCE" then instances
        else []
        end
      end

      # Words that are values of options ("--name Steve") aren't arguments.
      def drop_option_values(command, words, positional)
        values = words.each_cons(2).filter_map do |flag, value|
          option = command.option(flag)
          value if option && !option.switch?
        end
        positional - values
      end

      def argument(name, positional)
        case name
        when "INSTANCE" then instances
        when "ACCOUNT" then accounts
        when "SHELL" then Commands::SHELLS
        when "KEY" then Settings::DEFAULTS.keys
        when "VALUE" then setting_values(positional.first)
        when "COMMAND" then Commands.visible.map(&:name)
        else []
        end
      end

      def setting_values(key)
        case key
        when "download_source" then DownloadSource::NAMES
        when "language" then Settings::LANGUAGES
        else []
        end
      end

      def instances = @api.call("instances.list")[:instances].map { |i| i[:id] }

      def accounts = ["offline"] + @api.call("accounts.list")[:accounts].map { |a| a[:id] }

      def global_flag?(word) = Commands::GLOBAL.any? { |o| o.flags.include?(word) }

      def global_value?(words, index)
        index.positive? && Commands::GLOBAL.any? { |o| !o.switch? && o.flags.include?(words[index - 1]) }
      end

      # The word being typed comes last, after an @, so that it reaches mp
      # even when it is still empty (some shells drop empty arguments).
      BASH = <<~'SH'
        # bash completion for mp, MinePractice's command line (from `mp completions bash`).
        _mp() {
          local IFS=$'\n'
          COMPREPLY=($(mp __complete "${COMP_WORDS[@]:1:COMP_CWORD-1}" "@${COMP_WORDS[COMP_CWORD]}" 2>/dev/null))
        }
        complete -o default -F _mp mp
      SH

      ZSH = <<~'SH'
        #compdef mp
        # zsh completion for mp, MinePractice's command line (from `mp completions zsh`).
        _mp() {
          local -a candidates
          candidates=("${(@f)$(mp __complete "${(@)words[2,CURRENT-1]}" "@${words[CURRENT]}" 2>/dev/null)}")
          candidates=(${candidates:#})
          compadd -a candidates
        }
        if [[ "$funcstack[1]" = "_mp" ]]; then _mp "$@"; else compdef _mp mp; fi
      SH

      FISH = <<~'SH'
        # fish completion for mp, MinePractice's command line (from `mp completions fish`).
        function __mp_complete
            set -l current (commandline -ct)
            mp __complete (commandline -opc)[2..-1] "@$current" 2>/dev/null
        end
        complete -c mp -f -a '(__mp_complete)'
      SH

      # Windows PowerShell 5.1 and PowerShell 7 both have native argument
      # completers; on Windows mp is mp.cmd.
      POWERSHELL = <<~'PS1'
        # PowerShell completion for mp, MinePractice's command line (from `mp completions powershell`).
        Register-ArgumentCompleter -Native -CommandName mp, mp.cmd -ScriptBlock {
          param($wordToComplete, $commandAst, $cursorPosition)
          $words = @($commandAst.CommandElements | Select-Object -Skip 1 |
            Where-Object { $_.Extent.EndOffset -lt $cursorPosition -or $_.Extent.Text -ne $wordToComplete } |
            ForEach-Object { $_.Extent.Text })
          & mp __complete @words "@$wordToComplete" 2>$null | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
          }
        }
      PS1
    end
  end
end
