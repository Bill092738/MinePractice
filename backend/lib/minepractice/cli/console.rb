# frozen_string_literal: true

module MinePractice
  class CLI
    # What the terminal mp runs in can do. Everything has a plain path:
    # output that isn't a terminal gets no colors and no prompts, and a
    # console without ANSI support (TERM=dumb, or the Windows 7 era
    # console) gets no colors and no cursor movement.
    class Console
      attr_reader :input, :out, :err

      def initialize(input:, out:, err:, env: ENV, color: true, ansi: nil)
        @input = input
        @out = out
        @err = err
        @env = env
        @color = color
        @ansi = ansi
      end

      def self.tty?(io) = io.respond_to?(:tty?) && io.tty?

      # Prompts and lists appear only when a person is at the keyboard and
      # watching: stdin, stdout and stderr are all a terminal. Scripts and
      # pipes never wait for an answer.
      def interactive? = [@input, @out, @err].all? { |io| Console.tty?(io) }

      # Whether the terminal understands escape sequences: colors, clearing a
      # line, moving the cursor.
      def ansi?
        @ansi = detect_ansi if @ansi.nil?
        @ansi
      end

      # Colors for +io+: a terminal that understands them, unless NO_COLOR
      # (https://no-color.org) or --no-color says otherwise.
      def color?(io) = @color && Console.tty?(io) && (@env["NO_COLOR"].nil? || @env["NO_COLOR"].empty?) && ansi?

      def style(io) = Style.new(color?(io))

      # The terminal's width in characters, or 80 if it doesn't say.
      def width(io = @err)
        require "io/console"
        columns = io.respond_to?(:winsize) ? io.winsize[1] : 0
        columns.positive? ? columns : 80
      rescue StandardError
        80
      end

      # The terminal's height in lines, or 24 if it doesn't say.
      def height(io = @err)
        require "io/console"
        rows = io.respond_to?(:winsize) ? io.winsize[0] : 0
        rows.positive? ? rows : 24
      rescue StandardError
        24
      end

      private

      def detect_ansi
        return false if @env["TERM"] == "dumb"
        return true unless Gem.win_platform?

        Console.windows_virtual_terminal?
      end

      # Windows 10 and newer understand escape sequences once a console asks
      # for it (ENABLE_VIRTUAL_TERMINAL_PROCESSING); older consoles refuse
      # the mode, and mp then stays plain.
      def self.windows_virtual_terminal?
        require "fiddle"
        kernel32 = Fiddle.dlopen("kernel32")
        get_std_handle = Fiddle::Function.new(kernel32["GetStdHandle"], [Fiddle::TYPE_INT], Fiddle::TYPE_VOIDP)
        get_mode = Fiddle::Function.new(kernel32["GetConsoleMode"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP],
                                        Fiddle::TYPE_INT)
        set_mode = Fiddle::Function.new(kernel32["SetConsoleMode"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT],
                                        Fiddle::TYPE_INT)
        # Both handles are asked (one may be a file); either saying yes means
        # this console has the mode.
        [-11, -12].map do |which| # STD_OUTPUT_HANDLE, STD_ERROR_HANDLE
          handle = get_std_handle.call(which)
          mode = Fiddle::Pointer.malloc(4, Fiddle::RUBY_FREE)
          next false if get_mode.call(handle, mode).zero?

          set_mode.call(handle, mode[0, 4].unpack1("L") | 0x0004 | 0x0001) != 0 # VT processing, processed output
        end.any?
      rescue StandardError, LoadError
        false
      end
    end

    # Emphasis for the terminal. Never the only carrier of meaning: what a
    # color marks is also said in words or by a sign (*, >).
    class Style
      CODES = { bold: 1, dim: 2, red: 31, green: 32, yellow: 33, cyan: 36 }.freeze

      def initialize(enabled)
        @enabled = enabled
      end

      def enabled? = @enabled

      def paint(text, *styles)
        return text.to_s unless @enabled && styles.any?

        "\e[#{styles.map { |s| CODES.fetch(s) }.join(';')}m#{text}\e[0m"
      end

      CODES.each_key { |name| define_method(name) { |text| paint(text, name) } }

      # The command (cyan) in a text that quotes commands in backticks.
      def commands(text) = @enabled ? text.gsub(/`([^`]+)`/) { "`#{cyan(Regexp.last_match(1))}`" } : text
    end
  end
end
