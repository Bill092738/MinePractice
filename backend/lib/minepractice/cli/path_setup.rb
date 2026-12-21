# frozen_string_literal: true

require "fileutils"
require_relative "../errors"
require_relative "../json_file"
require_relative "text"

module MinePractice
  class CLI
    # The first run's offer to put `mp` on PATH, so a new terminal finds it.
    #
    # It only knows where `mp` lives when a package says so: the MSI's
    # mp.cmd sets MINEPRACTICE_CLI_DIR to its folder, and the AppImage's
    # AppRun sets MINEPRACTICE_APPIMAGE_MP when it runs `mp` (the AppImage's
    # own path changes with every run, so there `mp` is a small script in
    # ~/.local/bin that starts the AppImage, see #write_shim). A source
    # checkout says nothing, and is never offered anything.
    #
    # The player chooses: add it for me, show me the command, or not now.
    # The answer is kept in the data folder's cli.json; "not now" is asked
    # once more, another time, and then never again.
    #
    # The window's Advanced options offer the same, for players who never
    # open a terminal (#status and #set_up, behind cli.path_status and
    # cli.path_setup). There +env+ comes from .package_env.
    class PathSetup
      MARK = "added by MinePractice, for the mp command"
      SHIM_MARK = "# mp, MinePractice's command line. Written by MinePractice, which points it at the AppImage"
      ASKS = 2

      # The environment `mp` would have when the backend runs from a package
      # without going through it (`mp serve`, started by the window): the
      # AppImage's AppRun doesn't set MINEPRACTICE_APPIMAGE_MP for the window,
      # and mp.cmd isn't on the way. +backend_dir+ is the backend's folder
      # (backend/ in the MSI, usr/lib/minepractice/backend in the AppImage).
      def self.package_env(env, backend_dir:, windows: Gem.win_platform?)
        env = env.to_h
        appdir = env["APPDIR"].to_s
        if !env["APPIMAGE"].to_s.empty? && !appdir.empty? &&
           File.expand_path(backend_dir).start_with?(File.join(File.expand_path(appdir), ""))
          return env.merge("MINEPRACTICE_APPIMAGE_MP" => "1")
        end

        cli_dir = File.join(File.dirname(File.expand_path(backend_dir)), "bin")
        if windows && File.file?(File.join(cli_dir, "mp.cmd"))
          return env.merge("MINEPRACTICE_CLI_DIR" => cli_dir.tr("/", "\\"))
        end

        env
      end

      def initialize(env:, layout:, text: nil, err: nil, picker: nil, windows: Gem.win_platform?,
                     macos: RbConfig::CONFIG["host_os"].include?("darwin"), windows_path: nil)
        @env = env
        @layout = layout
        @text = text
        @err = err
        @picker = picker
        @windows = windows
        @macos = macos
        @windows_path = windows_path
      end

      # Asks, if `mp` isn't reachable from a new terminal and the player
      # hasn't answered for good.
      def offer
        dir = cli_dir or return
        return if ready?(dir) || answered?

        answer = ask(dir)
        remember(answer)
        case answer
        when :added then add(dir)
        when :shown then show(dir)
        else @err.puts(@text[:path_later_done])
        end
      end

      # Whether `mp` works in a new terminal, for the window. "available" is
      # false when this copy of MinePractice has no `mp` to set up (a source
      # checkout). "blocked" means ~/.local/bin/mp belongs to another program.
      def status
        dir = cli_dir
        return { "available" => false } unless dir

        { "available" => true, "dir" => dir, "shim" => appimage? ? shim_path : nil,
          "ready" => ready?(dir), "blocked" => blocked? }
      end

      # Sets `mp` up without asking, as "Add it for me" does, and returns
      # #status with what changed: "added_to", the file (or
      # HKCU\Environment) where its folder was put on PATH, or "manual", a
      # line for the shell's startup file when MinePractice doesn't know the
      # shell. The terminal won't offer it again.
      def set_up
        dir = cli_dir or raise UnsupportedError, "this copy of MinePractice has no mp to set up"
        raise Error, "#{shim_path} belongs to another program; MinePractice won't replace it" if blocked?

        changes = {}
        write_shim(@env["APPIMAGE"]) if appimage? && !shim_current?
        unless on_path?(dir) || configured?(dir)
          file, kind = shell_config
          if @windows
            windows_path.add(dir)
            changes["added_to"] = "HKCU\\Environment"
          elsif file
            append_config(file, kind, dir)
            changes["added_to"] = file
          else
            changes["manual"] = config_line(dir, :sh)
          end
        end
        remember(:added)
        status.merge(changes)
      rescue MinePractice::Error
        raise
      rescue StandardError, LoadError => e # a file, or the registry on Windows
        raise Error, "MinePractice couldn't set up mp: #{e.message}"
      end

      # Every start of the AppImage, window or `mp`, keeps our shim pointing
      # at it, so it follows the AppImage when the player moves or replaces
      # it. A file there that isn't ours is never touched.
      def refresh_shim
        appimage = @env["APPIMAGE"]
        return false if appimage.nil? || appimage.empty? || !our_shim? || shim_target == appimage

        write_shim(appimage)
        true
      end

      def shim_path = File.join(home, ".local", "bin", "mp")

      def shim(appimage)
        quoted = "'#{appimage.gsub("'", %q('\\\\''))}'"
        missing_en = Text::EN.fetch(:path_shim_missing) % { path: '$appimage' }
        missing_zh = Text::ZH.fetch(:path_shim_missing) % { path: '$appimage' }
        <<~SH
          #!/bin/sh
          #{SHIM_MARK}
          # that ran last. Delete this file to stop it.
          # appimage: #{appimage}
          appimage=#{quoted}
          if [ ! -f "$appimage" ]; then
            case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in
              zh*) echo "#{missing_zh}" >&2 ;;
              *) echo "#{missing_en}" >&2 ;;
            esac
            exit 127
          fi
          exec "$appimage" mp "$@"
        SH
      end

      private

      def appimage? = !blank?(@env["APPIMAGE"]) && !blank?(@env["MINEPRACTICE_APPIMAGE_MP"])

      def cli_dir
        return File.dirname(shim_path) if appimage?

        dir = @env["MINEPRACTICE_CLI_DIR"]
        blank?(dir) ? nil : dir.chomp("\\").chomp("/")
      end

      # Ready for a new terminal: the shim (if any) starts this AppImage, and
      # the folder is on PATH, or will be once the shell reads what we added.
      def ready?(dir)
        return false if appimage? && !shim_current?

        on_path?(dir) || configured?(dir)
      end

      def shim_current? = our_shim? && shim_target == @env["APPIMAGE"]

      def blocked? = appimage? && File.exist?(shim_path) && !our_shim?

      def configured?(dir)
        return windows_path.include?(dir) if @windows

        file, = shell_config
        !file.nil? && File.file?(file) && File.read(file).include?(MARK)
      rescue StandardError, LoadError
        false
      end

      def on_path?(dir)
        separator = @windows ? ";" : ":"
        @env["PATH"].to_s.split(separator).any? { |entry| same_dir?(entry, dir) }
      end

      def same_dir?(a, b)
        a = a.chomp("\\").chomp("/")
        return a.tr("/", "\\").casecmp?(b.tr("/", "\\")) if @windows

        a == b || File.expand_path(a) == File.expand_path(b)
      end

      def state = JsonFile.read(@layout.cli_file) || {}

      def answered?
        answer = state["path_setup"] || {}
        %w[added shown].include?(answer["answer"]) || answer["asked"].to_i >= ASKS
      end

      def remember(answer)
        data = state
        asked = data.dig("path_setup", "asked").to_i + 1
        data["path_setup"] = { "answer" => answer&.to_s || "not_now", "asked" => asked }
        JsonFile.write(@layout.cli_file, data)
      rescue SystemCallError
        nil # a read-only data folder just means asking again
      end

      def ask(dir)
        @err.puts(appimage? ? @text[:path_shim, dir: tilde(dir)] : @text[:path_missing, dir: dir])
        @err.puts(@text[:path_shim_and_missing, dir: tilde(dir)]) if appimage? && !on_path?(dir)
        choices = %i[added shown later]
        index = @picker.choose(@text[:path_ask], [@text[:path_add], @text[:path_show], @text[:path_later]])
        index ? choices[index] : :later
      end

      def add(dir)
        if appimage?
          return show(dir) unless add_shim(dir)
          return if on_path?(dir)
        end
        @windows ? add_windows(dir) : add_unix(dir)
      end

      def add_shim(dir)
        if File.exist?(shim_path) && !our_shim?
          @err.puts(@text[:path_could_not, file: shim_path, reason: "another program's mp is there"])
          return false
        end
        write_shim(@env["APPIMAGE"])
        @err.puts(@text[:path_shim_written, dir: tilde(dir), appimage: @env["APPIMAGE"]])
        true
      rescue SystemCallError => e
        @err.puts(@text[:path_could_not, file: shim_path, reason: e.message])
        false
      end

      def write_shim(appimage)
        FileUtils.mkdir_p(File.dirname(shim_path))
        JsonFile.write_file(shim_path, shim(appimage))
        File.chmod(0o755, shim_path)
      end

      def our_shim? = File.file?(shim_path) && File.foreach(shim_path).first(2).last.to_s.start_with?(SHIM_MARK)

      def shim_target = File.foreach(shim_path).find { |l| l.start_with?("# appimage: ") }&.chomp&.delete_prefix("# appimage: ")

      def add_unix(dir)
        file, kind = shell_config
        unless file
          @err.puts(@text[:path_unknown_shell, shell: @env["SHELL"].to_s])
          return show(dir)
        end
        append_config(file, kind, dir)
        @err.puts(@text[:path_added, dir: tilde(dir), file: tilde(file)])
      rescue SystemCallError => e
        @err.puts(@text[:path_could_not, file: tilde(file), reason: e.message])
        show(dir)
      end

      def append_config(file, kind, dir)
        return if File.file?(file) && File.read(file).include?(MARK)

        FileUtils.mkdir_p(File.dirname(file))
        File.open(file, "a") do |f|
          f.write("\n") if File.size(file).positive? && !File.read(file).end_with?("\n")
          f.puts(config_line(dir, kind))
        end
      end

      def add_windows(dir)
        windows_path.add(dir)
        @err.puts(@text[:path_added_windows, dir: dir])
      rescue StandardError, LoadError => e
        @err.puts(@text[:path_could_not, file: "HKCU\\Environment", reason: e.message])
        show(dir)
      end

      def windows_path = @windows_path ||= WindowsUserPath.new

      def show(dir)
        if @windows
          @err.puts(@text[:path_show_windows], "  #{dir}")
          return
        end

        file, kind = shell_config
        @err.puts(@text[:path_show_unix])
        if appimage?
          line = "alias mp=#{sh_quote("#{@env['APPIMAGE']} mp")}"
          @err.puts("  echo #{sh_quote(line)} >> #{tilde(file || File.join(home, '.profile'))}")
        elsif kind == :fish
          @err.puts("  fish_add_path #{sh_quote(dir)}")
        else
          @err.puts("  echo #{sh_quote(config_line(dir, :sh))} >> #{tilde(file || File.join(home, '.profile'))}")
        end
      end

      # The one file to change for the player's shell ($SHELL, not the
      # terminal app: Terminal, iTerm2 and the rest all run it).
      def shell_config
        case File.basename(@env["SHELL"].to_s)
        when "zsh" then [File.join(blank?(@env["ZDOTDIR"]) ? home : @env["ZDOTDIR"], ".zshrc"), :sh]
        when "bash" then [File.join(home, @macos ? ".bash_profile" : ".bashrc"), :sh]
        when "fish"
          config = blank?(@env["XDG_CONFIG_HOME"]) ? File.join(home, ".config") : @env["XDG_CONFIG_HOME"]
          [File.join(config, "fish", "config.fish"), :fish]
        end
      end

      def config_line(dir, kind)
        return "fish_add_path -g #{sh_quote(dir)}  # #{MARK}" if kind == :fish

        shown = dir.start_with?("#{home}/") ? "$HOME/#{dir.delete_prefix("#{home}/")}" : dir.gsub(/["\\$`]/) { "\\#{_1}" }
        "export PATH=\"#{shown}:$PATH\"  # #{MARK}"
      end

      def sh_quote(text) = "'#{text.gsub("'", %q('\\\\''))}'"

      def tilde(path) = path.start_with?("#{home}/") ? "~/#{path.delete_prefix("#{home}/")}" : path

      def home = @env["HOME"] || Dir.home

      def blank?(value) = value.nil? || value.empty?
    end

    # The per-user PATH on Windows. cmd, Windows PowerShell 5.1 and
    # PowerShell 7 all read it from HKCU\Environment, so one change covers
    # them all. The value keeps its type (usually REG_EXPAND_SZ, with
    # entries like %USERPROFILE%\bin), so it is read raw and written back
    # as it was; and windows are told it changed, or a cmd opened from
    # Explorer would keep the old PATH until the player signs out.
    class WindowsUserPath
      HWND_BROADCAST = 0xFFFF
      WM_SETTINGCHANGE = 0x001A
      SMTO_ABORTIFHUNG = 0x0002

      # +store+ reads and writes the raw value ([type, text]); +broadcast+
      # tells windows. Both are Windows' own unless given (for tests).
      def initialize(store: nil, broadcast: nil)
        @store = store || RegistryStore.new
        @broadcast = broadcast || method(:broadcast_setting_change)
      end

      def add(dir)
        type, value = @store.read
        @store.write(type, (entries(value) + [dir]).join(";")) unless include?(dir, value)
        @broadcast.call
      end

      def include?(dir, value = @store.read[1])
        entries(value).any? { |e| e.chomp("\\").casecmp?(dir.chomp("\\")) }
      end

      class RegistryStore
        def read
          require "win32/registry"
          Win32::Registry::HKEY_CURRENT_USER.open("Environment") do |key|
            key.read("Path")
          rescue Win32::Registry::Error
            [Win32::Registry::REG_EXPAND_SZ, ""]
          end
        end

        def write(type, value)
          require "win32/registry"
          Win32::Registry::HKEY_CURRENT_USER.open("Environment", Win32::Registry::KEY_WRITE) do |key|
            key.write("Path", type, value)
          end
        end
      end

      private

      def entries(value) = value.to_s.split(";").reject(&:empty?)

      def broadcast_setting_change
        require "fiddle"
        user32 = Fiddle.dlopen("user32")
        send = Fiddle::Function.new(user32["SendMessageTimeoutW"],
                                    [Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP,
                                     Fiddle::TYPE_INT, Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
        name = "Environment\0".encode("UTF-16LE")
        result = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP, Fiddle::RUBY_FREE)
        send.call(Fiddle::Pointer.new(HWND_BROADCAST), WM_SETTINGCHANGE, Fiddle::Pointer.new(0), Fiddle::Pointer[name],
                  SMTO_ABORTIFHUNG, 5000, result)
      end
    end
  end
end
