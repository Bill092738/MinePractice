# frozen_string_literal: true

module MinePractice
  class CLI
    # "Did you mean ...?" for mistyped commands, subcommands, options and values.
    module Suggest
      module_function

      # The candidate +word+ was most likely meant to be, or nil if none is
      # close: within one edit for short words, two for longer ones, or a
      # word it is the start of.
      def closest(word, candidates)
        word = word.to_s.downcase
        return nil if word.empty?

        limit = word.length <= 4 ? 1 : 2
        best = candidates.map { |c| [distance(word, c.downcase), c] }.min_by(&:first)
        return best[1] if best && best[0] <= limit

        candidates.find { |c| word.length >= 3 && c.downcase.start_with?(word) }
      end

      # The edits (insert, delete, change, or swap two neighbours) that turn
      # +a+ into +b+: the optimal string alignment distance.
      def distance(a, b)
        a = a.chars
        b = b.chars
        rows = Array.new(a.size + 1) { |i| Array.new(b.size + 1) { |j| i.zero? ? j : (j.zero? ? i : 0) } }
        (1..a.size).each do |i|
          (1..b.size).each do |j|
            cost = a[i - 1] == b[j - 1] ? 0 : 1
            rows[i][j] = [rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost].min
            if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]
              rows[i][j] = [rows[i][j], rows[i - 2][j - 2] + 1].min
            end
          end
        end
        rows[a.size][b.size]
      end
    end
  end
end
