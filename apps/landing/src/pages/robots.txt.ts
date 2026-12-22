import type { APIRoute } from "astro";

import { site } from "../site";

/** Crawlers may read the page before the release too: that is how they see its `noindex`. */
export const GET: APIRoute = () => {
  const lines = ["User-agent: *", "Allow: /"];
  if (site.siteUrl && site.release) lines.push("", `Sitemap: ${new URL("sitemap-index.xml", site.siteUrl).href}`);
  return new Response(`${lines.join("\n")}\n`);
};
