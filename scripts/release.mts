/**
 * Releases a version of the app, from the number to the page and Homebrew. Runs on the owner's Mac: the certificate,
 * the notary login and the key updates are signed with stay in its keychain.
 *
 *   pnpm release 1.1.0              asks before it publishes anything
 *   pnpm release 1.1.0 --dry-run    the same steps on temporary copies; publishes nothing, sends nothing to Apple
 *   pnpm release 1.1.0 --continue   finishes a release that stopped after the "yes"
 *
 * First write what changed in apps/mac/release-notes/<version>.md (English) and commit it on develop.
 * The order matters: the file is on GitHub before Homebrew, the page and installed copies point to it.
 */
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { isatty } from "node:tty";
import { setTimeout as sleep } from "node:timers/promises";
import { parseArgs } from "node:util";

import { appcastProblem, cask, compareVersions, downloadUrl, isVersion, pageRelease, readmeRelease, REPO, tapReadme, zipName } from "./release-files.mts";

const HERE = join(import.meta.dirname, "..");
const SITE = "https://deskhand.jakubsoboczynski.pl";
const PLIST = "apps/mac/Support/Info.plist";
const PAGE_RELEASE = "apps/landing/src/release.ts";
const PAGE_APPCAST = "apps/landing/public/appcast.xml";
const README = "README.md";
const CHANGED = [PLIST, PAGE_RELEASE, PAGE_APPCAST, README];
/** Patterns of the owner's private data, one per line. Kept out of git, because the file would give them away. */
const PRIVATE_PATTERNS = join(HERE, ".git/info/private-patterns");
const LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";

class Stop extends Error {}
const stop = (message: string): never => {
  throw new Stop(message);
};
const step = (text: string) => console.log(`\n\x1b[1m› ${text}\x1b[0m`);

const { values: options, positionals } = parseArgs({
  allowPositionals: true,
  options: { "dry-run": { type: "boolean", default: false }, continue: { type: "boolean", default: false } },
});
const version = positionals[0] ?? "";
const dryRun = options["dry-run"];

const temp = realpathSync(mkdtempSync(join(tmpdir(), "deskhand-release-")));
/** Where the work happens, and where it is pushed to. A dry run swaps them for temporary copies. */
let root = HERE;
let tapRemote = "git@github.com:teziovsky/homebrew-tap.git";
/** Set while the release has changed files it has not committed. */
let uncommitted = false;
/** Set once the owner said yes and something may be public. */
let publishing = false;

function run(command: string, args: string[], { cwd = root, env = {} }: { cwd?: string; env?: Record<string, string> } = {}) {
  // Without a pager: one waits for a key press in the middle of the release.
  const { status, error } = spawnSync(command, args, { cwd, stdio: "inherit", env: { ...process.env, GIT_PAGER: "cat", PAGER: "cat", ...env } });
  if (error) stop(`${command}: ${error.message}`);
  if (status !== 0) stop(`This failed: ${command} ${args.join(" ")}`);
}
/** The command's output, or `null` when it fails. */
function ask(command: string, args: string[], cwd = root): string | null {
  const { status, stdout } = spawnSync(command, args, { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
  return status === 0 ? stdout.trim() : null;
}
const git = (...args: string[]) => run("git", args);
const path = (file: string) => join(root, file);
const zip = () => path(`apps/mac/dist/${zipName(version)}`);
const sha256 = (data: Uint8Array) => createHash("sha256").update(data).digest("hex");

/** The version the page offers now, read as text because a dry run reads it from another directory. */
const released = () => /version: "([\d.]+)", cask/.exec(readFileSync(path(PAGE_RELEASE), "utf8"))?.[1] ?? null;

function putFilesBack() {
  if (!uncommitted) return;
  uncommitted = false;
  spawnSync("git", ["restore", "--staged", "--worktree", "--", PLIST, PAGE_RELEASE, README], { cwd: root });
  if (ask("git", ["ls-files", "--error-unmatch", "--", PAGE_APPCAST]) === null) rmSync(path(PAGE_APPCAST), { force: true });
  else spawnSync("git", ["restore", "--staged", "--worktree", "--", PAGE_APPCAST], { cwd: root });
}

/** A second copy of the app with the same identifier confuses macOS; the zip is what counts. */
function removeBuiltApp() {
  const app = path("apps/mac/build/Deskhand.app");
  if (!existsSync(app)) return;
  spawnSync(LSREGISTER, ["-u", app], { stdio: "ignore" });
  rmSync(app, { recursive: true, force: true });
}

function useTemporaryCopies() {
  step("Dry run: copying the repositories");
  const origin = join(temp, "origin.git");
  run("git", ["clone", "-q", "--bare", HERE, origin]);
  root = join(temp, "repo");
  run("git", ["clone", "-q", "-b", "develop", origin, root], { cwd: temp });
  git("branch", "-q", "--track", "main", "origin/main");

  const tapCopy = join(temp, "tap.git");
  run("git", ["clone", "-q", "--bare", tapRemote, tapCopy], { cwd: temp });
  tapRemote = tapCopy;
}

function checkRepository() {
  step("Checking the repository");
  if (ask("git", ["branch", "--show-current"]) !== "develop") stop("Switch to develop first.");
  if (ask("git", ["status", "--porcelain"]) !== "") stop("There are uncommitted changes. Commit or put them away first.");
  git("fetch", "-q", "origin");
  for (const branch of ["develop", "main"]) {
    if (ask("git", ["merge-base", "--is-ancestor", `origin/${branch}`, branch]) === null) stop(`Local ${branch} is behind origin. Pull it first.`);
  }
  if (ask("git", ["merge-base", "--is-ancestor", "main", "develop"]) === null) stop("main has commits develop does not. Merge them into develop first.");
}

function checkNewVersion() {
  const current = ask("/usr/libexec/PlistBuddy", ["-c", "Print :CFBundleShortVersionString", path(PLIST)]) ?? "";
  if (compareVersions(version, current) < 0) stop(`The app already says ${current}; ${version} is older.`);
  const last = released();
  if (last && compareVersions(version, last) <= 0) stop(`${last} is already released; the next version must be newer.`);
  const notes = `apps/mac/release-notes/${version}.md`;
  if (!existsSync(path(notes)) || readFileSync(path(notes), "utf8").trim() === "") stop(`Write what changed in ${notes} and commit it first.`);
}

function checkAccess() {
  if (ask("gh", ["auth", "status"]) === null) stop("Log in to GitHub first: gh auth login");
  if (ask("gh", ["repo", "view", REPO, "--json", "visibility", "--jq", ".visibility"]) !== "PUBLIC") {
    stop(`https://github.com/${REPO} is not there or not public.`);
  }
  if (!options.continue && ask("gh", ["release", "view", `v${version}`, "--repo", REPO]) !== null) stop(`v${version} is already on GitHub.`);
}

/** This repository is public, so whatever is committed is too. */
function checkPrivateData() {
  step("Looking for private data in the committed files");
  if (!existsSync(PRIVATE_PATTERNS)) stop(`There are no patterns to look for in ${PRIVATE_PATTERNS}.`);
  // Sparkle's licence names its authors' addresses, not the owner's.
  const { status, stdout } = spawnSync("git", ["grep", "-nIE", "-f", PRIVATE_PATTERNS, "HEAD", "--", ".", ":!apps/mac/LICENSES/Sparkle-MIT.txt"], {
    cwd: root,
    encoding: "utf8",
  });
  // 1 means "nothing found"; anything above it is a failed search.
  if (status === 0) stop(`Private data in committed files:\n${stdout}`);
  if (status !== 1) stop("The search for private data failed.");
}

function build() {
  uncommitted = true;
  run("/usr/libexec/PlistBuddy", ["-c", `Set :CFBundleShortVersionString ${version}`, PLIST]);
  step(dryRun ? "Testing, building and signing the app (not notarizing it)" : "Testing, building, signing and notarizing the app");
  run("bash", ["apps/mac/scripts/release.sh"], { env: dryRun ? { DRY_RUN: "1" } : {} });
  removeBuiltApp();

  step("Preparing the page");
  writeFileSync(path(PAGE_RELEASE), pageRelease(version));
  writeFileSync(path(README), readmeRelease(readFileSync(path(README), "utf8")));
  writeFileSync(path(PAGE_APPCAST), readFileSync(path("apps/mac/dist/appcast.xml")));
  checkAppcast();
  run("pnpm", ["install", "--frozen-lockfile"]);
  run("pnpm", ["landing:test"]);
}

function checkAppcast() {
  if (!existsSync(zip())) stop(`There is no ${zip()}.`);
  const problem = appcastProblem(readFileSync(path(PAGE_APPCAST), "utf8"), version, statSync(zip()).size);
  if (problem) stop(`The list of versions is wrong: ${problem}.`);
}

function confirm() {
  const unpushed = ask("git", ["rev-list", "--count", "origin/main..develop"]);
  console.log(`
Deskhand ${version}, ${(statSync(zip()).size / 1e6).toFixed(1)} MB

${readFileSync(path(`apps/mac/release-notes/${version}.md`), "utf8").trim()}

"yes" publishes, in this order:
  1. develop and the zip on https://github.com/${REPO}
  2. the Homebrew cask
  3. main (${unpushed} ${unpushed === "1" ? "commit" : "commits"} behind develop), which puts the version on ${SITE}
After that, installed copies offer it to their owners. That cannot be taken back, only followed by a newer version.
`);
  if (dryRun) return console.log("Dry run: going on without asking, on the temporary copies.");
  const { stdout } = spawnSync("bash", ["-c", 'read -r -p "Publish? Type yes: " answer; printf %s "$answer"'], {
    encoding: "utf8",
    stdio: ["inherit", "pipe", "inherit"],
  });
  if (!["yes", "tak"].includes(stdout.trim().toLowerCase())) stop("Nothing was published.");
}

function commit() {
  git("add", "--", ...CHANGED);
  git("commit", "-q", "-m", `release: Deskhand ${version}`);
  uncommitted = false;
}

async function publishApp() {
  step("Publishing the app on GitHub");
  // Only develop: a push to main deploys the page, and the file has to be there first.
  git("push", "-q", "origin", "develop");
  const commitId = ask("git", ["rev-parse", "develop"]) ?? "";
  if (dryRun) return console.log(`Dry run: would create release v${version} at ${commitId.slice(0, 7)} with ${zipName(version)}.`);

  if (ask("gh", ["release", "view", `v${version}`, "--repo", REPO]) === null) {
    run("gh", [
      "release", "create", `v${version}`, zip(), "--repo", REPO, "--target", commitId,
      "--title", `Deskhand ${version}`, "--notes-file", path(`apps/mac/release-notes/${version}.md`),
    ]);
  }
  // Everything after this points people to the file, so it has to be there and be this one.
  const expected = sha256(readFileSync(zip()));
  for (let attempt = 1; ; attempt++) {
    const response = await fetch(downloadUrl(version)).catch(() => null);
    if (response?.ok) {
      if (sha256(new Uint8Array(await response.arrayBuffer())) !== expected) stop(`${downloadUrl(version)} is not the zip built here.`);
      return console.log(`${downloadUrl(version)} can be downloaded.`);
    }
    if (attempt === 6) stop(`${downloadUrl(version)} cannot be downloaded (${response?.status ?? "no answer"}).`);
    await sleep(5000);
  }
}

function publishCask() {
  step("Updating Homebrew");
  const copy = join(temp, "tap");
  run("git", ["clone", "-q", tapRemote, copy], { cwd: temp });
  run("mkdir", ["-p", "Casks"], { cwd: copy });
  writeFileSync(join(copy, "Casks/deskhand.rb"), cask(version, sha256(readFileSync(zip()))));
  const readme = join(copy, "README.md");
  writeFileSync(readme, tapReadme(readFileSync(readme, "utf8")));
  if (ask("git", ["status", "--porcelain"], copy) === "") return console.log("The cask is already up to date.");
  run("git", ["config", "user.name", "teziovsky"], { cwd: copy });
  // The address GitHub shows instead of a private one.
  run("git", ["config", "user.email", "36273653+teziovsky@users.noreply.github.com"], { cwd: copy });
  run("git", ["add", "-A"], { cwd: copy });
  run("git", ["commit", "-q", "-m", `deskhand ${version}`], { cwd: copy });
  run("git", ["push", "-q", "origin", "HEAD"], { cwd: copy });
  run("git", ["show", "--stat", "--format=%s"], { cwd: copy });
}

async function publishPage() {
  step("Pushing develop and main, which deploys the page");
  if (ask("git", ["merge-base", "--is-ancestor", "develop", "main"]) === null) {
    git("checkout", "-q", "main");
    git("merge", "-q", "--no-ff", "develop", "-m", `Merge branch 'develop': Deskhand ${version}`);
    git("checkout", "-q", "develop");
    git("merge", "-q", "--ff-only", "main");
  }
  git("push", "-q", "origin", "develop", "main");
  if (dryRun) return;
  for (let attempt = 0; attempt < 40; attempt++) {
    const live = await fetch(`${SITE}/appcast.xml`, { cache: "no-store" }).then((response) => (response.ok ? response.text() : ""), () => "");
    if (live === readFileSync(path(PAGE_APPCAST), "utf8")) return console.log(`${SITE} offers ${version}.`);
    await sleep(10_000);
  }
  stop(`Everything is published, but ${SITE} does not show ${version} yet. Look at the build: Cloudflare › Worker "deskhand" › Builds.`);
}

async function release() {
  if (!isVersion(version)) stop("Usage: pnpm release <version> [--dry-run | --continue], for example: pnpm release 1.1.0");
  if (dryRun && options.continue) stop("--dry-run and --continue do not go together.");
  if (!dryRun && !isatty(0)) stop("Run it in a terminal: it asks before it publishes.");

  if (dryRun) useTemporaryCopies();
  checkRepository();
  if (!dryRun) checkAccess();
  if (options.continue) {
    if (released() !== version) stop(`There is no unfinished release of ${version}: run it without --continue.`);
    checkAppcast();
    confirm();
  } else {
    checkNewVersion();
    checkPrivateData();
    build();
    confirm();
    commit();
  }
  publishing = true;
  await publishApp();
  publishCask();
  await publishPage();
  step(dryRun ? `The dry run of ${version} went through. Nothing was published.` : `Deskhand ${version} is out.`);
}

process.on("SIGINT", () => {
  putFilesBack();
  rmSync(temp, { recursive: true, force: true });
  process.exit(130);
});

try {
  await release();
} catch (error) {
  if (!(error instanceof Stop)) throw error;
  console.error(`\n${error.message}`);
  if (publishing && !dryRun) console.error(`Once that is fixed, finish the release with: pnpm release ${version} --continue`);
  process.exitCode = 1;
} finally {
  putFilesBack();
  removeBuiltApp();
  rmSync(temp, { recursive: true, force: true });
}
