# frozen_string_literal: true

require "fileutils"
require "json"

module MinePractice
  # Reads and writes the launcher's own JSON files (settings, instances, the
  # cached version list). Writes go to a temporary file that is then renamed
  # over the old one, so a crash never leaves a half-written file behind.
  module JsonFile
    module_function

    # The parsed contents of +path+, or nil if it doesn't exist or isn't valid
    # JSON (a damaged file is treated like a missing one rather than breaking
    # the launcher).
    def read(path)
      JSON.parse(File.read(path))
    rescue Errno::ENOENT, JSON::ParserError
      nil
    end

    def write(path, data)
      FileUtils.mkdir_p(File.dirname(path))
      tmp = "#{path}.#{Process.pid}.#{Thread.current.object_id}.tmp"
      File.write(tmp, JSON.pretty_generate(data))
      File.rename(tmp, path)
    ensure
      FileUtils.rm_f(tmp) if tmp && File.exist?(tmp)
    end
  end
end
