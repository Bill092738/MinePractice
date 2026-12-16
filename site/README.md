# The landing page

MinePractice's web page, at <https://bill092738.github.io/MinePractice/>: what
the launcher does and where to download it. It's a static page on GitHub
Pages, with no server of its own.

Built with TypeScript, [Vite](https://vite.dev) and IBM's
[Carbon Design System](https://github.com/carbon-design-system/carbon)
(`@carbon/web-components`, `@carbon/styles`), whose flat look fits the
launcher's. Two changes make it look like the launcher rather than IBM:
the launcher's accent (`#1976d2`) instead of Carbon's blue, and the system
font (Segoe UI and Microsoft YaHei UI on Windows) instead of IBM Plex, so the
page downloads no fonts.

## Developing

Needs Node.js 24 or newer.

```sh
export IBM_TELEMETRY_DISABLED=true   # see below
npm ci
npm run dev        # http://localhost:5173, reloads on save
npm run build      # dist/, as deployed
npm run preview    # serves dist/
```

Carbon's packages send anonymous usage data to IBM when they're installed
(an npm install script). `IBM_TELEMETRY_DISABLED=true` turns that off; the
Pages workflow sets it. npm 11.6+ doesn't run install scripts it hasn't been
told to anyway.

## How it works

| File | What it is |
| --- | --- |
| `index.html` | The page, in English. `{{release.*}}` placeholders are filled in when building |
| `src/main.ts` | Loads the Carbon components the page uses, switches the language, picks the download for the visitor's system |
| `src/strings.ts` | The Chinese, Hebrew and Arabic text, by the `data-i18n` keys in `index.html` |
| `src/styles.scss` | Carbon's global styles and theme, and the page's layout |
| `scripts/release-info.ts` | Asks GitHub for the latest release, writes `src/generated/release.json` |
| `vite.config.ts` | Puts `release.json` into `index.html` |
| `public/` | The screenshot, and the logo: without its blue tile in the header, as pixel art in browser tabs, as the tile on phones' home screens. `packaging/icons/make-icons.sh` makes these sizes |

- **Download links are fixed at build time.** The package names have the
  version in them, so a `releases/latest/download/...` link can't be used.
  Instead `scripts/release-info.ts` looks up the latest release while
  building, and the page gets direct links to it. Locally, if GitHub can't be
  reached, the links go to the releases page; on CI the build fails instead.
- **The page follows each release.** `release.yml` starts
  `.github/workflows/pages.yml` after publishing a release. Pushing to
  `site/` on main deploys it too, and it can be started by hand (Actions,
  Pages, Run workflow). Pull requests that touch `site/` only build it.
- **Languages.** English is in `index.html`, so the page reads fine without
  JavaScript, and it's the source the other languages are translated from.
  `main.ts` switches to 简体中文, עברית or العربية for `?lang=zh-CN`, `?lang=he`
  or `?lang=ar`, for the visitor's earlier choice (the list in the header), or
  for the browser's language. `tsc` fails if a translation lacks a key another
  one has; in `npm run dev`, the browser console lists keys of `index.html`
  that `strings.ts` is missing.
- **Hebrew and Arabic are experimental.** No native speaker has checked them
  yet; a line in the footer says so (`experimentalNote` in `strings.ts`, to be
  removed once someone has). They switch the page to right to left
  (`dir="rtl"`), so use logical properties in the styles
  (`margin-inline-start`, not `margin-left`), and give file names, versions
  and sizes `dir="ltr"` in `index.html`.
- **Carbon components** are imported one element at a time in `main.ts`
  (`button/button.js`, not `button/index.js`), which keeps the script
  about a third of the size.
