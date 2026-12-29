# Playing from a terminal: `mp`

MinePractice has a command line, `mp`, that does everything the window does:
install a version, make instances, prepare them for mods, sign in to a skin
server and play. This page shows it the way you'd use it, with what `mp`
prints; folder names are shortened, and a game's log is cut short.

## Getting `mp`

`mp` comes with the launcher; there is nothing else to install.

| You have | Run `mp` as |
| --- | --- |
| The AppImage (Linux) | `./MinePractice-0.5.3-x86_64.AppImage mp help` |
| The MSI (Windows) | `mp help`, after the first run (below) |
| The source code | `backend/bin/mp help` |

### The first time

The first time `mp` runs in a terminal and finds that a new terminal
wouldn't find it, it says so and offers to fix it:

```text
$ ./MinePractice-0.5.3-x86_64.AppImage mp version
0.5.3
To type `mp` instead of the AppImage's path, MinePractice can put a small `mp` in ~/.local/bin that starts this AppImage.
~/.local/bin isn't on your PATH yet either, so MinePractice would add it there too.
Set up `mp`? Add it for me
Put mp in ~/.local/bin; it starts /home/you/Downloads/MinePractice-0.5.3-x86_64.AppImage. Type `mp` in any terminal.
Added ~/.local/bin to your PATH in ~/.bashrc. Open a new terminal, and `mp` works there.
```

You choose from a list with the arrow keys:

- **Add it for me** changes one place: one line at the end of your shell's
  settings (`~/.bashrc`, `~/.zshrc` or fish's `config.fish`; `~/.bash_profile`
  on a Mac), or your user PATH on Windows, which every new cmd and PowerShell
  window reads. Nothing that is there already is changed.
- **Show me the command** prints the command and changes nothing.
- **Not now** asks again once, another time.

Your answer is remembered, and `mp` never asks in a script.

You can also do this without a terminal: in the window, open **Advanced
options** and choose **Set up mp** under **Command line**. It does what
**Add it for me** does, and says whether `mp` is ready.

For the AppImage, `~/.local/bin/mp` is a small script that starts the
AppImage. When you move the AppImage or download a newer one, start it once
(the window or `mp`), and the script follows it. If it can't find the
AppImage, it says where it last was instead of failing with "No such file".

## A session

```text
$ mp instances create 1.21.4
Created 1.21.4 (id 1.21.4, Minecraft 1.21.4)

$ mp instances create 1.8.9 --name Classic
Created Classic (id classic, Minecraft 1.8.9)

$ mp instances
1.21.4               1.21.4                   1.21.4       ~/.local/share/minepractice/game
classic              Classic                  1.8.9        ~/.local/share/minepractice/game

$ mp launch 1.21.4 --name Steve
Downloading: 2814/4051 files, 372.4/604.0 MB, 11.8 MB/s
```

The download line updates in place. Once the game starts, its log scrolls
by, and when you close Minecraft, `mp` ends too:

```text
Started Minecraft (pid 48121)
[14:02:11] [Render thread/INFO]: Setting user: Steve
...
Minecraft exited with code 0. Log: ~/.local/share/minepractice/logs/1.21.4.log
```

Mods work the same way:

```text
$ mp loaders 1.21.4
Fabric: latest 0.20.1; 255 versions, newest 0.20.1, 0.20.0, 0.19.5, 0.19.4, 0.19.3
Quilt: latest 0.30.2; 312 versions, newest 0.31.0-beta.8 (beta), 0.31.0-beta.7 (beta), 0.31.0-beta.6 (beta), 0.30.2, 0.31.0-beta.5 (beta)

$ mp instances prepare-mods 1.21.4
1.21.4 has Fabric 0.20.1 and plays in ~/.local/share/minepractice/instances/1.21.4/game. Put mods in its mods folder.

$ mp mods search 1.21.4 "mod menu"
$ mp mods add 1.21.4 modmenu
$ mp mods list 1.21.4
```

`mp mods add` also installs what the mod needs, and says what that is; in a
terminal it asks first. A whole modpack becomes a new instance:

```text
$ mp modpacks import fabulously-optimized
Imported Fabulously Optimized (id fabulously-optimized, Minecraft 1.21.1)
$ mp modpacks import ./MyPack.mrpack --name "My pack"
```

Mods are programs that run with your rights: add only ones you trust.

## Help

`mp help` lists every command. Every command has its own help, three ways:
`mp help launch`, `mp launch --help` and `mp launch -h`. It's short: what
the command does, its options, and examples you can copy (the part after
`#` is a comment, so a whole line pastes into a shell as it is).

```text
$ mp help instances prepare-mods
Install a mod loader (Fabric unless you say otherwise).

Usage:
  mp instances prepare-mods INSTANCE [options]

Options:
  --loader LOADER           fabric or quilt
  --loader-version VERSION  This loader version instead of the latest (see `mp loaders`)
  --on-conflict ANSWER      What to do with worlds of the same name: keep-both, replace or skip

Examples:
  mp instances prepare-mods 1.21.4                 # the latest Fabric
  mp instances prepare-mods 1.21.4 --loader quilt  # the latest Quilt

An instance that plays in the shared folder gets a folder of its own, with copies of your worlds; the shared folder keeps its copies.
In a terminal, leave INSTANCE out to choose it from a list.
```

## Typos

`mp` guesses what you meant, for commands, options and their values:

```text
$ mp lanuch 1.21.4
mp: unknown command "lanuch"
Did you mean `mp launch`?

$ mp launch 1.21.4 --nmae Steve
mp: launch has no option --nmae
Did you mean `--name`?
Usage: mp launch INSTANCE [options]. Run `mp help launch` for more.

$ mp instances prepare-mods classic --loader fabirc
mp: --loader can't be "fabirc": use fabric or quilt
Did you mean `--loader fabric`?
Usage: mp instances prepare-mods INSTANCE [options]. Run `mp help instances prepare-mods` for more.
```

## Choosing from a list

Where a command needs an instance or an account and you leave it out,
`mp` shows the list to choose from, with the same columns as `mp instances`
or `mp accounts`: Up and Down to move, Enter to choose, Esc or Ctrl+C to
cancel. The list goes away when you choose, and one line says what you
chose:

```text
$ mp launch
Which instance? Classic
```

It also asks when you sign in to an account with several players, and when
an instance getting its own folder already has worlds of the same names.
Outside a terminal (in a script, or with output going to a file), `mp`
never asks: it says what is missing instead.

## Deleting

`mp instances delete` says exactly what goes, then asks. The answer it
starts on is **No**:

```text
$ mp instances delete mods
This deletes Mods and its own game folder, for good: ~/.local/share/minepractice/instances/mods/game
Its 2 worlds go with it: Castle and Farm.
Delete Mods? No, keep it
Nothing was deleted.
```

An instance that plays in the shared game folder, or a folder you chose,
takes no worlds with it; `mp` says that instead. Scripts add `--yes`:

```text
$ mp instances delete classic --yes
This deletes Classic. Its worlds stay in ~/.local/share/minepractice/game, where your other instances can still play them.
Deleted Classic
```

## 中文

`mp` speaks Simplified Chinese when your system does (`LANG=zh_CN.UTF-8`),
or, where the system says nothing (Windows, usually), when you chose 中文 in
the launcher's window. `--lang zh` and `--lang en` choose for one command.

```text
$ mp --lang zh instances delet
mp: instances 没有子命令 "delet"
您是指 `mp instances delete` 吗？
用法：mp instances。运行 `mp help instances` 以获取更多信息。
```

Ids, folders, `--json` and the game's log are the same in both languages.
An error from the launcher's core comes with a Chinese explanation in front
and its English details after it, as in the window.

## Tab completion

`mp completions SHELL` prints a completion script for bash, zsh, fish or
PowerShell (5.1 and 7). Install it once, then open a new terminal:

```sh
mp completions bash > ~/.local/share/bash-completion/completions/mp
mp completions zsh > ~/.zfunc/_mp          # with ~/.zfunc in your fpath
mp completions fish > ~/.config/fish/completions/mp.fish
```

```powershell
mp completions powershell >> $PROFILE
```

Tab then completes commands, options, their values, and the ids of your
instances and accounts. cmd has no programmable completion.

## In scripts

- Results go to stdout; progress, questions, warnings and errors to stderr.
- `--json` on `versions`, `instances`, `mods`, `modpacks search`, `accounts`, `loaders`, `settings`,
  `servers`, `ping` and `paths` prints the launcher's own JSON, the same
  in every language.
- Exit codes: 0 when it worked, 1 when it couldn't be done, 2 when the
  command line was wrong (a typo, a missing argument, a delete without
  `--yes`).
- Colors only appear on a terminal, never with `NO_COLOR` set or with
  `--no-color`, and they never carry anything on their own: the `*` that
  marks the account that plays, the `>` in lists and the words stay.
- `mp` never waits for an answer when stdin or stdout isn't a terminal.

## From Python

The [`minepractice` package](../python/README.md) drives the same launcher
from Python, with progress and the game's log as they happen:

```python
from minepractice import MinePractice

with MinePractice() as mp:
    mp.launch("1.21.4", on_log=lambda entry: print(entry["message"]))
```
