import { readFileSync } from "node:fs";
import { defineConfig, type Plugin } from "vite";
import type { ReleaseInfo } from "./scripts/release-info.ts";

// Puts the latest release (src/generated/release.json, written by
// scripts/release-info.ts) into index.html at build time: {{release.*}}
// placeholders become the version, the date and direct download links.
function releaseInfo(): Plugin {
  return {
    name: "minepractice-release-info",
    transformIndexHtml(html) {
      const info = JSON.parse(
        readFileSync(new URL("./src/generated/release.json", import.meta.url), "utf8"),
      ) as ReleaseInfo;
      const mb = (bytes: number | undefined) => (bytes ? `${(bytes / 1024 / 1024).toFixed(0)}\u00a0MB` : "");
      const values: Record<string, string> = {
        version: info.version ?? "",
        date: info.publishedAt?.slice(0, 10) ?? "",
        page: info.pageUrl,
        appimage: info.appImage?.url ?? info.pageUrl,
        "appimage.name": info.appImage?.name ?? "MinePractice-<version>-x86_64.AppImage",
        "appimage.size": mb(info.appImage?.size),
        msi: info.msi?.url ?? info.pageUrl,
        "msi.name": info.msi?.name ?? "MinePractice-<version>-x64.msi",
        "msi.size": mb(info.msi?.size),
        checksums: info.checksums?.url ?? info.pageUrl,
      };
      return html.replace(/\{\{release\.([a-z.]+)\}\}/g, (match, key: string) => {
        if (!(key in values)) {
          throw new Error(`index.html: unknown placeholder ${match}`);
        }
        return values[key].replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;");
      });
    },
  };
}

export default defineConfig({
  // Relative paths: the site lives at /MinePractice/ on GitHub Pages, and
  // works from any other path too.
  base: "./",
  plugins: [releaseInfo()],
  build: {
    target: "es2022",
  },
});
