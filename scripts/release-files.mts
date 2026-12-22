/** The texts a release writes, kept apart from the steps in release.mts so they can be tested. */

export const REPO = "teziovsky/deskhand";
export const CASK = "teziovsky/tap/deskhand";

export const isVersion = (text: string) => /^\d+\.\d+\.\d+$/.test(text);

/** Negative when `a` is older than `b`, zero when they are the same. */
export function compareVersions(a: string, b: string): number {
  const [left, right] = [a, b].map((version) => version.split(".").map(Number)) as [number[], number[]];
  return left.map((part, index) => part - (right[index] ?? 0)).find((difference) => difference !== 0) ?? 0;
}

export const zipName = (version: string) => `Deskhand-${version}.zip`;
export const downloadUrl = (version: string) => `https://github.com/${REPO}/releases/download/v${version}/${zipName(version)}`;

/** apps/landing/src/release.ts: what the page offers. */
export const pageRelease = (version: string) => `/** What the page offers for download; \`null\` before the first release. Written by scripts/release.mts. */
export const release: { version: string; cask: string | null } | null = { version: "${version}", cask: "${CASK}" };
`;

/** The README hides how to install the app until there is something to install. */
export const readmeRelease = (text: string) => text.replace(/<!-- unreleased -->\n[\s\S]*?<!-- released\n([\s\S]*?)\n-->\n/, "$1\n");

export const cask = (version: string, sha256: string) => `cask "deskhand" do
  version "${version}"
  sha256 "${sha256}"

  url "https://github.com/${REPO}/releases/download/v#{version}/Deskhand-#{version}.zip"
  name "Deskhand"
  desc "Mouse, displays, file shelf, window switcher and window layouts"
  homepage "https://github.com/${REPO}"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Deskhand.app"

  uninstall quit: "com.teziovsky.deskhand"
end
`;

/** The tap's README says there is nothing to install until the first release; after that it is left alone. */
export const tapReadme = (text: string) =>
  text
    .replace("There is nothing to install yet. Once there is, it goes like this:", `[Deskhand](https://github.com/${REPO}), a menu bar app for your mouse, displays, files and windows:`)
    .replace("teziovsky/tap/<app>", CASK);

/** What is wrong with the list of versions installed copies will read, or `null`. */
export function appcastProblem(xml: string, version: string, zipSize: number): string | null {
  const enclosures = xml.match(/<enclosure\b[^>]*>/g) ?? [];
  if (enclosures.length !== 1) return `it offers ${enclosures.length} files instead of one`;
  const enclosure = enclosures[0] ?? "";
  if (!enclosure.includes(`url="${downloadUrl(version)}"`)) return `it does not point to ${downloadUrl(version)}`;
  if (!enclosure.includes(`length="${zipSize}"`)) return "it describes a different zip";
  if (!/sparkle:edSignature="[^"]+"/.test(enclosure)) return "the update is not signed";
  if (!xml.includes(`<sparkle:shortVersionString>${version}</sparkle:shortVersionString>`)) return "it names another version";
  return null;
}
