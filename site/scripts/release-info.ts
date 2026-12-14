// Fetches the latest GitHub release and writes src/generated/release.json,
// which vite.config.ts puts into the page: the version, its date and direct
// links to the AppImage, the MSI and SHA256SUMS. The release workflow
// redeploys the site after each release, so the links stay current without
// any JavaScript in the visitor's browser.
//
// Runs with Node's built-in TypeScript support (no build step). GITHUB_TOKEN,
// if set, avoids the API's rate limit. On CI a failure stops the build, so a
// page without download links is never published; locally the page falls
// back to the release page.
import { mkdirSync, writeFileSync } from "node:fs";

const repo = "Bill092738/MinePractice";
const out = new URL("../src/generated/release.json", import.meta.url);

export interface Asset {
  name: string;
  url: string;
  size: number;
}

export interface ReleaseInfo {
  version: string | null;
  publishedAt: string | null;
  pageUrl: string;
  appImage: Asset | null;
  msi: Asset | null;
  checksums: Asset | null;
}

interface GitHubAsset {
  name: string;
  browser_download_url: string;
  size: number;
}

const fallback: ReleaseInfo = {
  version: null,
  publishedAt: null,
  pageUrl: `https://github.com/${repo}/releases/latest`,
  appImage: null,
  msi: null,
  checksums: null,
};

async function fetchLatest(): Promise<ReleaseInfo> {
  const headers: Record<string, string> = { Accept: "application/vnd.github+json" };
  if (process.env.GITHUB_TOKEN) {
    headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
  }
  const response = await fetch(`https://api.github.com/repos/${repo}/releases/latest`, { headers });
  if (!response.ok) {
    throw new Error(`GitHub answered ${response.status} ${response.statusText}`);
  }
  const release = (await response.json()) as {
    tag_name: string;
    published_at: string;
    html_url: string;
    assets: GitHubAsset[];
  };
  const find = (pattern: RegExp): Asset | null => {
    const asset = release.assets.find((a) => pattern.test(a.name));
    return asset ? { name: asset.name, url: asset.browser_download_url, size: asset.size } : null;
  };
  return {
    version: release.tag_name,
    publishedAt: release.published_at,
    pageUrl: release.html_url,
    appImage: find(/-x86_64\.AppImage$/),
    msi: find(/-x64\.msi$/),
    checksums: find(/^SHA256SUMS$/),
  };
}

let info: ReleaseInfo;
try {
  info = await fetchLatest();
  if (!info.appImage || !info.msi) {
    throw new Error(`release ${info.version} has no AppImage or no MSI`);
  }
  console.log(`release-info: ${info.version} (${info.appImage.name}, ${info.msi.name})`);
} catch (error) {
  if (process.env.CI) {
    console.error(`release-info: ${(error as Error).message}`);
    process.exit(1);
  }
  console.warn(`release-info: ${(error as Error).message}; the page links to the release page instead`);
  info = fallback;
}

mkdirSync(new URL(".", out), { recursive: true });
writeFileSync(out, JSON.stringify(info, null, 2) + "\n");
