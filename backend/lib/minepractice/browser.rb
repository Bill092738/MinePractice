# frozen_string_literal: true

require "uri"
require_relative "errors"
require_relative "game_process"
require_relative "platform"

module MinePractice
  # Opens web pages in the player's browser, for signing in to a skin server,
  # and folders in the file manager.
  module Browser
    module_function

    # The command that opens +url+ on +platform+. On Windows, url.dll opens
    # it without going through cmd.exe, which would treat & in a URL as a
    # command separator.
    def command(url, platform)
      case platform.os
      when "windows" then ["rundll32", "url.dll,FileProtocolHandler", url]
      when "osx" then ["open", url]
      else ["xdg-open", url]
      end
    end

    # Opens +url+, which must be an http(s) address. The browser gets the
    # system's libraries, as the game does, not the AppImage's.
    def open(url, platform: Platform.current, env: ENV)
      uri = URI(url)
      raise InvalidRequestError, "only web pages can be opened" unless %w[http https].include?(uri.scheme) && uri.host

      pid = Process.spawn(GameProcess.game_environment(env), *command(url, platform),
                          in: File::NULL, out: File::NULL, err: File::NULL)
      Process.detach(pid)
      nil
    rescue URI::Error
      raise InvalidRequestError, "#{url.inspect} isn't a web address"
    rescue SystemCallError => e
      raise UnsupportedError, "the browser could not be opened (#{e.message}); open #{url} yourself"
    end

    # The command that opens the folder +path+ in the file manager.
    def folder_command(path, platform)
      case platform.os
      when "windows" then ["explorer.exe", path]
      when "osx" then ["open", path]
      else ["xdg-open", path]
      end
    end

    # Opens the folder +path+ in the file manager, like #open.
    def open_folder(path, platform: Platform.current, env: ENV)
      pid = Process.spawn(GameProcess.game_environment(env), *folder_command(path, platform),
                          in: File::NULL, out: File::NULL, err: File::NULL)
      Process.detach(pid)
      nil
    rescue SystemCallError => e
      raise UnsupportedError, "the folder could not be opened (#{e.message}); it is #{path}"
    end
  end
end
