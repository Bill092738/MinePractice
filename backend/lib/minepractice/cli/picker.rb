# frozen_string_literal: true

module MinePractice
  class CLI
    # Reads keys from a terminal in raw mode and names the ones a list needs:
    # :up, :down, :enter and :cancel (nil for any other key). The bytes
    # differ by platform, so there are two decoders behind one interface.
    module Keys
      # How long to wait after a lone Esc for the rest of an escape sequence.
      ESC_WAIT = 0.05

      # A source of characters: #read_char returns one (nil at the end),
      # #ready?(seconds) says whether another one comes within that time.
      class IOSource
        def initialize(io, getch:)
          @io = io
          @getch = getch
          @pending = []
        end

        def read_char
          return @pending.shift if @pending.any?

          if @getch
            chars = @io.getch.to_s.chars
            @pending.concat(chars.drop(1))
            chars.first
          else
            @io.getbyte&.chr
          end
        end

        def ready?(seconds)
          return true if @pending.any?

          require "io/wait"
          !@io.wait_readable(seconds).nil?
        end
      end

      # Linux, macOS and other Unix-like systems: arrow keys are escape
      # sequences (ESC [ A, or ESC O A in application mode), and Esc is the
      # same byte they start with, so a lone Esc is one no byte follows soon.
      class UnixDecoder
        ARROWS = { "A" => :up, "B" => :down }.freeze

        def initialize(source)
          @source = source
        end

        def next_key
          char = @source.read_char
          case char
          when nil, "\x03", "\x04" then :cancel # end of input, Ctrl+C, Ctrl+D
          when "\r", "\n" then :enter
          when "\e" then escape
          end
        end

        private

        def escape
          return :cancel unless @source.ready?(ESC_WAIT)

          kind = @source.read_char
          return nil unless ["[", "O"].include?(kind)

          char = @source.read_char
          char = @source.read_char while char&.match?(/[0-9;]/) # parameters, as in ESC [ 1 ; 2 A
          ARROWS[char]
        end
      end

      # Windows: the console reports keys itself, and IO#getch gives an arrow
      # as "\xE0" (or "\x00") followed by H, P, K or M. Esc is just Esc.
      class WindowsDecoder
        ARROWS = { "H" => :up, "P" => :down }.freeze
        PREFIXES = [0xE0, 0x00].freeze

        def initialize(source)
          @source = source
        end

        def next_key
          char = @source.read_char
          return :cancel if char.nil?

          case code(char)
          when 0x03, 0x1B then :cancel # Ctrl+C, Esc
          when 0x0D, 0x0A then :enter
          when *PREFIXES then ARROWS[@source.read_char]
          end
        end

        private

        # "\xE0" may come as a byte or, from _getwch, as the character U+00E0.
        def code(char) = char.valid_encoding? ? char.ord : char.getbyte(0)
      end

      def self.reader(io, windows: Gem.win_platform?)
        windows ? WindowsDecoder.new(IOSource.new(io, getch: true)) : UnixDecoder.new(IOSource.new(io, getch: false))
      end
    end

    # A list to choose from with the arrow keys: Up and Down move, Enter
    # chooses, Esc or Ctrl+C cancels. It is drawn on stderr and disappears
    # when done, leaving one line that says what was chosen.
    #
    # Where the console can't move the cursor, the list is printed once and
    # the line under it shows the current choice, repainted with a carriage
    # return; the keys work the same.
    class Picker
      def initialize(console, text, keys: nil)
        @console = console
        @text = text
        @err = console.err
        @keys = keys
        @style = console.style(console.err)
      end

      # The index of the chosen row, or nil if cancelled. +labels+ name the
      # rows in the line left behind (the rows themselves by default).
      def choose(title, rows, default: 0, labels: nil)
        return nil if rows.empty?

        @title = title
        @labels = labels || rows.map(&:strip)
        @rows = rows.map { |r| fit(r) }
        @index = default.clamp(0, rows.size - 1)
        @window = [rows.size, [@console.height - 3, 3].max].min
        @top = [@index - @window + 1, 0].max
        raw { run }
      end

      private

      def run
        @console.ansi? ? draw_list : draw_plain
        loop do
          case keys.next_key
          when :up then move(-1)
          when :down then move(1)
          when :enter then return finish(@index)
          when :cancel then return finish(nil)
          end
        end
      end

      def keys = @keys ||= Keys.reader(@console.input)

      # Raw mode, so keys arrive one at a time and aren't echoed. It also
      # turns off the terminal's newline translation, so lines end in \r\n.
      def raw(&block)
        input = @console.input
        return yield unless input.respond_to?(:raw) && Console.tty?(input)

        input.raw(&block)
      end

      def move(step)
        @index = (@index + step) % @rows.size
        @top = @index if @index < @top
        @top = @index - @window + 1 if @index >= @top + @window
        @console.ansi? ? redraw_list : redraw_plain
      end

      def finish(index)
        if @console.ansi?
          @err.print("\e[#{@window + 2}A\r\e[J\e[?25h") # back to the title, clear everything below
        else
          @err.print("\r#{' ' * @plain_width}\r")
        end
        @err.print(@title, " ", index ? @style.cyan(@labels[index]) : @text[:cancelled], "\r\n")
        index
      end

      def draw_list
        @err.print("\e[?25l", @style.bold(@title), "\r\n") # hide the cursor while the list is shown
        visible_rows.each { |line| @err.print(line, "\r\n") }
        @err.print(@style.dim(@text[:picker_hint]), "\r\n")
      end

      def redraw_list
        @err.print("\e[#{@window + 1}A")
        visible_rows.each { |line| @err.print("\r\e[K", line, "\r\n") }
        @err.print("\r\e[K", @style.dim(@text[:picker_hint]), "\r\n")
      end

      def visible_rows
        (@top...(@top + @window)).map do |i|
          i == @index ? @style.paint("> #{@rows[i]}", :cyan, :bold) : "  #{@rows[i]}"
        end
      end

      def draw_plain
        @err.print(@title, "\r\n")
        @rows.each { |row| @err.print("  ", row, "\r\n") }
        @err.print(@text[:picker_hint], "\r\n")
        @plain_width = 0
        redraw_plain
      end

      def redraw_plain
        line = "> #{@rows[@index]}"
        width = Picker.width(line)
        @err.print("\r", line, " " * [@plain_width - width, 0].max)
        @plain_width = [@plain_width, width].max
      end

      # Rows longer than the terminal would wrap and break the redrawing.
      def fit(row)
        max = @console.width - 4
        return row if Picker.width(row) <= max

        row.each_char.with_object(+"") { |c, kept| Picker.width(kept + c) > max - 3 ? (break "#{kept}...") : kept << c }
      end

      # Columns a text takes: Chinese and other wide characters take two.
      def self.width(text)
        text.each_char.sum { |c| c.match?(/[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE4F\uFF00-\uFF60\uFFE0-\uFFE6]/) ? 2 : 1 }
      end
    end
  end
end
