# frozen_string_literal: true

require_relative "commands"

module MinePractice
  class CLI
    # The help pages, made from the command table: a usage line, the options
    # that matter, then examples to copy. An example's comment starts with #,
    # so a whole line can be pasted into a shell as it is.
    class Help
      TOP_EXAMPLES = [
        "mp instances create 1.21.4", "mp launch 1.21.4 --name Steve",
        "mp instances prepare-mods 1.21.4", "mp accounts add --user you@example.com"
      ].freeze

      def initialize(text, style)
        @text = text
        @style = style
      end

      def top
        commands = Commands.visible.map { |c| [usage_words(c), @text.pick(c.summary)] }
        [
          @text[:intro], "",
          heading(:usage), "  mp COMMAND [options]", "",
          heading(:commands), *table(commands, color: true), "",
          heading(:examples), *TOP_EXAMPLES.map { |e| "  #{@style.cyan(e)}" }, "",
          heading(:global_options), *options_table(Commands::GLOBAL), "",
          @style.commands(@text[:top_notes]),
        ].join("\n")
      end

      def command(command)
        command.group? ? group(command) : leaf(command)
      end

      # One line for usage errors: "mp launch INSTANCE [options]".
      def usage(command) = "mp #{usage_words(command)}#{command.options.any? ? ' [options]' : ''}"

      private

      def leaf(command)
        lines = ["#{@text.pick(command.summary)}#{@text[:period]}", "", heading(:usage), "  #{usage(command)}"]
        lines.push("", heading(:options), *options_table(command.options)) if command.options.any?
        lines.push("", heading(:examples), *examples(command.examples)) if command.examples.any?
        notes = command.notes.map { |n| @style.commands(@text.pick(n)) }
        lines.push("", *notes) if notes.any?
        lines.join("\n")
      end

      def group(command)
        subs = command.subcommands
        lines = ["#{@text.pick(command.summary)}#{@text[:period]}", "", heading(:usage), *subs.map { |s| "  #{usage(s)}" }, "",
                 heading(:commands), *table(subs.map { |s| [usage_words(s).delete_prefix("#{command.name} "),
                                                           @text.pick(s.summary)] }, color: true)]
        lines.push("", heading(:examples), *examples(subs.map { |s| s.examples.first }.compact))
        lines.push("", @style.commands(@text[:group_more, command: command.name]))
        lines.join("\n")
      end

      # "instances [list]", "launch INSTANCE".
      def usage_words(command)
        words = command.path.dup
        words[-1] = "[#{words[-1]}]" if command.default
        (words + command.args).join(" ")
      end

      def heading(key) = @style.bold(@text[key])

      def options_table(options)
        table(options.map { |o| [[o.flags.join(", "), o.arg].compact.join(" "), @text.pick(o.help)] })
      end

      def examples(examples)
        width = [examples.map { |line, _| line.length }.max.to_i, 56].min
        examples.map do |line, comment|
          "  #{@style.cyan(line)}#{' ' * [width - line.length, 0].max}  #{@style.dim("# #{@text.pick(comment)}")}"
        end
      end

      def table(rows, color: false)
        width = [rows.map { |left, _| left.length }.max.to_i, 30].min
        rows.map do |left, right|
          pad = left.length > width ? "\n  #{' ' * width}" : " " * (width - left.length)
          "  #{color ? @style.cyan(left) : left}#{pad}  #{right}"
        end
      end
    end
  end
end
