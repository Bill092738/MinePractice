# Proposal: right-to-left languages (Hebrew, Arabic, …)

Status: the landing page has experimental Hebrew and Arabic, not yet
checked by native speakers (see `site/README.md`). The launcher UI part is a
proposal only: nothing is implemented, and no release is committed to it. It exists so the idea can be picked up later without
re-deriving the analysis. Written 2026-12-16, against 0.4.0.

## Idea

Support right-to-left (RTL) languages — Hebrew first, then Arabic,
Persian and Urdu come almost free once the machinery exists — in the
two user interfaces MinePractice has: the landing page (`site/`) and
the launcher UI (`src/MinePractice/`, Perspex 0.1.0-alpha2).

The two halves have opposite costs. The landing page is cheap because
the platform does the mirroring. The launcher UI is expensive because
the framework has no mirroring to switch on. This proposal treats them
separately and recommends doing the cheap half whenever a translation
is available, and the expensive half only if RTL users actually show
up.

## Landing page: cheap

Modern CSS has RTL built in. Setting `dir="rtl"` and `lang="he"` on
`<html>` makes the browser mirror layout (flex/grid main axis follows
`dir`), align text to the right, and run the Unicode bidirectional
algorithm for mixed Hebrew/Latin text. Carbon supports RTL as a
first-class direction, and `site/src/styles.scss` already uses CSS
logical properties throughout (`margin-block-end`,
`padding-inline-start`, `padding-inline`), which flip automatically —
unlike physical `margin-left`, which does not.

What remains, beyond the translation itself:

1. A third language in `site/src/strings.ts` (`Language` gains `"he"`),
   a switcher entry, and setting `document.dir`/`document.lang` when
   switching. The current structure (English in `index.html`, other
   languages as string tables) extends directly.
2. Left-to-right islands: version numbers, file names
   (`MinePractice-0.4.0-x86_64.AppImage`), SHA256SUMS, URLs and code
   must stay LTR inside Hebrew text. The bidi algorithm usually copes,
   but names with hyphens and digits can reorder; wrapping them in
   `dir="ltr"` or `<bdi>` is the safe move. The download section is
   full of these.
3. Directional icons: a down arrow needs no flip; anything pointing
   sideways does (`transform: scaleX(-1)` for custom SVG).
4. Fonts: confirm the stack covers Hebrew glyphs (system fonts do;
   IBM Plex has a Hebrew variant if it is loaded).
5. A visual pass for physical properties that slipped through
   (horizontal `box-shadow` offsets, absolute `left` positioning).
   As of writing, `styles.scss` has one `box-shadow` and it is a top
   border, direction-independent.

Estimate: half a day of code, half a day of visual checking. The
translation, done well, costs more than the code.

## Launcher UI: expensive

Perspex 0.1.0-alpha2 has no `FlowDirection` — the concept does not
exist anywhere in the tree. WPF and later Avalonia have it: set
`FlowDirection="RightToLeft"` and panels mirror their layout,
`HorizontalAlignment` flips, and margin left/right swap. Here, every
alignment is physical (the UI code uses `HorizontalAlignment` in
several places, all hard-coded left/right) and `Thickness` margins
are physical (left, top, right, bottom).

What full RTL in the UI would take:

1. **Layout mirroring.** Either flip every window by hand, or
   implement FlowDirection in the vendored Perspex (mirroring during
   layout arrange), coexisting with the existing vendor patches
   (VENDOR.md). This is framework surgery, not a feature toggle.
2. **Bidirectional text.** Display probably already works: the
   Windows backend sits on Direct2D and the GTK backend on Pango,
   both of which do bidi ordering and Hebrew shaping natively, so
   Hebrew text — including mixed server addresses and version
   numbers — should render correctly today. Text *editing* is the
   unknown: caret movement, selection and click-to-position in RTL
   text, in an alpha framework where the TextBox caret already
   needed a clamping fix (VENDOR.md change 9).
3. **Control details.** Scrollbar on the left, back arrows flipped,
   progress bars growing right-to-left, menu opening direction —
   each one manual.
4. **Font fallback** for Hebrew glyphs in both backends' font chains.

Estimate: weeks, not days, with a long tail of untested corners
(alpha framework × a direction nobody has run it in).

## Recommendation

- Landing page: do it whenever a Hebrew (or Arabic) translation
  exists. Cheap, and the same work covers all RTL languages.
- Launcher UI: do not mirror the layout. Rely on Direct2D/Pango so
  Hebrew text at least displays correctly in an otherwise
  left-to-right window, and revisit only if RTL-speaking users
  actually appear and ask. Same parking spot as the macOS GUI.
- If UI mirroring is ever attempted, prototype FlowDirection in the
  vendored Perspex on one window first and measure, before touching
  the rest.

## Open questions

- Is there a translator for Hebrew, or would this start as a
  machine translation that a native speaker later corrects? The
  landing page's Chinese sets a quality bar worth keeping.
- Does the UI's string table structure (English + Simplified Chinese
  today) extend to a third language without refactoring, or is RTL
  the moment to extract proper resource files?
- Server names and MOTDs in Server status can already contain Hebrew
  today; verifying they display correctly in both backends is a
  small, useful test that needs no commitment to the rest.
