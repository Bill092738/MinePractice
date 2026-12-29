# MinePractice backend

The part of the launcher that does the work: talking to Mojang, downloading,
and starting the game. It's a Ruby program with no runtime dependencies beyond
the standard library. The C# UI runs it as `mp serve` and talks to it with the
JSON-lines protocol in [../docs/PROTOCOL.md](../docs/PROTOCOL.md). It's also a
normal command-line tool.

## Using it

```sh
bin/mp versions                      # releases, newest first
bin/mp versions --all --json         # every version, as JSON
bin/mp install 1.21.4                # download everything 1.21.4 needs, Java included
bin/mp instances create 1.21.4       # an instance that plays 1.21.4 (id "1.21.4")
bin/mp loaders 1.21.4                # Fabric and Quilt versions for 1.21.4
bin/mp instances prepare-mods 1.21.4 # install Fabric; the instance gets its own folder, with your worlds
bin/mp launch 1.21.4 --name Steve    # install if needed, then play offline as Steve
bin/mp instances                     # list instances
bin/mp settings set download_source bmclapi   # download from the BMCLAPI mirror
bin/mp servers 1.21.4                # the servers in an instance's multiplayer list, with their status
bin/mp ping mc.example.com           # one server's status
bin/mp accounts add --user you@example.com   # sign in to LittleSkin (asks for the password)
bin/mp accounts                      # skin-server accounts; * marks the one that plays
bin/mp accounts use offline          # play offline again
bin/mp paths                         # where the launcher keeps its data
bin/mp serve                         # protocol mode (what the UI uses)
bin/mp help launch                   # any command's options and examples (or: bin/mp launch --help)
bin/mp completions bash              # a tab completion script (bash, zsh, fish, powershell)
```

In a terminal, commands that need an instance or an account let you choose
it from a list when you leave it out, and `instances delete` asks first
(`--yes` in scripts). [../docs/CLI.md](../docs/CLI.md) shows the command line
the way players use it; [../docs/CLI-UX.md](../docs/CLI-UX.md) is its design.

Try the protocol by hand:

```sh
echo '{"id":1,"method":"versions.list","params":{"type":"release"}}' | bin/mp serve
```

Set `MINEPRACTICE_HOME` to keep data somewhere other than the default.

`servers` and `ping` need mp-helper, the native helper in `../helpers/d`
(build it with `dub build` there), and so do the faces of accounts' skins.
See [../docs/D-HELPERS.md](../docs/D-HELPERS.md).

## Developing

Needs Ruby 3.4 and, for the tests, Bundler, minitest and rake:

```sh
gem install --user-install bundler minitest rake   # once
bundle exec rake test                               # or just: rake
```

The tests never touch the network: they use `FakeHttp` and the fixtures in
`test/fixtures/` (including two real version files, 26.4 and 1.8.9, for the
modern and old formats, and real answers of Fabric's and Quilt's meta servers
in `fixtures/loaders/`). `installer_test.rb` installs and "launches" a tiny
made-up version end to end against faked servers. `helper_test.rb` uses a
fake mp-helper (a Ruby script); if the real one is built, `RealHelperTest`
also runs it against a fake Minecraft server on localhost
(`MINEPRACTICE_REQUIRE_HELPER=1` makes that a failure instead of a skip).

## Layout

```
bin/mp                        command-line entry point
lib/minepractice/
  api.rb                      the operations the backend offers (CLI and server both use it)
  server.rb                   JSON-lines server for the UI
  cli.rb                      the `mp` command: dispatch, and what each command does
  cli/commands.rb             every command, option and example, once: the parser, help, suggestions and completions read it
  cli/help.rb                 help pages made from the table
  cli/text.rb                 the command line's words, in English and Chinese, and which language to speak
  cli/suggest.rb              "did you mean": string distance against the table
  cli/console.rb              what the terminal can do (colors, escape sequences), and the colors
  cli/picker.rb               arrow-key lists, and the keys as Unix and Windows terminals send them
  cli/completion.rb           tab completion: the shell scripts, and `mp __complete` behind them
  cli/path_setup.rb           the first run's offer to put mp on PATH (shell config, Windows registry, AppImage shim)
  installer.rb                makes a version ready to launch (ties the pieces below together)
  instances.rb                instances: name, version, game folder, optional Java, mod loader
  modrinth.rb                 Modrinth's API: search, projects, versions, lookup by file hash
  modpack.rb                  reads and checks a .mrpack
  content.rb                  an instance's mods, and what installing one brings with it
  loaders.rb                  Fabric's and Quilt's meta servers: loader versions and their version files
  world_copy.rb               copies worlds between game folders: planned first, cancellable, with backups
  settings.rb                 settings.json: player name, memory, JVM arguments, download source
  download_source.rb          Mojang or the BMCLAPI mirror, as URL rewriting with a fallback
  json_file.rb                reading and atomically writing the launcher's JSON files
  version_manifest.rb         Mojang's version list, saved for offline use
  version_details.rb          one version's file: libraries, assets, Java, arguments; a loader's merged on top
  rules.rb                    the "rules" in version files (OS, architecture, features)
  asset_index.rb              game assets, including the old "virtual" layout
  java_runtime.rb             Mojang's Java runtimes, installed per version
  bundled_java.rb             the Java 25 that comes with the packages, copied into the data dir
  downloader.rb               parallel downloads with checksums, retries and resume
  zip_reader.rb               minimal ZIP reader for native-library jars
  launch_command.rb           the Java command line that starts the game
  game_process.rb             runs the game, follows and parses its log
  helper.rb                   runs mp-helper (server list and status, skin faces), one request per run
  offline_account.rb          offline players and their UUIDs, and skin-server accounts as the game starts with them
  yggdrasil.rb                skin servers: finding their API, signing in with a password or the browser
  accounts.rb                 accounts.json: skin-server accounts, their tokens, the one that plays
  authlib_injector.rb         downloads and checks authlib-injector, the Java agent for skin servers
  browser.rb                  opens web pages in the player's browser, and folders in the file manager
  platform.rb                 OS and CPU, in Mojang's terms
  maven.rb                    Maven coordinates to paths
  http.rb                     small HTTP client (timeouts, redirects, JSON, downloads, any request with fetch)
  paths.rb                    where data lives on each OS, and the folder layout
  errors.rb                   errors with stable codes for the protocol
test/                         minitest suite
```

To add an operation, write a method in `api.rb`, add it to `METHODS`,
document it in `docs/PROTOCOL.md` and add tests. To add a command, describe
it in `cli/commands.rb` (its words in both languages), give it a handler in
`CLI::HANDLERS`, and test it in `cli_ux_test.rb` or next to its feature's
tests; the help and the completions follow by themselves.
