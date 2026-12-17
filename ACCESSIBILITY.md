# Accessibility

MinePractice is meant for players who don't want to learn how their computer
works before they can play. That should include players who use a screen
reader, the keyboard only, or large text. This page says honestly where the
launcher stands today, and how to tell us about problems.

## The launcher

The launcher's window is built on Perspex 0.1.0-alpha2, an early version of
the framework that later became Avalonia ([VENDOR.md](VENDOR.md)). That
version has no accessibility support of its own, and this limits what the
launcher can do:

- **Screen readers can't read the window.** Perspex 0.1.0-alpha2 doesn't
  talk to UI Automation on Windows or to AT-SPI on Linux, so tools like
  NVDA, Narrator and Orca see an empty window.
- **Text sizes and colors are fixed** in the launcher's code. They don't
  follow the system's font size or high-contrast settings.
- **Keyboard use hasn't been checked** across all windows and dialogs.

What works:

- **Two languages,** English and 简体中文, switched with the 文 button.
- **The command line.** Everything the window does is done by the backend,
  which is also a command-line tool: `mp versions`, `mp install`,
  `mp launch`, `mp instances`, `mp accounts` and more
  ([backend/README.md](backend/README.md)). A terminal works with screen
  readers, so this is the way to use MinePractice with one today.

Minecraft itself, once it starts, is Mojang's: its own accessibility options
are in the game's settings.

## The website

The [website](https://bill092738.github.io/MinePractice/) is built with
IBM's Carbon components, which are designed with accessibility in mind.
Its images have text alternatives, the page's language is marked so screen
readers pronounce it correctly, and Hebrew and Arabic (experimental) are laid
out right to left. The page uses the launcher's own blue instead of Carbon's,
and it hasn't been checked against WCAG or tested with a screen reader.

## Plans

Making the launcher work with screen readers means adding accessibility
support to the vendored Perspex, which is a large job. It isn't on the
[roadmap](docs/ROADMAP.md) yet. Following the system's font size and
contrast settings is smaller, and more likely to come first. If either one
matters to you, please say so: it helps decide what comes next.

## Reporting a problem

Open an [issue](https://github.com/Bill092738/MinePractice/issues/new/choose)
and add the `accessibility` label if you can. Please say what you were trying
to do, what got in the way, and which assistive technology you use (if any),
with its version and your operating system.
