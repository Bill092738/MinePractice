# Security policy

MinePractice downloads files from the internet, unpacks them and runs Java
with them, and it keeps skin-server tokens on your computer. A bug in any of
that can hurt players, so security reports are welcome.

## Supported versions

Only the latest release gets security fixes. Fixes go into a new patch
release; older releases aren't updated.

| Version | Supported |
| --- | --- |
| Latest release (see [Releases](https://github.com/Bill092738/MinePractice/releases)) | Yes |
| Older releases | No |
| `main` | Fixed before the next release |

## Reporting a vulnerability

**Please don't open a public issue for a security problem.**

Report it privately through GitHub: on the repository's **Security** tab,
choose **Report a vulnerability**
([direct link](https://github.com/Bill092738/MinePractice/security/advisories/new)).
Only the maintainer sees the report.

Please include:

- what the problem is and what an attacker could do with it;
- the MinePractice version (Advanced options → About MinePractice) and your
  platform (Linux AppImage, Windows MSI, or built from source);
- the steps to reproduce it, or a proof of concept.

## What happens next

MinePractice is maintained by one person in their spare time, so these are
aims, not promises:

- You get an answer within a week saying whether the report is confirmed.
- A confirmed problem is fixed in a patch release, and the advisory is
  published with the release. You are credited in it unless you'd rather not
  be.
- If it turns out not to be a security problem, you'll be told why, and it
  can move to a normal issue.

## What counts

Examples of what we want to hear about:

- a downloaded file that is used although its checksum doesn't match, or a
  way to make the launcher download from somewhere it shouldn't;
- a zip or jar whose entries are unpacked outside the folder they belong in;
- skin-server tokens that leak: sent to the wrong server, written to the log,
  or readable by other users of the computer;
- a skin server, Minecraft server or game file that crashes mp-helper or the
  backend in a way that runs code or touches files;
- a way to make `mp serve` do something the protocol doesn't allow.

Not security problems in MinePractice:

- the packages aren't code-signed, and Windows SmartScreen warns about them
  (known; see the README);
- problems in Minecraft itself, in mods, or in Mojang's, LittleSkin's or a
  mirror's servers: report those to them;
- someone who already controls your account on the computer, or your data
  folder, changing what the launcher runs.
