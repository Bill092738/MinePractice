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

    # Writes +data+ as JSON. With +private+, only the file's owner may read it
    # (on systems with Unix permissions), for files that hold tokens.
    def write(path, data, private: false)
      write_file(path, JSON.pretty_generate(data), private: private)
    end

    # Writes +content+ to +path+ the same way, all at once: also used for the
    # pictures the launcher saves.
    def write_file(path, content, private: false)
      FileUtils.mkdir_p(File.dirname(path))
      tmp = "#{path}.#{Process.pid}.#{Thread.current.object_id}.tmp"
      File.open(tmp, "wb", private ? 0o600 : 0o666) { |f| f.write(content) }
      File.rename(tmp, path)
    ensure
      FileUtils.rm_f(tmp) if tmp && File.exist?(tmp)
    end
  end
end
