# frozen_string_literal: true

require "rbconfig"

module MinePractice
  # Where the launcher keeps its data (versions, libraries, assets, settings).
  #
  # MINEPRACTICE_HOME overrides the default, which is:
  # - Windows: %APPDATA%\.minepractice
  # - macOS:   ~/Library/Application Support/minepractice
  # - other:   $XDG_DATA_HOME/minepractice, or ~/.local/share/minepractice
  module Paths
    module_function

    def data_dir(env: ENV, host_os: RbConfig::CONFIG["host_os"])
      return env["MINEPRACTICE_HOME"] unless blank?(env["MINEPRACTICE_HOME"])

      home = env["HOME"] || Dir.home
      case host_os
      when /mswin|mingw|cygwin/
        File.join(env["APPDATA"] || File.join(home, "AppData", "Roaming"), ".minepractice")
      when /darwin/
        File.join(home, "Library", "Application Support", "minepractice")
      else
        xdg = blank?(env["XDG_DATA_HOME"]) ? File.join(home, ".local", "share") : env["XDG_DATA_HOME"]
        File.join(xdg, "minepractice")
      end
    end

    def blank?(value)
      value.nil? || value.empty?
    end
  end
end
