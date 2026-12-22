/** Stops a deploy that would offer a file nobody can download yet: the page's button and the app's update feed. */
import { existsSync, readFileSync } from "node:fs";

import { site } from "../src/site.ts";

const feed = new URL("../public/appcast.xml", import.meta.url);
const inFeed = existsSync(feed)
  ? [...readFileSync(feed, "utf8").matchAll(/<enclosure[^>]*\surl="([^"]+)"/g)].flatMap((match) => match[1] ?? [])
  : [];
if (existsSync(feed) && inFeed.length === 0) {
  console.error("public/appcast.xml offers no file.");
  process.exit(1);
}

const urls = new Set([...(site.release ? [site.release.downloadUrl] : []), ...inFeed]);
for (const url of urls) {
  const status = await fetch(url, { method: "HEAD" }).then(
    (response) => response.status,
    (error: unknown) => String(error),
  );
  if (status !== 200) {
    console.error(`Not deploying: ${url} cannot be downloaded (${status}).`);
    process.exit(1);
  }
}
console.log(`Downloads checked: ${urls.size}`);
