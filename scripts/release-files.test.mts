import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import { appcastProblem, cask, compareVersions, downloadUrl, isVersion, readmeRelease, tapReadme } from "./release-files.mts";

test("versions are three numbers, compared as numbers", () => {
  assert.ok(isVersion("1.10.0"));
  for (const wrong of ["1.1", "v1.1.0", "1.1.0-beta", "", "1.1.0 "]) assert.ok(!isVersion(wrong), wrong);
  assert.ok(compareVersions("1.10.0", "1.9.9") > 0);
  assert.ok(compareVersions("1.0.9", "1.1.0") < 0);
  assert.equal(compareVersions("1.1.0", "1.1.0"), 0);
});

test("the cask names the version once and lets Homebrew build the address", () => {
  const text = cask("1.2.3", "abc");
  assert.equal(text.match(/1\.2\.3/g)?.length, 1);
  assert.match(text, /sha256 "abc"/);
  assert.match(text, /v#\{version\}\/Deskhand-#\{version\}\.zip/);
});

test("the README shows how to install the app from the first release on", () => {
  const before = readFileSync(new URL("../README.md", import.meta.url), "utf8");
  const after = readmeRelease(before);
  assert.match(after, /^1\. Download the latest/m);
  assert.doesNotMatch(after, /not released yet|<!--/);
  assert.equal(readmeRelease(after), after);
});

test("the tap's README changes once", () => {
  const before = "There is nothing to install yet. Once there is, it goes like this:\n\nbrew install --cask teziovsky/tap/<app>\n";
  const after = tapReadme(before);
  assert.doesNotMatch(after, /nothing to install|<app>/);
  assert.equal(tapReadme(after), after);
});

test("a list of versions that would break updates is noticed", () => {
  const xml = (url: string, rest: string) =>
    `<item><sparkle:shortVersionString>1.1.0</sparkle:shortVersionString><enclosure url="${url}" ${rest}/></item>`;
  const good = xml(downloadUrl("1.1.0"), 'length="10" sparkle:edSignature="x=="');
  assert.equal(appcastProblem(good, "1.1.0", 10), null);
  assert.match(appcastProblem(good, "1.1.0", 11) ?? "", /different zip/);
  assert.match(appcastProblem(good, "1.2.0", 10) ?? "", /does not point/);
  assert.match(appcastProblem(good + good, "1.1.0", 10) ?? "", /2 files/);
  assert.match(appcastProblem("<rss/>", "1.1.0", 10) ?? "", /0 files/);
  assert.match(appcastProblem(xml(downloadUrl("1.1.0"), 'length="10"'), "1.1.0", 10) ?? "", /not signed/);
});
