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

UI work is with Opus 5.5; this is the shape it needs to fit:

- Home screen and instance creation: unchanged.
- Advanced options, per instance: the **为添加模组作准备** button.
  Clicking it opens the loader dialog (framework, then version;
  default to the latest stable loader version so most players just
  confirm).
- After preparation: the folder setting shows the instance's own
  folder selected, with the shared option greyed out and a short
  explanation. The instance shows its loader somewhere quiet (for
  example next to the version in Advanced options), not on the home
  screen.
- Removing a loader later (back to vanilla) should be possible from
  the same place; whether the folder then stays separate or can be
  shared again is an open question below.

## Open questions

- When a player removes the loader, does the instance keep its own
  folder (worlds and settings already live there), or offer to move
  back to the shared folder? Keeping it is safer; offering the move
  is friendlier.
- Loader version choice: latest stable by default with the full list
  in the dialog (assumed above), or pinned choices only?
- Snapshot Minecraft versions: Fabric supports some snapshots. Offer
  loaders for snapshots, or releases only for 0.5?
- Where do mod files go in 0.5, before M5? The instance folder will
  have a `mods/` directory; a button to open it would help early
  testers without promising a mod manager.
