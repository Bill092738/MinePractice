# frozen_string_literal: true

module MinePractice
  class CLI
    # The command line's own words, in English and in Chinese (in the UI's
    # style, 微软式中文). Results stay the same in both: --json, ids, paths,
    # the game's log and the backend's own messages are never translated.
    class Text
      LANGUAGES = %i[en zh].freeze

      # The language to speak: --lang, else the environment's locale (LC_ALL,
      # LC_MESSAGES, LANG, in the order POSIX gives them), else the language
      # chosen in the launcher's window, else English.
      def self.detect(flag: nil, env: ENV, saved: nil)
        return flag.to_sym if flag

        locale = %w[LC_ALL LC_MESSAGES LANG].map { |k| env[k] }.find { |v| v && !v.empty? }
        return locale.downcase.start_with?("zh") ? :zh : :en if locale && !%w[C POSIX].include?(locale.split(".").first)

        saved.to_s.downcase.start_with?("zh") ? :zh : :en
      end

      attr_reader :language

      def initialize(language)
        @language = language
        @strings = language == :zh ? ZH : EN
      end

      def zh? = @language == :zh

      # A string by key, with %{name} filled in from +values+.
      def [](key, **values)
        text = @strings.fetch(key) { EN.fetch(key) }
        values.empty? ? text : format(text, **values)
      end

      # Picks this language's half of an [English, Chinese] pair.
      def pick(pair) = zh? ? pair[1] : pair[0]

      # A list in running text: "a, b and c", "a、b 和 c".
      def list(items, word = :and)
        return items.join if items.size < 2

        sep = zh? ? "、" : ", "
        "#{items[0..-2].join(sep)}#{self[word]}#{items[-1]}"
      end

      # How a backend error is shown: the message as it is, and in Chinese
      # also what its code means, the way the UI does it.
      def describe(error)
        meaning = zh? && ERRORS_ZH[error.code]
        meaning ? "#{meaning}（详细信息：#{error.message}）" : error.message
      end

      ERRORS_ZH = {
        "http_error" => "我们无法到达下载服务器。请检查您的互联网连接。",
        "download_failed" => "一些文件无法被下载。",
        "bad_response" => "服务器用我们不理解的数据回答了。",
        "bad_archive" => "一个被下载的存档无法被解包。",
        "unsupported" => "这在您的平台上不被支持。",
        "instance_running" => "该实例正在运行或正忙。请首先关闭游戏，或等待它完成。",
        "helper_unavailable" => "一个被需要的部件（mp-helper）不是可用的。",
        "server_unreachable" => "我们无法到达该服务器。",
        "bad_file" => "一个文件无法被读取。它可能是损坏的。",
        "auth_failed" => "皮肤服务器拒绝了登录。",
        "account_expired" => "您的登录已经过期。请用 `mp accounts add` 再次登录。",
        "cancelled" => "它被取消了。",
        "no_loader_build" => "这个模组加载器尚无适用于该 Minecraft 版本的版本。",
        "no_shader_build" => "这个光影加载器尚无适用于该 Minecraft 版本的版本。",
        "incompatible_loader" => "这个光影加载器与当前的模组加载器不兼容。",
        "bad_modpack" => "这个整合包无法被使用。",
        "unknown_project" => "Modrinth 没有叫做这个的东西。",
        "unknown_mod" => "该实例没有这个模组。",
        "no_loader" => "该实例还没有模组加载器。请首先为添加模组作准备。",
        "no_fitting_version" => "没有适合该实例的版本。",
        "incompatible_mods" => "这些模组不能一起工作。",
        "managed_by_shader" => "这个模组由光影加载器安装。请改为在那里移除它。",
        "folder_conflict" => "要复制的世界已经更改了，或者有一个世界还没有答案。请再试一次。",
        "disk_full" => "磁盘已满。没有任何东西被更改。",
        "copy_failed" => "复制您的世界失败了。没有任何东西被更改。",
      }.freeze

      EN = {
        and: " and ",
        or: " or ",
        # Help
        intro: "mp is MinePractice's command line: install and play Minecraft from a terminal.",
        usage: "Usage:",
        commands: "Commands:",
        options: "Options:",
        global_options: "Options for every command:",
        examples: "Examples:",
        top_notes: "INSTANCE is an instance's id or name, ACCOUNT an account's id or player name.\n" \
                   "Run `mp help COMMAND` (or `mp COMMAND --help`) for a command's options and examples.",
        group_more: "Run `mp help %{command} SUBCOMMAND` for a subcommand's options and examples.",
        no_help: "there is no command %{command}",
        # Usage errors
        unknown_command: "unknown command \"%{command}\"",
        unknown_subcommand: "%{command} has no subcommand \"%{sub}\"",
        did_you_mean: "Did you mean `%{suggestion}`?",
        see_help: "Run `mp help` to see every command.",
        see_command_help: "Usage: %{usage}. Run `mp help %{command}` for more.",
        unknown_option: "%{command} has no option %{option}",
        ambiguous_option: "%{option} could mean %{candidates}",
        needs_value: "%{option} needs a value, e.g. %{example}",
        bad_value: "%{option} can't be %{value}: use %{values}",
        bad_number: "%{option} needs a whole number, e.g. %{example}",
        no_arguments: "%{command} takes no arguments, but got %{extra}",
        too_many: "%{command} takes only %{count}, but also got %{extra}",
        period: ".",
        needs_version: "%{command} needs a version, e.g. `%{example}`",
        needs_instance: "%{command} needs an instance, e.g. `%{example}`",
        needs_account: "%{command} needs an account, or \"offline\", e.g. `%{example}`",
        needs_address: "ping needs a server address, e.g. `mp ping mc.example.com`",
        needs_shell: "completions needs a shell: %{shells}",
        needs_key_value: "settings set needs a KEY and a VALUE, e.g. `mp settings set memory_mb 4096`",
        needs_user: "accounts add needs --user NAME (or --browser)",
        no_instance: "there is no instance \"%{id}\"",
        no_account: "there is no account \"%{id}\"",
        # Results
        installed: "Installed %{id} (Java: %{java})",
        exited: "Minecraft exited with code %{code}. Log: %{log}",
        exited_signal: "Minecraft was ended by signal %{signal}. Log: %{log}",
        started: "Started Minecraft (pid %{pid})",
        no_instances: "No instances yet. Make one with `mp instances create VERSION`.",
        created: "Created %{name} (id %{id}, Minecraft %{version})",
        deleted: "Deleted %{name}",
        deleted_with_folder: "Deleted %{name} and its own game folder",
        removed_loader: "Removed the mod loader from %{name}; it still plays in %{dir}",
        prepared: "%{name} has %{loader} and plays in %{dir}. Put mods in its mods folder.",
        removed_shader: "Removed the shader loader from %{name}; it still plays in %{dir}",
        prepared_shaders: "%{name} has %{shader} and plays in %{dir}. Put shader packs in its shaderpacks folder.",
        replaced_world: "Replaced %{world}; the old one is in %{path}",
        copied_as: "Copied %{from} as %{to}",
        cached_loaders: "(no connection: these are the lists saved last time)",
        loader_line: "%{name}: latest %{latest}; %{count} versions, newest %{newest}",
        beta: "beta",
        no_accounts: "No accounts: playing offline. Add one with `mp accounts add --user NAME`.",
        offline_row: "(a name of your choice)",
        playing_offline: "Playing offline",
        playing_as: "Playing as %{name}",
        signed_out: "Signed out and removed %{name}",
        signed_in: "Signed in as %{name} on %{server}; it plays from now on",
        password: "Password: ",
        open_and_enter: "Open %{uri}\nand enter the code %{code}. Waiting...",
        several_players: "%{user} has several players. Choose one with --profile:",
        no_servers: "No servers in %{file} yet: add some in the game's Multiplayer screen.",
        unreachable: "unreachable: %{message}",
        status_line: "%{online}/%{max} players, %{version}, %{latency} ms",
        set: "%{key} = %{value}",
        latest: "(latest)",
        # Mods and modpacks
        mods_offline: "(no connection: mods that weren't looked up before show their file names)",
        from_pack: "From the modpack %{name} %{number}",
        no_mods: "%{name} has no mods. Add some with `mp mods add`.",
        mod_off: "(off)",
        mod_installed: "(installed)",
        nothing_found: "Nothing found.",
        needs_mod: "%{command} needs an instance and a mod, e.g. `%{example}`",
        needs_pack: "%{command} needs a modpack, e.g. `%{example}`",
        mod_already: "%{name} already has %{mod}, in the version that fits best.",
        needed_by: "needed by %{mod}",
        keeps_version: "%{mod} stays at %{number}, though another version was asked for.",
        needed_but_off: "%{mod} is needed, but it is turned off.",
        goes_well_with: "Goes well with %{mods} (not installed).",
        add_ask: "Install all of this?",
        add_yes: "Yes, install",
        add_no: "No, change nothing",
        nothing_changed: "Nothing was changed.",
        mods_added: "Added %{mods} to %{name}",
        mod_enabled: "%{mod} is on",
        mod_disabled: "%{mod} is off",
        mod_removed: "Removed %{mod} from %{name}",
        still_needed: "%{mods} needed %{mod} and may not work without it.",
        override_jars: "%{count} of the pack's mods came inside it, not from Modrinth. Play it only if you trust its author.",
        optional_left_out: "Optional files left out: %{files}. --with-optional installs them too.",
        imported: "Imported %{name} (id %{id}, Minecraft %{version})",
        # Progress
        downloading: "Downloading: %{files} files, %{size}",
        copying: "Copying worlds: %{files} files, %{size}",
        stage: "%{stage}...",
        # Deleting
        delete_own: "This deletes %{name} and its own game folder, for good: %{dir}",
        delete_worlds: "Its %{count} worlds go with it: %{names}.",
        delete_one_world: "Its world %{names} goes with it.",
        delete_no_worlds: "It has no worlds.",
        delete_shared: "This deletes %{name}. Its worlds stay in %{dir}, where your other instances can still play them.",
        delete_custom: "This deletes %{name}. Its game folder, %{dir}, isn't touched.",
        delete_ask: "Delete %{name}?",
        delete_keep: "No, keep it",
        delete_yes: "Yes, delete it for good",
        delete_needs_yes: "instances delete asks before it deletes anything: add --yes to delete without asking",
        delete_anyway: "To delete it: `%{command}`",
        kept: "Nothing was deleted.",
        # Choosing
        choose_instance: "Which instance?",
        choose_account: "Which account?",
        choose_player: "%{user} has several players. Which one?",
        choose_conflict: "%{name}'s own folder already has worlds called %{worlds}. What should happen to them?",
        conflict_keep_both: "Keep both (the copy gets a new name)",
        conflict_replace: "Replace them (the old ones are kept in minepractice-backups)",
        conflict_skip: "Skip them (keep the ones that are there)",
        conflict_needs_answer: "%{name}'s own folder already has worlds called %{worlds}.\n" \
                               "Say what to do with them: --on-conflict keep-both, replace (the old one is kept " \
                               "in minepractice-backups) or skip.",
        picker_hint: "Up/Down to move, Enter to choose, Esc to cancel",
        cancelled: "Cancelled.",
        # PATH
        path_missing: "mp works, but typing `mp` in a new terminal won't find it: %{dir} isn't on your PATH.",
        path_shim: "To type `mp` instead of the AppImage's path, MinePractice can put a small `mp` in %{dir} " \
                   "that starts this AppImage.",
        path_shim_and_missing: "%{dir} isn't on your PATH yet either, so MinePractice would add it there too.",
        path_ask: "Set up `mp`?",
        path_add: "Add it for me",
        path_show: "Show me the command",
        path_later: "Not now",
        path_added: "Added %{dir} to your PATH in %{file}. Open a new terminal, and `mp` works there.",
        path_added_windows: "Added %{dir} to your PATH. Open a new terminal, and `mp` works there.",
        path_shim_written: "Put mp in %{dir}; it starts %{appimage}. Type `mp` in any terminal.",
        path_show_unix: "To type `mp` in new terminals, run this once, then open a new terminal:",
        path_show_windows: "To type `mp` in new terminals, add this folder to Path under \"User variables\" " \
                           "in Environment Variables (search the Start menu for \"environment\"):",
        path_could_not: "MinePractice couldn't change %{file} (%{reason}).",
        path_unknown_shell: "MinePractice doesn't know where your shell (%{shell}) keeps its PATH.",
        path_later_done: "OK. mp asks once more another time.",
        path_shim_missing: "mp: MinePractice is no longer at %{path}. Start the AppImage once from its new place, " \
                           "and mp follows it.",
      }.freeze

      ZH = {
        and: " 和 ",
        or: " 或 ",
        intro: "mp 是 MinePractice 的命令行：从一个终端安装并游玩 Minecraft。",
        usage: "用法：",
        commands: "命令：",
        options: "选项：",
        global_options: "适用于每一个命令的选项：",
        examples: "示例：",
        top_notes: "INSTANCE 是一个实例的 id 或名称，ACCOUNT 是一个账户的 id 或玩家名称。\n" \
                   "运行 `mp help COMMAND`（或 `mp COMMAND --help`）以获取一个命令的选项和示例。",
        group_more: "运行 `mp help %{command} SUBCOMMAND` 以获取一个子命令的选项和示例。",
        no_help: "没有命令 %{command}",
        unknown_command: "未知的命令 \"%{command}\"",
        unknown_subcommand: "%{command} 没有子命令 \"%{sub}\"",
        did_you_mean: "您是指 `%{suggestion}` 吗？",
        see_help: "运行 `mp help` 以看见每一个命令。",
        see_command_help: "用法：%{usage}。运行 `mp help %{command}` 以获取更多信息。",
        unknown_option: "%{command} 没有选项 %{option}",
        ambiguous_option: "%{option} 可能意味着 %{candidates}",
        needs_value: "%{option} 需要一个值，例如 %{example}",
        bad_value: "%{option} 不能是 %{value}：请使用 %{values}",
        bad_number: "%{option} 需要一个整数，例如 %{example}",
        no_arguments: "%{command} 不接受参数，但是得到了 %{extra}",
        too_many: "%{command} 只接受 %{count}，但是还得到了 %{extra}",
        period: "。",
        needs_version: "%{command} 需要一个版本，例如 `%{example}`",
        needs_instance: "%{command} 需要一个实例，例如 `%{example}`",
        needs_account: "%{command} 需要一个账户，或者 \"offline\"，例如 `%{example}`",
        needs_address: "ping 需要一个服务器地址，例如 `mp ping mc.example.com`",
        needs_shell: "completions 需要一个 shell：%{shells}",
        needs_key_value: "settings set 需要一个 KEY 和一个 VALUE，例如 `mp settings set memory_mb 4096`",
        needs_user: "accounts add 需要 --user NAME（或者 --browser）",
        no_instance: "没有实例 \"%{id}\"",
        no_account: "没有账户 \"%{id}\"",
        installed: "已安装 %{id}（Java：%{java}）",
        exited: "Minecraft 已退出，代码为 %{code}。日志：%{log}",
        exited_signal: "Minecraft 被信号 %{signal} 结束了。日志：%{log}",
        started: "已启动 Minecraft（pid %{pid}）",
        no_instances: "还没有实例。用 `mp instances create VERSION` 来制作一个。",
        created: "已制作 %{name}（id %{id}，Minecraft %{version}）",
        deleted: "已删除 %{name}",
        deleted_with_folder: "已删除 %{name} 和它自己的游戏文件夹",
        removed_loader: "已从 %{name} 移除模组加载器；它仍然在 %{dir} 中游玩",
        prepared: "%{name} 拥有 %{loader}，并在 %{dir} 中游玩。请将模组放进它的模组文件夹。",
        removed_shader: "已从 %{name} 移除光影加载器；它仍然在 %{dir} 中游玩",
        prepared_shaders: "%{name} 拥有 %{shader}，并在 %{dir} 中游玩。请将光影包放进它的光影包文件夹。",
        replaced_world: "已替换 %{world}；旧的那一个在 %{path} 中",
        copied_as: "已将 %{from} 复制为 %{to}",
        cached_loaders: "（没有连接：这些是上次被保存的列表）",
        loader_line: "%{name}：最新 %{latest}；%{count} 个版本，最新的 %{newest}",
        beta: "测试版",
        no_accounts: "没有账户：正在离线游玩。用 `mp accounts add --user NAME` 来添加一个。",
        offline_row: "（一个您选择的名称）",
        playing_offline: "正在离线游玩",
        playing_as: "正在作为 %{name} 游玩",
        signed_out: "已登出并移除 %{name}",
        signed_in: "已在 %{server} 上作为 %{name} 登录；从现在起它游玩",
        password: "密码：",
        open_and_enter: "请打开 %{uri}\n并键入代码 %{code}。正在等待…",
        several_players: "%{user} 拥有好几个玩家。请用 --profile 选择一个：",
        no_servers: "%{file} 中还没有服务器：请在游戏的多人游戏屏幕中添加一些。",
        unreachable: "无法到达：%{message}",
        status_line: "%{online}/%{max} 个玩家，%{version}，%{latency} 毫秒",
        set: "%{key} = %{value}",
        latest: "（最新）",
        mods_offline: "（没有连接：之前没有被查找过的模组显示它们的文件名）",
        from_pack: "来自整合包 %{name} %{number}",
        no_mods: "%{name} 没有模组。用 `mp mods add` 来添加一些。",
        mod_off: "（已停用）",
        mod_installed: "（已安装）",
        nothing_found: "没有找到任何东西。",
        needs_mod: "%{command} 需要一个实例和一个模组，例如 `%{example}`",
        needs_pack: "%{command} 需要一个整合包，例如 `%{example}`",
        mod_already: "%{name} 已经拥有 %{mod}，并且是最合适的版本。",
        needed_by: "被 %{mod} 需要",
        keeps_version: "%{mod} 停留在 %{number}，尽管另一个版本被要求了。",
        needed_but_off: "%{mod} 是被需要的，但是它已停用。",
        goes_well_with: "与 %{mods} 搭配良好（未安装）。",
        add_ask: "安装这一切？",
        add_yes: "是，安装",
        add_no: "不，什么也不更改",
        nothing_changed: "没有任何东西被更改。",
        mods_added: "已将 %{mods} 添加到 %{name}",
        mod_enabled: "已启用 %{mod}",
        mod_disabled: "已停用 %{mod}",
        mod_removed: "已从 %{name} 移除 %{mod}",
        still_needed: "%{mods} 需要 %{mod}，没有它可能不工作。",
        override_jars: "整合包中的 %{count} 个模组来自它的内部，而不是来自 Modrinth。请仅在您信任它的作者时游玩它。",
        optional_left_out: "可选文件被留下了：%{files}。--with-optional 也会安装它们。",
        imported: "已导入 %{name}（id %{id}，Minecraft %{version}）",
        downloading: "正在下载：%{files} 个文件，%{size}",
        copying: "正在复制世界：%{files} 个文件，%{size}",
        stage: "%{stage}…",
        delete_own: "这将永远地删除 %{name} 和它自己的游戏文件夹：%{dir}",
        delete_worlds: "它的 %{count} 个世界随它而去：%{names}。",
        delete_one_world: "它的世界 %{names} 随它而去。",
        delete_no_worlds: "它没有世界。",
        delete_shared: "这将删除 %{name}。它的世界停留在 %{dir} 中，在那里您的其他实例仍然可以玩它们。",
        delete_custom: "这将删除 %{name}。它的游戏文件夹 %{dir} 不会被触碰。",
        delete_ask: "删除 %{name}？",
        delete_keep: "不，保留它",
        delete_yes: "是，永远地删除它",
        delete_needs_yes: "instances delete 在删除任何东西之前都会询问：添加 --yes 以不询问即删除",
        delete_anyway: "要删除它：`%{command}`",
        kept: "没有任何东西被删除。",
        choose_instance: "哪一个实例？",
        choose_account: "哪一个账户？",
        choose_player: "%{user} 拥有好几个玩家。哪一个？",
        choose_conflict: "%{name} 自己的文件夹已经拥有叫做 %{worlds} 的世界。它们应该发生什么？",
        conflict_keep_both: "保留两者（副本得到一个新的名称）",
        conflict_replace: "替换它们（旧的那些被保留在 minepractice-backups 中）",
        conflict_skip: "跳过它们（保留在那里的那些）",
        conflict_needs_answer: "%{name} 自己的文件夹已经拥有叫做 %{worlds} 的世界。\n" \
                               "请说出如何处理它们：--on-conflict keep-both、replace（旧的那一个被保留在 " \
                               "minepractice-backups 中）或 skip。",
        picker_hint: "上/下箭头移动，Enter 选择，Esc 取消",
        cancelled: "已取消。",
        path_missing: "mp 工作，但是在一个新的终端中键入 `mp` 将找不到它：%{dir} 不在您的 PATH 上。",
        path_shim: "为了键入 `mp` 而不是 AppImage 的路径，MinePractice 可以在 %{dir} 中放置一个启动这个 AppImage 的小的 `mp`。",
        path_shim_and_missing: "%{dir} 也还不在您的 PATH 上，所以 MinePractice 也会把它添加到那里。",
        path_ask: "设置 `mp`？",
        path_add: "为我添加它",
        path_show: "向我显示命令",
        path_later: "现在不",
        path_added: "已在 %{file} 中将 %{dir} 添加到您的 PATH。请打开一个新的终端，`mp` 就能在那里工作。",
        path_added_windows: "已将 %{dir} 添加到您的 PATH。请打开一个新的终端，`mp` 就能在那里工作。",
        path_shim_written: "已将 mp 放进 %{dir}；它启动 %{appimage}。请在任何终端中键入 `mp`。",
        path_show_unix: "为了在新的终端中键入 `mp`，请运行这个一次，然后打开一个新的终端：",
        path_show_windows: "为了在新的终端中键入 `mp`，请在“环境变量”中将这个文件夹添加到“用户变量”下的 Path" \
                           "（在开始菜单中搜索“环境变量”）：",
        path_could_not: "MinePractice 无法更改 %{file}（%{reason}）。",
        path_unknown_shell: "MinePractice 不知道您的 shell（%{shell}）在哪里保存它的 PATH。",
        path_later_done: "好的。mp 会在另一个时间再询问一次。",
        path_shim_missing: "mp：MinePractice 不再位于 %{path}。请从它的新位置启动该 AppImage 一次，mp 就会跟随它。",
      }.freeze
    end
  end
end
