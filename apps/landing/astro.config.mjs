import sitemap from "@astrojs/sitemap";
import { defineConfig } from "astro/config";

import { site } from "./src/site.ts";

export default defineConfig({
  ...(site.siteUrl
    ? {
        site: site.siteUrl,
        // Nothing to index before the release.
        integrations: site.release ? [sitemap({ i18n: { defaultLocale: "en", locales: { en: "en", pl: "pl" } } })] : [],
      }
    : {}),
  // Keeps the spaces between inline elements.
  compressHTML: true,
  devToolbar: { enabled: false },
  server: { port: 8020 },
});
