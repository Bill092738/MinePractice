# MinePractice backend

The part of the launcher that does the work: talking to Mojang, downloading,
and starting the game. It's a Ruby program with no runtime dependencies beyond
the standard library. The C# UI runs it as `mp serve` and talks to it with the
JSON-lines protocol in [../docs/PROTOCOL.md](../docs/PROTOCOL.md). It's also a
normal command-line tool.

## Using it

```sh
bin/mp versions                 # releases, newest first
bin/mp versions --all --json    # every version, as JSON
bin/mp paths                    # where the launcher keeps its data
bin/mp serve                    # protocol mode (what the UI uses)
```

Try the protocol by hand:

```sh
echo '{"id":1,"method":"versions.list","params":{"type":"release"}}' | bin/mp serve
```

Set `MINEPRACTICE_HOME` to keep data somewhere other than the default.

## Developing

Needs Ruby 3.4 and, for the tests, Bundler, minitest and rake:

```sh
gem install --user-install bundler minitest rake   # once
bundle exec rake test                               # or just: rake
```

The tests never touch the network: they use `FakeHttp` and the fixtures in `test/fixtures/`.

## Layout

```
bin/mp                        command-line entry point
lib/minepractice/
  api.rb                      the operations the backend offers (CLI and server both use it)
  server.rb                   JSON-lines server for the UI
  cli.rb                      the `mp` command
  version_manifest.rb         Mojang's version list
  http.rb                     small HTTP client (timeouts, redirects, JSON)
  paths.rb                    where data lives on each OS
  errors.rb                   errors with stable codes for the protocol
test/                         minitest suite
```

To add an operation, write a method in `api.rb`, add it to `METHODS`,
document it in `docs/PROTOCOL.md` and add tests.
