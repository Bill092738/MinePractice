# Mod loaders: design for 0.5

Status: design proposal, written by 圆头耄耋 at Bill's request on
2026-12-17. No code yet; this document is the plan to argue with before
anyone implements M4 (see [ROADMAP.md](ROADMAP.md)).

## The guiding constraint

The home screen and the install flow do not change at all. A first-time
player still opens the launcher and plays vanilla; nothing about mod
loaders is visible until the player goes looking for it.

Mod support is opt-in per instance, and it starts from one button in
Advanced options, next to the instance's folder setting:

> **为添加模组作准备** (Prepare for mods)

Only when the player clicks it does anything happen:

1. A dialog asks which loader framework and which loader version to
   install (Fabric / Quilt first; NeoForge / Forge later, see below).
2. Everything else is the launcher's job. In particular, the instance
   is switched to its own game folder automatically, and the
   shared-folder option becomes greyed out with a note explaining why
   it is unavailable (mods live in the game folder, so a modded
   instance must not share one with vanilla or with other instances).

So the product shape stays "open and play" for vanilla. Adding mods is
a deliberate second step, and the launcher absorbs the bookkeeping
that step creates. Actually adding mod files is out of scope for 0.5;
that is M5 (Modrinth). 0.5 only installs the framework.

## Why Fabric and Quilt first

Fabric's meta API (meta.fabricmc.net) returns a ready-made version
JSON: `inheritsFrom` points at the vanilla version, `mainClass`
becomes the Knot client, and `libraries` are a handful of jars from
Fabric's maven. It is not a new format; it is a patch layer over the
vanilla version JSON. Quilt's meta API is nearly isomorphic.

So the one genuinely new backend capability is **version JSON
merging**: overlay the loader JSON on the vanilla one (libraries
appended, `mainClass` replaced, arguments appended). The downloader,
the rules engine, Java management, and launch plumbing already exist.

NeoForge and Forge are a different magnitude: their installers run
"processors" (deobfuscation, patching) that differ between versions.
They should not hold up the milestone. Ship Fabric + Quilt as 0.5;
NeoForge/Forge follow in a later release, the same way 0.4 shipped
password sign-in while browser sign-in waits on LittleSkin.

## Backend plan

1. **Instance model first.** An instance is currently a name and a
   version (`instances.rb`). Add structured loader fields (loader type
   + loader version) rather than a synthetic version id like the
   official launcher's `fabric-loader-0.16.x-1.21.x`: structured
   fields are easier for the UI and will be needed again for Modrinth
   modpacks in M5. An instance with a loader also records that its
   folder is its own; the shared-folder choice is rejected by the
   backend, not just greyed out in the UI.
2. **Loader meta client.** A new backend file (working name
   `loaders.rb`) that lists loader versions for a Minecraft version
   and fetches the profile JSON. The download-source fallback in
   `download_source.rb` must cover the new hosts (Fabric/Quilt meta
   and maven; BMCLAPI mirrors both).
3. **Merge and launch.** Merged libraries go through the existing
   downloader; classpath assembly stays in `launch_command.rb`.
   Acceptance test, from the roadmap: a Fabric instance with Fabric
   API starts.
4. **Protocol.** `api.rb` grows methods to list loaders/versions for
   an instance's Minecraft version and to prepare an instance for
   mods (install loader, switch folder). PROTOCOL.md documents them
   like the rest.

## UI plan

UI work is with Opus 5.5; this is the shape it needs to fit. The UI is
code-built (no XAML), so a column that only exists for prepared
instances is just a conditional in the layout code; nothing about
Perspex blocks any of this.

- Home screen and instance creation: unchanged.
- Advanced options, per instance: the **为添加模组作准备** button.
  Clicking it opens the loader dialog, described next.

### The loader dialog

The default view is a row of framework blocks, like the More
features popup: each block shows the framework name on top and its
latest version below it. Clicking a block installs that framework at
that version. Most players never need anything else, so the common
path is one click and no version arithmetic.

At the bottom of the dialog is one underlined link, **more
versions**. Clicking it opens a list popup, styled like the home
screen's version list, containing every loader version of every
framework in a single table, sorted by release time, newest first.
Each row names its framework and version; picking a row installs
that exact combination. This is the escape hatch for players who
need a specific older loader (a mod that has not updated, a server
that pins one), kept one click away instead of in everyone's face.
- After preparation, selecting that instance and opening Advanced
  options unlocks a **third column** on the right, which only
  prepared instances have. It holds the mod-side controls:
  - open the instance's `mods/` folder;
  - the installed loader and its version, shown plainly;
  - **卸载框架** (uninstall the loader).
- While a loader is installed, the folder setting shows the
  instance's own folder selected, with the shared option greyed out
  and a short explanation of why it is unavailable.

### Uninstalling the loader

Uninstalling only removes the loader; it does not move anything. The
folder choice stays on the instance's own folder, and the shared
option simply stops being greyed out next time Advanced options
opens. If the player wants the shared folder back, they switch it
themselves. This is deliberate: worlds and settings already live in
the own folder, and silently moving them back could overwrite or
strand data. The launcher never relocates a player's files without
being asked.

### Moving an instance folder, with progress

Switching folders (shared to own during preparation, own back to
shared after uninstall, or to a custom folder) can mean copying a
lot of data, so it is a real file operation, not a settings flip:

- The backend does the copy and reports progress through the
  protocol, the same way downloads already report progress
  (bytes copied / total bytes, current file). The copy must be
  cancellable, and the source is only removed after the copy
  finishes and verifies; a cancelled or failed move leaves the
  instance pointing at the original folder, untouched.
- Small moves (or same-volume renames, which are instant) just
  happen. For a large copy, the UI shows a small popup modelled on
  the Windows 8 file-transfer dialog: one progress bar, percentage,
  speed, time remaining, and a cancel button. No other interaction
  is blocked behind it than the instance being moved.
- What counts as "large" is decided up front from the copy plan
  (total bytes and file count are known before copying starts).
  The floor hardware is a 5400 rpm 2.5" laptop drive with a small
  cache, since the launcher is headed for Windows 7 era machines;
  anything slower (running from a USB stick) is out of scope. Such
  a drive copies sequentially at roughly 50-80 MB/s but far slower
  across the many small files a world contains, where seeks
  dominate. So the popup appears when the plan exceeds **64 MB or
  1,000 files**, whichever comes first: below both, even the floor
  drive finishes in about two seconds, which reads as instant;
  above either, the player deserves a progress bar and a cancel
  button. The numbers are a starting point to tune against real
  hardware, not a promise.
- The popup is one reusable component for every folder operation
  (prepare, merge back, custom folder), not a one-off: it owns the
  progress display, cancellation, warnings, and conflict questions
  below, so each flow only supplies what is being copied where.

### Worlds follow the instance

Preparation copies the shared folder's worlds into the instance's
own folder, so the player's worlds come with them; from then on the
worlds belong to the instance and evolve independently of the shared
folder. (Copy, not move: the shared folder keeps its copies for the
instances still using it.)

Worlds are the only thing copied. Options, keybinds, screenshots,
resource packs, and the rest stay behind: the launcher offers no way
to edit those today (players use the in-game UI), so copying them
would be invisible state the player cannot inspect or manage from
the launcher. If the launcher grows settings surfaces later, this
can be revisited.

The reverse direction needs care. After uninstalling the loader, if
the player switches back to the shared folder, the instance's worlds
would merge into it, and two things can go wrong:

- A world that was played with mods may not open in vanilla, or may
  open damaged (missing blocks and items become air or vanish). The
  popup must warn about this before merging, in plain language, and
  let the player back out.
- A world name may already exist in the shared folder. The popup
  asks per conflict (or once for all): keep both under a new name,
  replace, or skip. Nothing is overwritten silently.

Both checks happen before any copying starts, so the player answers
every question up front and then just watches the progress bar.

## Open questions

None blocking. Snapshot instances get loaders too: if the loader
meta API lists a build for that Minecraft version, it is offered;
if not, the dialog says so for that instance.
