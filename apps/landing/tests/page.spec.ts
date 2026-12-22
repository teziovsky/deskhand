import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

import { samplePort } from "../playwright.config";
import { site } from "../src/site";

const sample = `http://localhost:${samplePort}`;

test("before the release there is nothing to download and nothing to index", async ({ page, request }) => {
  test.skip(site.release !== null, "Deskhand is out");
  await page.goto("/");
  await expect(page.getByText("Not available yet")).toHaveCount(2);
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute("content", "noindex");
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute("href", "https://deskhand.jakubsoboczynski.pl/");
  await expect(page.locator('a[href*="github"]')).toHaveCount(0);
  await expect(page.getByText("Notarized by Apple")).toHaveCount(0);
  await expect(page.getByText(/homebrew|brew /i)).toHaveCount(0);
  expect(await (await request.get("/robots.txt")).text()).not.toContain("Sitemap");
  expect((await request.get("/sitemap-index.xml")).status()).toBe(404);
});

test("with a release the page offers it and may be indexed", async ({ page, request }) => {
  await page.goto(sample);
  await expect(page.getByRole("link", { name: "Download Deskhand 1.0.0" })).toHaveAttribute("href", /Deskhand-1\.0\.0\.zip$/);
  await expect(page.getByRole("link", { name: "Download for Mac" })).toHaveAttribute("href", "#install");
  await expect(page.getByRole("link", { name: "Source on GitHub" })).toBeVisible();
  await expect(page.getByRole("link", { name: "MIT licence" })).toHaveAttribute("href", /\/blob\/main\/LICENSE$/);
  await expect(page.getByText("Notarized by Apple")).toBeVisible();
  await expect(page.locator('meta[name="robots"]')).toHaveCount(0);
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute("href", "https://deskhand.example/");
  await expect(page.locator('link[hreflang="pl"]')).toHaveAttribute("href", "https://deskhand.example/pl/");
  const image = await page.locator('meta[property="og:image"]').getAttribute("content");
  expect((await request.get(`${sample}${new URL(image ?? "").pathname}`)).status()).toBe(200);
  expect(await (await request.get(`${sample}/robots.txt`)).text()).toContain("https://deskhand.example/sitemap-index.xml");
  const sitemap = await (await request.get(`${sample}/sitemap-0.xml`)).text();
  expect(sitemap).toContain("<loc>https://deskhand.example/pl/</loc>");
  expect(sitemap).not.toContain("404");
});

test("the Homebrew command is there, and Copy copies exactly that", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText: async (text: string) => void (document.documentElement.dataset["clipboard"] = text) },
    });
  });
  await page.goto(sample);
  const command = "brew install --cask example/tap/deskhand";
  await expect(page.locator("[data-command]")).toHaveText(command);
  await page.getByRole("button", { name: "Copy" }).click();
  await expect(page.getByRole("button", { name: "Copied" })).toBeVisible();
  await expect(page.locator("html")).toHaveAttribute("data-clipboard", command);
  await expect(page.getByRole("button", { name: "Copy", exact: true })).toBeVisible();
  await expect(page.locator("#install li").first()).toContainText("Homebrew does this for you.");
});

test("when the clipboard is refused, Copy selects the command", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator, "clipboard", { value: { writeText: () => Promise.reject(new Error("refused")) } });
  });
  await page.goto(sample);
  await page.getByRole("button", { name: "Copy" }).click();
  await expect.poll(() => page.evaluate(() => getSelection()?.toString().trim())).toBe("brew install --cask example/tap/deskhand");
});

test("the released page passes axe and does not scroll sideways on a phone", async ({ page }) => {
  for (const path of ["/", "/pl/"]) {
    await page.setViewportSize({ width: 360, height: 800 });
    await page.goto(`${sample}${path}`);
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(360);
    expect((await new AxeBuilder({ page }).analyze()).violations).toEqual([]);
  }
});

test("both languages link to each other", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("link", { name: "Polski" }).click();
  await expect(page.locator("html")).toHaveAttribute("lang", "pl");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Pomocna dłoń na Twoim biurku.");
  await page.getByRole("link", { name: "English" }).click();
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
});

test("an unknown address gets the error page", async ({ page }) => {
  const response = await page.goto("/nothing-here");
  expect(response?.status()).toBe(404);
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("There is no such page.");
});

for (const path of ["/", "/pl/"]) {
  for (const width of [360, 768, 1080, 1081, 1440, 1920]) {
    test(`${path} does not scroll sideways at ${width}px, with every module on`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await page.goto(path);
      const overflow = () => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(await overflow()).toBe(0);
      for (const toggle of await page.locator("[data-switch]").all()) await toggle.check();
      expect(await overflow()).toBe(0);
    });
  }

  for (const colorScheme of ["light", "dark"] as const) {
    test(`${path} passes axe in ${colorScheme}, off and on`, async ({ page }) => {
      await page.emulateMedia({ colorScheme, reducedMotion: "reduce" });
      await page.goto(path);
      expect((await new AxeBuilder({ page }).analyze()).violations).toEqual([]);
      for (const toggle of await page.locator("[data-switch]").all()) await toggle.check();
      await page.locator('[data-file="sea"]').press("Enter");
      await page.locator('[data-module="switcher"] [data-action]').click();
      expect((await new AxeBuilder({ page }).analyze()).violations).toEqual([]);
    });
  }
}

test("the page asks only its own address for anything, and reports no errors", async ({ page, baseURL }) => {
  const foreign: string[] = [];
  const errors: string[] = [];
  page.on("request", (request) => {
    if (!request.url().startsWith(baseURL ?? "")) foreign.push(request.url());
  });
  page.on("pageerror", (error) => errors.push(error.message));
  page.on("console", (message) => {
    if (message.type() === "error") errors.push(message.text());
  });
  await page.goto("/", { waitUntil: "networkidle" });
  for (const toggle of await page.locator("[data-switch]").all()) await toggle.check();
  expect(foreign).toEqual([]);
  expect(errors).toEqual([]);
});

test.describe("without JavaScript", () => {
  test.use({ javaScriptEnabled: false });

  test("the content and the desk are there, the controls are not", async ({ page }) => {
    await page.goto(sample);
    await expect(page.getByRole("link", { name: "Download Deskhand 1.0.0" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Read this before you install." })).toBeVisible();
    for (const id of ["notes", "preview", "terminal"]) await expect(page.locator(`[data-window="${id}"]`)).toBeVisible();
    await expect(page.locator('[data-module="shelf"]')).toContainText("A place to park files and text while you drag");
    await expect(page.locator("[data-switch]:visible, [data-action]:visible, [data-menu-button]:visible")).toHaveCount(0);
  });
});
