# frozen_string_literal: true

require_relative "../download_source"
require_relative "../loaders"
require_relative "../settings"
require_relative "../shaders"
require_relative "../version_manifest"

module MinePractice
  class CLI
    # An option of a command. +flags+ are its spellings ("--yes", "-y"), +arg+
    # the name of its value (nil for a switch), +values+ the values it
    # accepts (nil for any, Integer for a whole number). +help+ is
    # [English, Chinese].
    Option = Data.define(:flags, :key, :arg, :values, :help) do
      def long = flags.first
      def switch? = arg.nil?
    end

    # A command, or a subcommand ("instances delete"). +args+ name its
    # arguments, "[...]" when optional; INSTANCE and ACCOUNT can be chosen
    # from a list in a terminal (+picks+). +examples+ are [command line,
    # [English, Chinese]] pairs. A command with +subcommands+ runs the one
    # marked +default+ when it is given none.
    Command = Data.define(:path, :args, :summary, :options, :examples, :notes, :subcommands, :default, :picks,
                          :hidden) do
      def name = path.last
      def full_name = path.join(" ")
      def subcommand(name) = subcommands.find { |c| c.name == name }
      def default_subcommand = subcommands.find(&:default)
      def option(flag) = options.find { |o| o.flags.include?(flag) }
      def group? = subcommands.any?
    end

    # The one table the parser, the help, the suggestions and the shell
    # completions are all made from, so they can't disagree.
    module Commands
      module_function

      def option(flags, key, arg = nil, help, values: nil)
        Option.new(flags: Array(flags), key: key, arg: arg, values: values, help: help)
      end

      def command(path, summary, args: [], options: [], examples: [], notes: [], subcommands: [], default: false,
                  picks: nil, hidden: false)
        Command.new(path: Array(path), args: args, summary: summary, options: options, examples: examples,
                    notes: notes, subcommands: subcommands, default: default, picks: picks, hidden: hidden)
      end

      JSON_OPTION = option("--json", :json, ["Print JSON, for scripts", "输出 JSON，用于脚本"])

      GLOBAL = [
        option("--lang", :lang, "LANG", ["Speak English (en) or Chinese (zh), whatever the system's language",
                                         "说英语 (en) 或中文 (zh)，无论系统的语言是什么"], values: %w[en zh]),
        option("--no-color", :no_color, ["Plain text, without colors", "纯文本，没有颜色"]),
        option(["--help", "-h"], :help, ["Show the help of a command", "显示一个命令的帮助"]),
      ].freeze

      SHELLS = %w[bash zsh fish powershell].freeze
      CONFLICTS = { "keep-both" => "keep_both", "replace" => "replace", "skip" => "skip" }.freeze

      INSTANCE_NOTE = ["In a terminal, leave INSTANCE out to choose it from a list.",
                       "在终端中，省略 INSTANCE 即可从一个列表中选择它。"].freeze
      ACCOUNT_NOTE = ["In a terminal, leave ACCOUNT out to choose it from a list.",
                      "在终端中，省略 ACCOUNT 即可从一个列表中选择它。"].freeze

      ALL = [
        command("launch", ["Install if needed, then play", "如有必要则安装，然后游玩"],
                args: ["INSTANCE"], picks: :instance,
                options: [
                  option("--name", :name, "NAME", ["Play offline as NAME", "以 NAME 离线游玩"]),
                  option("--account", :account, "ACCOUNT", ["Play with a skin-server account, or \"offline\"",
                                                            "用一个皮肤服务器账户游玩，或者 \"offline\""]),
                  option("--memory", :memory, "MB", ["Memory for the game, in MB", "给游戏的内存，以 MB 为单位"],
                         values: Integer),
                ],
                examples: [
                  ["mp launch 1.21.4", ["play with your settings and the account `accounts use` chose",
                                        "用您的设置和 `accounts use` 选择的账户游玩"]],
                  ["mp launch 1.21.4 --name Steve", ["play offline as Steve", "以 Steve 离线游玩"]],
                  ["mp launch 1.21.4 --memory 4096", ["give the game 4 GB", "给游戏 4 GB"]],
                ],
                notes: [["INSTANCE is an instance's id or name. The game's log goes to the terminal; " \
                         "when the game exits, so does mp.",
                         "INSTANCE 是一个实例的 id 或名称。游戏的日志去往终端；当游戏退出时，mp 也退出。"],
                        INSTANCE_NOTE]),
        command("install", ["Download everything a version needs, Java included", "下载一个版本需要的一切，包括 Java"],
                args: ["VERSION"],
                examples: [["mp install 1.21.4", ["get 1.21.4 ready to play", "让 1.21.4 准备好游玩"]]]),
        command("versions", ["List Minecraft versions", "列出 Minecraft 版本"],
                options: [
                  option("--type", :type, "TYPE", ["Only this type: release, snapshot, old_beta or old_alpha",
                                                   "仅这个类型：release、snapshot、old_beta 或 old_alpha"],
                         values: VersionManifest::TYPES),
                  option("--all", :all, ["Every version, not only releases", "每一个版本，不仅仅是正式版"]),
                  JSON_OPTION,
                ],
                examples: [
                  ["mp versions", ["releases, newest first", "正式版，最新的在前"]],
                  ["mp versions --type snapshot", ["snapshots only", "仅快照"]],
                  ["mp versions --all --json", ["every version, as JSON", "每一个版本，作为 JSON"]],
                ]),
        command("instances", ["List, make and delete instances, and prepare them for mods",
                              "列出、制作和删除实例，并为添加模组作准备"],
                subcommands: [
                  command(%w[instances list], ["List instances", "列出实例"], default: true,
                          options: [JSON_OPTION],
                          examples: [["mp instances", ["every instance, with its version and game folder",
                                                       "每一个实例，连同它的版本和游戏文件夹"]]]),
                  command(%w[instances create], ["Make an instance that plays VERSION", "制作一个游玩 VERSION 的实例"],
                          args: ["VERSION"],
                          options: [option("--name", :name, "NAME", ["Name it NAME (default: the version)",
                                                                    "将它命名为 NAME（默认：版本）"])],
                          examples: [
                            ["mp instances create 1.21.4", ["an instance with the id 1.21.4", "一个 id 为 1.21.4 的实例"]],
                            ["mp instances create 1.20.1 --name \"Old world\"",
                             ["an instance called Old world", "一个叫做 Old world 的实例"]],
                          ]),
                  command(%w[instances delete], ["Delete an instance, and its own game folder if it has one",
                                                 "删除一个实例，以及它自己的游戏文件夹（如果它有一个）"],
                          args: ["INSTANCE"], picks: :instance,
                          options: [option(["--yes", "-y"], :yes, ["Don't ask first (scripts need this)",
                                                                   "不要首先询问（脚本需要这个）"])],
                          examples: [
                            ["mp instances delete 1.21.4", ["says what goes, then asks", "说出什么会被删除，然后询问"]],
                            ["mp instances delete 1.21.4 --yes", ["deletes without asking", "不询问即删除"]],
                          ],
                          notes: [["The shared game folder and folders you named are never deleted: " \
                                   "other instances may play in them.",
                                   "共用的游戏文件夹和您命名的文件夹从不被删除：其他实例可能在其中游玩。"],
                                  INSTANCE_NOTE]),
                  command(%w[instances prepare-mods], ["Install a mod loader (Fabric unless you say otherwise)",
                                                       "安装一个模组加载器（除非您另有说明，否则是 Fabric）"],
                          args: ["INSTANCE"], picks: :instance,
                          options: [
                            option("--loader", :loader, "LOADER", ["Mod loader name (fabric, forge, neoforge or quilt)",
                                                                   "模组加载器名称（fabric、forge、neoforge 或 quilt）"],
                                   values: Loaders::IDS),
                            option("--loader-version", :loader_version, "VERSION",
                                   ["This loader version instead of the latest (see `mp loaders`)",
                                    "这个加载器版本，而不是最新的（请参见 `mp loaders`）"]),
                            option("--on-conflict", :on_conflict, "ANSWER",
                                   ["What to do with worlds of the same name: keep-both, replace or skip",
                                    "如何处理同名的世界：keep-both、replace 或 skip"],
                                   values: CONFLICTS.keys),
                          ],
                          examples: [
                            ["mp instances prepare-mods 1.21.4", ["the latest Fabric", "最新的 Fabric"]],
                            ["mp instances prepare-mods 1.21.4 --loader quilt", ["the latest Quilt", "最新的 Quilt"]],
                          ],
                          notes: [["An instance that plays in the shared folder gets a folder of its own, " \
                                   "with copies of your worlds; the shared folder keeps its copies.",
                                   "在共用文件夹中游玩的实例会得到一个它自己的文件夹，连同您的世界的副本；共用文件夹保留它的副本。"],
                                  INSTANCE_NOTE]),
                  command(%w[instances remove-loader], ["Remove the mod loader; the instance keeps its folder",
                                                        "移除模组加载器；该实例保留它的文件夹"],
                          args: ["INSTANCE"], picks: :instance,
                          examples: [["mp instances remove-loader 1.21.4", ["play 1.21.4 without mods again",
                                                                            "再次不带模组地游玩 1.21.4"]]],
                          notes: [INSTANCE_NOTE]),
                  command(%w[instances prepare-shaders], ["Install a shader loader (Iris unless you say otherwise)",
                                                          "安装一个光影加载器（除非您另有说明，否则是 Iris）"],
                          args: ["INSTANCE"], picks: :instance,
                          options: [
                            option("--shader", :shader, "SHADER", ["iris or optifine", "iris 或 optifine"],
                                   values: Shaders::IDS),
                            option("--shader-version", :shader_version, "VERSION",
                                   ["This shader loader version instead of the latest (see `mp shaders`)",
                                    "这个光影加载器版本，而不是最新的（请参见 `mp shaders`）"]),
                            option("--on-conflict", :on_conflict, "ANSWER",
                                   ["What to do with worlds of the same name: keep-both, replace or skip",
                                    "如何处理同名的世界：keep-both、replace 或 skip"],
                                   values: CONFLICTS.keys),
                          ],
                          examples: [
                            ["mp instances prepare-shaders 1.21.4", ["the latest Iris (with Fabric and Sodium)",
                                                                     "最新的 Iris（附带 Fabric 和 Sodium）"]],
                            ["mp instances prepare-shaders 1.21.4 --shader optifine", ["the latest OptiFine",
                                                                                       "最新的 OptiFine"]],
                          ],
                          notes: [["Iris runs on Fabric or Quilt and adds Sodium. OptiFine runs on vanilla only. " \
                                   "An instance on the shared folder gets a folder of its own, with copies of your worlds.",
                                   "Iris 在 Fabric 或 Quilt 上运行并添加 Sodium。OptiFine 仅在原版上运行。" \
                                   "在共用文件夹中游玩的实例会得到一个它自己的文件夹，连同您的世界的副本。"],
                                  INSTANCE_NOTE]),
                  command(%w[instances remove-shader], ["Remove the shader loader; the instance keeps its folder",
                                                        "移除光影加载器；该实例保留它的文件夹"],
                          args: ["INSTANCE"], picks: :instance,
                          examples: [["mp instances remove-shader 1.21.4", ["play 1.21.4 without shaders again",
                                                                             "再次不带光影地游玩 1.21.4"]]],
                          notes: [INSTANCE_NOTE]),
                ]),
        command("mods", ["Find, add and remove an instance's mods, from Modrinth",
                         "从 Modrinth 查找、添加和移除一个实例的模组"],
                subcommands: [
                  command(%w[mods list], ["List an instance's mods", "列出一个实例的模组"], default: true,
                          args: ["INSTANCE"], picks: :instance, options: [JSON_OPTION],
                          examples: [["mp mods list 1.21.4", ["every mod, and whether it is on", "每一个模组，以及它是否已停用"]]],
                          notes: [INSTANCE_NOTE]),
                  command(%w[mods search], ["Search Modrinth for mods that fit an instance",
                                            "在 Modrinth 上搜索适合一个实例的模组"],
                          args: ["INSTANCE", "[WORDS]"], options: [JSON_OPTION],
                          examples: [["mp mods search 1.21.4 minimap", ["mods about minimaps", "关于小地图的模组"]],
                                     ["mp mods search 1.21.4", ["the most downloaded mods", "下载最多的模组"]]],
                          notes: [["Put several words in quotes.", "请将几个词放进引号中。"]]),
                  command(%w[mods add], ["Install a mod, with everything it needs", "安装一个模组，连同它需要的一切"],
                          args: %w[INSTANCE MOD],
                          options: [
                            option("--mod-version", :mod_version, "ID", ["This version (Modrinth's id for it) instead of the best one",
                                                                         "这个版本（Modrinth 给它的 id），而不是最好的那一个"]),
                            option(["--yes", "-y"], :yes, ["Don't ask when other mods come with it",
                                                           "当其他模组随它而来时不要询问"]),
                          ],
                          examples: [["mp mods add 1.21.4 modmenu", ["the name from `mp mods search`",
                                                                     "来自 `mp mods search` 的名称"]]],
                          notes: [["The instance needs a mod loader: see `mp help instances prepare-mods`. " \
                                   "Mods are programs: add only ones you trust.",
                                   "该实例需要一个模组加载器：请参见 `mp help instances prepare-mods`。" \
                                   "模组是程序：请仅添加您信任的那些。"]]),
                  command(%w[mods enable], ["Turn a mod back on", "重新启用一个模组"], args: %w[INSTANCE MOD],
                          examples: [["mp mods enable 1.21.4 modmenu", ["play with it again", "再次带着它游玩"]]]),
                  command(%w[mods disable], ["Turn a mod off, without removing it", "停用一个模组，而不移除它"],
                          args: %w[INSTANCE MOD],
                          examples: [["mp mods disable 1.21.4 modmenu", ["play without it", "不带着它游玩"]]]),
                  command(%w[mods remove], ["Remove a mod; what it needed stays", "移除一个模组；它所需要的那些留下"],
                          args: %w[INSTANCE MOD],
                          examples: [["mp mods remove 1.21.4 modmenu", ["take it out", "将它取出"]]]),
                ]),
        command("modpacks", ["Find modpacks on Modrinth, and import them as new instances",
                             "在 Modrinth 上查找整合包，并将它们导入为新的实例"],
                subcommands: [
                  command(%w[modpacks search], ["Search Modrinth for modpacks", "在 Modrinth 上搜索整合包"], default: true,
                          args: ["[WORDS]"], options: [JSON_OPTION],
                          examples: [["mp modpacks search optimized", ["packs about it", "关于它的整合包"]],
                                     ["mp modpacks", ["the most downloaded packs", "下载最多的整合包"]]],
                          notes: [["Put several words in quotes.", "请将几个词放进引号中。"]]),
                  command(%w[modpacks import], ["Make a new instance from a modpack", "从一个整合包制作一个新的实例"],
                          args: ["PACK"],
                          options: [
                            option("--name", :name, "NAME", ["Name the instance NAME (default: the pack's name)",
                                                             "将该实例命名为 NAME（默认：整合包的名称）"]),
                            option("--pack-version", :pack_version, "ID", ["This version (Modrinth's id for it) instead of the newest",
                                                                           "这个版本（Modrinth 给它的 id），而不是最新的"]),
                            option("--with-optional", :with_optional, ["Also install the pack's optional files",
                                                                       "也安装整合包的可选文件"]),
                          ],
                          examples: [
                            ["mp modpacks import fabulously-optimized", ["from Modrinth", "从 Modrinth"]],
                            ["mp modpacks import ./MyPack.mrpack --name \"My pack\"", ["from a file", "从一个文件"]],
                          ],
                          notes: [["PACK is the name from `mp modpacks search`, or a file ending in .mrpack. " \
                                   "Mods are programs: import only packs you trust.",
                                   "PACK 是来自 `mp modpacks search` 的名称，或者一个以 .mrpack 结尾的文件。" \
                                   "模组是程序：请仅导入您信任的整合包。"]]),
                ]),
        command("loaders", ["List the mod loader versions for a Minecraft version",
                            "列出适用于一个 Minecraft 版本的模组加载器版本"],
                args: ["VERSION"], options: [JSON_OPTION],
                examples: [["mp loaders 1.21.4", ["the newest versions of each loader", "每一个加载器的最新版本"]]]),
        command("shaders", ["List the Iris and OptiFine versions for a Minecraft version",
                            "列出适用于一个 Minecraft 版本的 Iris 和 OptiFine 版本"],
                args: ["VERSION"],
                options: [
                  option("--loader", :loader, "LOADER", ["Mod loader for Iris (fabric, forge, neoforge or quilt)",
                                                         "用于 Iris 的模组加载器（fabric、forge、neoforge 或 quilt）"],
                         values: Loaders::IDS),
                  JSON_OPTION,
                ],
                examples: [["mp shaders 1.21.4", ["the newest versions of each shader loader",
                                                    "每一个光影加载器的最新版本"]]]),
        command("accounts", ["Sign in to LittleSkin or another skin server, and choose who plays",
                             "登录到 LittleSkin 或另一个皮肤服务器，并选择谁来游玩"],
                subcommands: [
                  command(%w[accounts list], ["List skin-server accounts (* plays)", "列出皮肤服务器账户（* 游玩）"],
                          default: true, options: [JSON_OPTION],
                          examples: [["mp accounts", ["who can play, and who does", "谁可以游玩，以及谁在游玩"]]]),
                  command(%w[accounts add], ["Sign in to SERVER (LittleSkin unless you say otherwise)",
                                             "登录到 SERVER（除非您另有说明，否则是 LittleSkin）"],
                          args: ["[SERVER]"],
                          options: [
                            option("--user", :user, "NAME", ["Your email or user name there; asks for the password",
                                                             "您在那里的电子邮件或用户名；会询问密码"]),
                            option("--profile", :profile, "PLAYER", ["The player to use, if you have several",
                                                                     "要使用的玩家，如果您有好几个"]),
                            option("--browser", :browser, ["Sign in through the browser, where the server offers it",
                                                           "通过浏览器登录，在服务器提供它的地方"]),
                          ],
                          examples: [
                            ["mp accounts add --user you@example.com", ["sign in to LittleSkin", "登录到 LittleSkin"]],
                            ["mp accounts add skin.example.com --user you", ["another skin server", "另一个皮肤服务器"]],
                          ],
                          notes: [["The password goes to the skin server only, and is never saved. " \
                                   "With several players and no --profile, a terminal lets you choose one.",
                                   "密码只去往皮肤服务器，并且从不被保存。有好几个玩家而没有 --profile 时，终端让您选择一个。"]]),
                  command(%w[accounts use], ["Play with ACCOUNT, or \"offline\"", "用 ACCOUNT 游玩，或者 \"offline\""],
                          args: ["ACCOUNT"], picks: :account,
                          examples: [["mp accounts use Steve", ["Steve plays from now on", "从现在起 Steve 游玩"]],
                                     ["mp accounts use offline", ["play offline again", "再次离线游玩"]]],
                          notes: [["ACCOUNT is an account's id or player name.", "ACCOUNT 是一个账户的 id 或玩家名称。"],
                                  ACCOUNT_NOTE]),
                  command(%w[accounts remove], ["Sign out and forget ACCOUNT", "登出并忘记 ACCOUNT"],
                          args: ["ACCOUNT"], picks: :account,
                          examples: [["mp accounts remove Steve", ["sign Steve out", "将 Steve 登出"]]],
                          notes: [ACCOUNT_NOTE]),
                ]),
        command("settings", ["Show or change the settings", "显示或更改设置"],
                subcommands: [
                  command(%w[settings show], ["Show the settings", "显示设置"], default: true, options: [JSON_OPTION],
                          examples: [["mp settings", ["every setting and its value", "每一个设置和它的值"]]]),
                  command(%w[settings set], ["Change a setting", "更改一个设置"], args: %w[KEY VALUE],
                          examples: [
                            ["mp settings set download_source bmclapi",
                             ["download from the BMCLAPI mirror (faster in mainland China)",
                              "从 BMCLAPI 镜像下载（在中国大陆更快）"]],
                            ["mp settings set memory_mb 4096", ["give games 4 GB", "给游戏 4 GB"]],
                          ],
                          notes: [["KEY is one of #{Settings::DEFAULTS.keys.join(', ')}.",
                                   "KEY 是 #{Settings::DEFAULTS.keys.join('、')} 之一。"]]),
                ]),
        command("servers", ["List the servers in an instance's multiplayer list, with their status",
                            "列出一个实例的多人游戏列表中的服务器，连同它们的状态"],
                args: ["INSTANCE"], picks: :instance, options: [JSON_OPTION],
                examples: [["mp servers 1.21.4", ["who is online on your servers", "谁在您的服务器上在线"]]],
                notes: [INSTANCE_NOTE]),
        command("ping", ["Show a server's status (MOTD, players, version)", "显示一个服务器的状态（今日消息、玩家、版本）"],
                args: ["ADDRESS"], options: [JSON_OPTION],
                examples: [["mp ping mc.example.com", ["port 25565 unless you add one", "端口 25565，除非您添加一个"]]]),
        command("paths", ["Show where the launcher keeps its data", "显示启动器在哪里保存它的数据"],
                options: [JSON_OPTION],
                examples: [["mp paths", ["the data folder and the shared game folder", "数据文件夹和共用的游戏文件夹"]]]),
        command("completions", ["Print the tab completion script for a shell", "输出一个 shell 的 Tab 补全脚本"],
                args: ["SHELL"],
                examples: [
                  ["mp completions bash > ~/.local/share/bash-completion/completions/mp", ["bash", "bash"]],
                  ["mp completions zsh > ~/.zfunc/_mp", ["zsh (with ~/.zfunc in fpath)", "zsh（fpath 中有 ~/.zfunc）"]],
                  ["mp completions fish > ~/.config/fish/completions/mp.fish", ["fish", "fish"]],
                  ["mp completions powershell >> $PROFILE", ["PowerShell 5.1 and 7", "PowerShell 5.1 和 7"]],
                ],
                notes: [["SHELL is #{SHELLS.join(', ')}. Open a new terminal afterwards.",
                         "SHELL 是 #{SHELLS.join('、')}。之后请打开一个新的终端。"]]),
        command("serve", ["Speak the JSON-lines protocol on stdin and stdout (what the window uses)",
                          "在 stdin 和 stdout 上说 JSON 行协议（窗口所使用的）"],
                notes: [["See docs/PROTOCOL.md.", "请参见 docs/PROTOCOL.md。"]]),
        command("version", ["Print the launcher's version", "输出启动器的版本"]),
        command("help", ["Show the help, or a command's", "显示帮助，或者一个命令的帮助"], args: ["[COMMAND]"],
                examples: [["mp help launch", ["the options of launch", "launch 的选项"]],
                           ["mp help instances delete", ["the options of a subcommand", "一个子命令的选项"]]]),
        command("__complete", ["Tab completion for the scripts of `mp completions`", "用于 `mp completions` 的脚本的 Tab 补全"],
                hidden: true),
        command("__refresh-shim", ["Point the AppImage's mp at this AppImage", "将 AppImage 的 mp 指向这个 AppImage"],
                hidden: true),
      ].freeze

      def find(name) = ALL.find { |c| c.name == name }
      def visible = ALL.reject(&:hidden)

      # The command a list of words names, and how many of them it used:
      # ["instances", "delete", "x"] is "instances delete", 2.
      def resolve(words)
        top = find(words[0]) or return [nil, 0]
        return [top, 1] unless top.group?

        sub = top.subcommand(words[1].to_s)
        sub ? [sub, 2] : [top, 1]
      end
    end
  end
end
