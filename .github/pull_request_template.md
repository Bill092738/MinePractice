<!-- Thanks for contributing! See CONTRIBUTING.md for where each kind of change goes. One topic per pull request. -->

## What players get

<!-- What changes for a player, in plain words. For internal changes, say what it makes easier. Link the issue if there is one. -->

## How it works

<!-- The approach, and anything a reviewer should look at first. Protocol changes: say whether they are compatible or breaking. -->

## Tested

<!-- Commands you ran and their results. For the UI: screenshots, in English and in Chinese. -->

## Not tested

<!-- What you couldn't test, usually Windows. For workflow changes: the steps that only run on a tag. -->

## Checklist

- [ ] CI passes: helper and backend tests, both UI builds with no warnings
- [ ] Backend tests run with a few seeds (`SEED=1234 bundle exec rake test`)
- [ ] Docs updated with the code (PROTOCOL.md, BUILDING.md, README, ...)
- [ ] Player-facing changes are under "Unreleased" in CHANGELOG.md
- [ ] New texts in both English and Chinese (`Strings.cs`, or `site/src/strings.ts`)
- [ ] New third-party code or package contents listed in VENDOR.md or THIRD-PARTY-NOTICES.md
- [ ] Version numbers left alone
