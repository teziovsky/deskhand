import { chromium } from "@playwright/test";

/**
 * Draws public/og-en.png and public/og-pl.png, the pictures shown with a shared link, from the built page.
 * Run `pnpm build && pnpm og` after changing the headline, the wallpaper or the Modules window.
 */
await import("../tests/serve.ts");

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, colorScheme: "light", reducedMotion: "reduce" });
for (const [language, path] of [
  ["en", "/"],
  ["pl", "/pl/"],
] as const) {
  await page.goto(`http://localhost:8431${path}`);
  await page.addStyleTag({
    content: `.bar, .notch, .files, .stage, .shelf-panel { visibility: hidden !important }
      .hero .buttons, .modules .intro, .row .when-on, .row .when-off, .row .action { display: none !important }
      .row .without-js { display: block !important }
      .desk { height: 630px } .hero { top: 150px; width: 470px } .modules { top: 138px }
      .hero::before { content: "Deskhand"; font-size: 22px; font-weight: 650 }`,
  });
  for (const module of ["shelf", "layouts", "mouse"]) await page.locator(`#switch-${module}`).check();
  await page.mouse.move(0, 0);
  await page.evaluate(() => (document.activeElement as HTMLElement | null)?.blur());
  await page.screenshot({ path: `public/og-${language}.png` });
}
await browser.close();
process.exit(0);
