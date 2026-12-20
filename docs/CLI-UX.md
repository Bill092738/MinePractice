# The `mp` command line: interaction design

Status: implemented in 0.5.3 (steps 1 to 8, the protocol's 2.1
handshake and the Python package in `python/`); written as a design
proposal by 圆头耄耋 at Bill's request on 2026-12-18. The player's guide is
[CLI.md](CLI.md). "Where `mp` stands today" below describes 0.5.1, before
the work. The goal: bring `mp` up to the interaction
standard of [Bun](https://bun.sh), the JavaScript runtime and package
manager whose CLI is the current reference for how a developer tool
feels to use. This document says what that standard consists of,
where `mp` already meets it, and what to build, in what order.

## What "the Bun standard" means

Bun's CLI is not friendly because of any single feature. It is a set
of habits, applied everywhere:

1. **Help is a product surface.** `bun --help` and `bun <command>
   --help` are short, structured, and example-first: usage line, the
   handful of flags that matter, then copy-pasteable examples. Help
   is never a dump of every internal option.
2. **Errors teach.** A typo gets a suggestion ("did you mean
   `install`?"), a missing argument gets an example of the correct
   call, and the error names the fix, not just the fault. Exit codes
   are predictable.
3. **The terminal is used, politely.** Color and emphasis when
   output is a terminal, plain text when piped. Progress is one
   updating line or bar with counts, sizes, and speed; it never
   scrolls the screen away, and it disappears cleanly when done.
4. **Interactive when it helps, never when it blocks.** Prompts
   appear for genuine choices (which account, confirm a delete) with
   arrow-key selection and sensible defaults, and every prompt has a
   flag equivalent so scripts never hang waiting for input.
5. **Fast and quiet by default.** No banners, no chatter. Success is
   one line. The tool feels instant; where work is slow, progress
   reporting starts immediately.
6. **Machine-readable on request.** `--json` (or structured output)
   for anything a script might consume, stable enough to parse.
7. **Discoverable.** Shell completions, a man page or equivalent,
   and documentation that shows real sessions, not just flag lists.

## Where `mp` stands today

Measured against that list, the current CLI (backend/lib/minepractice/
cli.rb) is closer than most:

Already there:

- Top-level help in plain language, with INSTANCE/ACCOUNT explained.
- Errors that carry examples (`install needs a version, e.g. ...`)
  and empty states that say what to do next.
- One-line updating progress for downloads and world copies, on
  stderr, degrading to plain lines when not a terminal.
- `--json` on nearly every query command; exit codes 0/1/2 used
  consistently; password prompts do not echo; Ctrl+C cancels an
  operation instead of killing it mid-write.

Missing, in rough order of how much a user feels it:

1. **Per-command help.** `mp launch --help` does not exist; there is
   only the one top-level page. As commands grow (loaders arrived in
   0.5), this is the first thing that hurts.
2. **Did-you-mean.** `mp instal` is an unknown command, full stop.
   A suggestion costs a string-distance check against the command
   list and saves a round trip to the help page.
3. **Confirmation for destructive actions.** `instances delete`
   removes the instance and its own folder with no prompt. Bun-style:
   confirm interactively, `--yes` for scripts, and say exactly what
   will be deleted (including the folder path and world count).
4. **Color and emphasis.** Output is plain even on a terminal: no
   distinction between headings, values, warnings, and errors.
   Color must respect `NO_COLOR` and disappear when piped, and must
   never be the only carrier of meaning (the `*` marker stays).
5. **Interactive selection where a list already exists.** Picking an
   instance or account by typing its id is the script way; humans
   would rather arrow-key through `instances` or `accounts` when a
   command needs one and none was given. Every such prompt keeps its
   flag/argument equivalent. Selection is an arrow-key list (up/down
   to move, Enter to choose, Esc or Ctrl+C to cancel), not a typed
   number: it is the interaction players already know from the
   tools they use, and the list shows the same columns as the
   corresponding list command.
6. **Chinese output.** The UI speaks Simplified Chinese; the CLI is
   English-only, while the BMCLAPI mirror shows Chinese players are
   a real audience. Locale from the environment (`LANG`) with an
   override flag, falling back to English.
7. **Completions and a user-facing guide.** No shell completions, no
   man page; backend/README.md documents the CLI for developers, but
   there is no page that shows a player a real session end to end.

## Design rules for the work

- **Scripts are users too.** Nothing interactive may appear when
  stdin or stdout is not a terminal, and every prompt has a flag
  that answers it in advance. `--json` output shapes do not change
  for cosmetic reasons.
- **Stdout is data, stderr is talk.** Results and game logs on
  stdout; progress, prompts, warnings, and errors on stderr. This is
  already the convention; keep it.
- **One line for success.** Confirmations stay a single sentence
  naming what happened and, where useful, the next step (`Put mods
  in its mods folder` is the model).
- **No new dependencies.** The backend is Ruby standard library
  only. Color is ANSI codes by hand; prompts and selection are
  `io/console` raw-mode reads; string distance is a dozen lines.
  If a feature seems to need a gem, it is out of scope.
- **Windows 7 era terminals are the floor.** The launcher is headed
  for Windows 7 adaptation, so assume a console with limited ANSI
  support: color and cursor movement must degrade gracefully, and
  nothing may depend on a modern terminal's features. Test the
  plain path, not just the pretty one.
- **Speed is a feature.** Help, lists, and errors must stay instant;
  no network on paths that do not need it (the loaders list already
  falls back to cache and says so).

## Suggested order

Each step ships alone and is visible on its own:

1. Per-command help (`mp <command> --help`, `mp help <command>`),
   example-first, generated from one table so it cannot drift from
   the parser.
2. Did-you-mean for commands and subcommands, plus flag suggestions
   for near-miss options.
3. Delete confirmation with `--yes`, naming the folder and worlds
   at stake.
4. Color/emphasis layer with `NO_COLOR` and pipe detection.
5. Interactive pickers for instance/account where a command needs
   one and got none (terminal only, Esc/Ctrl+C cancels cleanly).
6. Chinese localization of CLI strings, locale-detected.
7. Shell completions (bash/zsh/fish/PowerShell) and a user-facing
   CLI guide page with real sessions.
8. First-run PATH setup, as designed below. It is last only because
   it touches packaging (AppImage shim, MSI folder); the check
   itself is small.

## First run: getting `mp` onto PATH

Decided: `mp` belongs on PATH, and the first run is where that
happens. The reference is Claude Code's installer, with one
improvement. Claude Code installs into `~/.local/bin`, detects when
that folder is not on PATH, and ends its output with a setup note
naming the problem and printing the exact command that fixes it —
but it does not apply the fix, so a player who misses the note is
left with `command not found` and no idea why. `mp` should detect
the same situation and offer to do the work, with consent:

- On first run in a terminal, if the folder containing `mp` is not
  on PATH, say so in plain language, including the consequence:
  the launcher works, but typing `mp` in a new terminal will not
  find it until the folder is added.
- Offer an arrow-key list: **add it for me** (the default), **show
  me the command** (print it, change nothing), **not now**. The
  choice is remembered; "not now" is asked at most once more, and
  never in a script or pipe.
- "Add it for me" edits exactly one place, chosen by platform and
  shell: the user's shell config on Linux (`~/.bashrc`, `~/.zshrc`,
  or fish's `fish_add_path`), the per-user PATH on Windows. It
  appends one clearly-marked line, never rewrites existing content,
  and reports what it changed and that a new terminal picks it up.
  If the config is not writable, it falls back to printing the
  command, Claude Code style.
- The AppImage is a special case: its mount path changes every
  run, so PATH cannot point inside it. First run from an AppImage
  instead offers to place a small `mp` shim in `~/.local/bin` that
  re-invokes the AppImage, and then the same PATH check applies to
  `~/.local/bin`. The shim holds the AppImage's path (from
  `$APPIMAGE`), so it breaks when the player moves or renames the
  file, which players do (out of Downloads, or to a newer version).
  Two rules cover that: every start of the AppImage, UI or `mp`,
  rewrites the shim if it points elsewhere, so it follows the last
  AppImage that ran; and when the file it points to is gone, the
  shim prints one plain line naming the old path and saying to start
  the AppImage once from its new place, instead of a shell's bare
  "No such file or directory". The MSI installs per-user already, so its folder
  is stable and can go on PATH directly.
- This also settles the macOS CLI proposal's assumption
  ([issue #17](https://github.com/Bill092738/MinePractice/issues/17);
  the proposal itself, docs/MACOS-CLI.md, is still on the
  `docs/macos-cli-proposal` branch, so link it once that is merged):
  its install script puts `mp` in
  `~/.local/bin`, and the same first-run check covers PATH there.

## Shell and terminal coverage

The first-run PATH setup and the arrow-key lists have to work in
the shells players actually have: cmd, old and new PowerShell,
bash, and whatever terminal a Mac happens to run. They can, because
the hard parts are not per-shell:

- **Windows: cmd and both PowerShells share one PATH.** There is no
  per-shell config to edit; the per-user PATH lives in the registry
  (`HKCU\Environment`) and every new cmd, Windows PowerShell 5.1,
  and PowerShell 7 window reads it. One write covers all three.
  Their differences only matter for completions (5.1 and 7 have
  different profile paths) and for the guide's examples.
  Two details make the write work. Windows only rereads the
  registry when told to: without a `WM_SETTINGCHANGE` broadcast
  (`SendMessageTimeout` to `HWND_BROADCAST` with `"Environment"`),
  a cmd window opened from Explorer keeps the old PATH until the
  player signs out, which is exactly the "command not found" this
  feature exists to prevent. And the value must keep its type:
  `Path` is usually `REG_EXPAND_SZ` with `%USERPROFILE%`-style
  entries, so read it raw, append, and write it back as the same
  type, never as an expanded string. Both are standard library:
  `win32/registry` for the value, `fiddle` for the broadcast.
- **macOS: the terminal app does not matter, the shell does.**
  Terminal, iTerm2, and the rest all run the user's shell, zsh by
  default since Catalina, bash on older or migrated accounts. The
  check reads `$SHELL` and edits that shell's config (`~/.zshrc`
  or `~/.bash_profile`); it never needs to know which terminal
  window it is in. The same holds on Linux for bash, zsh, and fish.
- **Arrow keys are read from the console, not the shell.** On
  Unix-like systems they arrive as escape sequences on stdin, which
  `io/console` raw mode reads the same way in every terminal. On
  Windows the console reports key events directly, including in a
  plain cmd window, but they reach Ruby differently: `IO#getch`
  returns a two-byte sequence, `"\xE0"` (or `"\x00"`) followed by
  `H`, `P`, `K` or `M` for up, down, left and right, not an ANSI
  escape sequence. Esc is a single `"\e"` on both, but on Unix-like
  systems it is also how an arrow key's sequence starts, so a lone
  Esc is only an Esc when no more bytes follow within a few tens of
  milliseconds. The key reader therefore has two decoders, chosen by
  platform, behind one interface that yields `:up`, `:down`,
  `:enter` and `:cancel`, and gets tests for both byte streams. The one real limit is the Windows 7 era
  console: no ANSI color or cursor movement, so the list redraws
  by repainting lines instead of moving the cursor, and color is
  simply absent. That is the graceful-degradation rule above,
  applied; the interaction itself (up/down/Enter/Esc) is unchanged.

So coverage is: one PATH write per platform, shell detection by
`$SHELL` on Unix-like systems, and a console layer with two
rendering modes (ANSI where available, repaint where not).

## A Python package, as a third frontend

The Python terminal is a terminal too, and the architecture makes
this cheap: the backend is already a separate process speaking the
JSON-lines protocol, so a Python package needs no game logic of its
own. `import openai` is the model — the package is a client, the
work happens elsewhere. Decided approach: the package starts
`mp serve` as a child process and speaks the protocol, exactly as
the C# UI does. It is a third frontend next to the UI and the CLI,
with the protocol as the single source of truth.

```python
from minepractice import MinePractice

mp = MinePractice()              # starts mp serve
mp.instances.create("1.21.4")
mp.instances.prepare_mods("1.21.4", loader="fabric")
mp.launch("1.21.4", on_progress=lambda p: print(p))
```

- The same code works in the Python REPL and inside a program;
  progress events, game logs, and cancellation all come through the
  protocol, which is why this beats shelling out to `mp --json` per
  call (fine for a script, but no streaming and a process per call).
- Pure standard library (`subprocess`, `json`, a reader thread),
  zero dependencies, a few hundred lines: one typed function per
  protocol method so editors can complete them.
- The package does **not** bundle the backend. It finds `mp` on
  PATH or at the known install locations, and if there is none it
  says so in plain language and points at the download. The
  launcher stays the product; the package is a way to drive it.
  (Bundling would mean a wheel per platform carrying a Ruby
  runtime, for no benefit.)
- Prerequisite, and the only backend change: protocol version
  negotiation with backward compatibility, so the package and the
  launcher can release independently. A newer backend serves an
  older package; that is the normal case, not an error. The rules:
  - The protocol version has a major and a minor part. Minor
    changes are additive only: new methods, new optional fields,
    new event types. Breaking changes (removing a method, changing
    a field's meaning, making an optional field required) need a
    major bump.
  - At handshake the package declares the protocol version it
    speaks and the backend answers with the range it supports. The
    package's version inside that range means go; outside it is a
    clear error naming which side to upgrade, never a silently
    changed field.
  - Both sides read tolerantly: unknown fields and unknown event
    types are ignored, unknown enum values pass through as plain
    strings. This is protocol discipline for PROTOCOL.md, not a
    courtesy; without it the compatibility promise breaks the first
    time a field is added.
  - The handshake also carries a capability list (which methods
    this backend supports), so a new package on an old launcher
    fails with "your launcher is too old for prepare_mods, please
    upgrade" instead of an opaque unknown-method error.
  - The UI ships in the same package as the backend and is always
    the same version, so it is unaffected; this machinery exists
    for frontends distributed separately, the Python package first
    and the macOS CLI after it. The protocol is young and has one
    frontend today, which is when this discipline is cheapest to
    adopt.
  - **Fitting this to the rules that exist today.** PROTOCOL.md and
    CONTRIBUTING.md already define the protocol version, differently:
    one integer (now 2), bumped only for breaking changes, with
    compatible additions written down per launcher release ("Launcher
    0.2.3 added `features.list` ...") but not numbered. Both documents
    change in the same pull request as this, so there is only ever
    one set of rules. To stay compatible with readers that exist:
    - `protocol` stays an integer and becomes the major part;
      turning it into a string like `"2.3"` would itself be a
      breaking change. The minor part is a new field,
      `protocol_minor`, in `hello` and the `ready` event. Version 2
      as it is today is 2.0 plus the additions already listed, so
      the first minor bump is whatever comes next.
    - The capability list doesn't need a new handshake: `hello`
      gains a `methods` field, the names in `Api::METHODS`, which
      costs one line. `features.list` stays what it is, which of
      the methods *work here* (mp-helper present or not); the two
      answer different questions.
    - Tolerant reading is partly written down already: CONTRIBUTING
      calls a new value of something readers must treat as unknown
      (a new `progress` stage) a compatible change. The new rule
      extends that to unknown fields and events in so many words,
      and PROTOCOL.md says it once, near the top, for every
      frontend.
- No HTTP API and no FFI: an HTTP server would duplicate the
  protocol and open a local port anyone can call, and there is no
  native library to link against. The protocol is the API.

## Open questions

None. The last one, whether the AppImage shim should also be offered
from the UI's Advanced options for players who never open a terminal,
was answered yes in 0.5.3: Advanced options has **Set up mp** under
**Command line**, in the AppImage and the MSI, over the protocol's
`cli.path_status` and `cli.path_setup`.
