import { expect, type Locator, type Page, test } from "@playwright/test";

const row = (page: Page, module: string) => page.locator(`[data-module="${module}"]`);
const toggle = (page: Page, module: string) => row(page, module).locator("[data-switch]");
const action = (page: Page, module: string) => row(page, module).locator("[data-action]");
const thumbs = (page: Page) => page.locator("[data-thumb]:visible");
const shelf = (page: Page) => page.locator("[data-shelf]");
const inView = (element: Locator) =>
  expect
    .poll(() =>
      element.evaluate((node) => {
        const { top, bottom } = node.getBoundingClientRect();
        return top >= 0 && bottom <= window.innerHeight;
      }),
    )
    .toBe(true);

async function center(element: Locator) {
  const box = await element.boundingBox();
  if (!box) throw new Error("not on screen");
  return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
}

async function grab(page: Page, file: string) {
  const from = await center(page.locator(`[data-file="${file}"] svg`));
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(from.x + 20, from.y - 20, { steps: 3 });
}

/** Where the shelf is once it has slid out. */
async function settled(element: Locator) {
  await element.evaluate((node) => Promise.all(node.getAnimations().map((animation) => animation.finished)));
  const box = await element.boundingBox();
  if (!box) throw new Error("not on screen");
  return box;
}

/** What the browser sends while files from Finder are dragged over a point and let go there. */
function dragFiles(page: Page, at: { x: number; y: number }, names: string[]) {
  return page.evaluate(
    ({ at, names }) => {
      const dataTransfer = new DataTransfer();
      // One made by a script ignores changes of its dropEffect.
      Object.defineProperty(dataTransfer, "dropEffect", { value: "none", writable: true });
      for (const name of names) dataTransfer.items.add(new File(["x"], name, { lastModified: 1 }));
      const target = document.elementFromPoint(at.x, at.y) ?? document.body;
      const send = (type: string) => {
        const event = new DragEvent(type, { dataTransfer, clientX: at.x, clientY: at.y, bubbles: true, cancelable: true });
        target.dispatchEvent(event);
        return event;
      };
      const over = send("dragover");
      const effect = over.dataTransfer?.dropEffect;
      // The browser sends no drop where the page refused it.
      if (over.defaultPrevented && effect !== "none") send("drop");
      else send("dragleave");
      return { taken: over.defaultPrevented, effect };
    },
    { at, names },
  );
}

test.beforeEach(async ({ page }) => {
  await page.goto("/");
});

test("everything starts off, also after a reload", async ({ page }) => {
  await toggle(page, "displays").check();
  await toggle(page, "shelf").check();
  await page.reload();
  for (const item of await page.locator("[data-switch]").all()) await expect(item).not.toBeChecked();
  await expect(page.locator("[data-action]:visible")).toHaveCount(0);
  await expect(shelf(page)).toBeHidden();
  await page.locator("[data-menu-button]").click();
  await expect(page.locator("[data-menu]")).toHaveText(/^\s*Every module is off\.\s*$/, { useInnerText: true });
});

test("a module's name is a label for its switch", async ({ page }) => {
  await page.getByText("Window Switcher", { exact: true }).first().click();
  await expect(page.getByRole("checkbox", { name: "Window Switcher" })).toBeChecked();
});

test("mouse: ⌥ speeds up scrolling Notes three times, and only there", async ({ page }) => {
  const notes = page.locator("[data-notes]");
  const at = await center(notes);
  const wheel = (altKey: boolean) =>
    notes.evaluate((node, alt) => {
      node.scrollTop = 0;
      const event = new WheelEvent("wheel", { deltaY: 20, altKey: alt, bubbles: true, cancelable: true });
      node.dispatchEvent(event);
      return { top: node.scrollTop, taken: event.defaultPrevented };
    }, altKey);

  expect(await wheel(true)).toEqual({ top: 0, taken: false });
  await toggle(page, "mouse").check();
  expect(await wheel(true)).toEqual({ top: 60, taken: true });
  expect(await wheel(false)).toEqual({ top: 0, taken: false });
  const outside = await page.locator("h1").evaluate((node) => {
    const event = new WheelEvent("wheel", { deltaY: 20, altKey: true, bubbles: true, cancelable: true });
    node.dispatchEvent(event);
    return event.defaultPrevented;
  });
  expect(outside).toBe(false);
  await toggle(page, "mouse").uncheck();
  expect(await wheel(true)).toEqual({ top: 0, taken: false });

  await page.mouse.move(at.x, at.y);
  await page.mouse.wheel(0, 30);
  await expect.poll(() => notes.evaluate((node) => node.scrollTop)).toBeGreaterThan(0);
});

test("displays: brightness and the filter change the page, off puts it back", async ({ page }) => {
  const dim = page.locator("[data-dim]");
  const warmth = page.locator("[data-warmth]");
  await toggle(page, "displays").check();
  await expect(page.locator("[data-menu]")).toBeVisible();
  await page.locator("[data-brightness]").fill("25");
  await expect(page.locator("[data-brightness-value]")).toHaveText("25%");
  await expect(dim).toHaveCSS("opacity", "0.6375");
  await page.getByRole("checkbox", { name: "Blue light filter" }).check();
  await expect(warmth).toBeAttached();
  await expect(warmth).not.toHaveAttribute("hidden");
  await page.locator("[data-strength]").fill("100");
  await expect(warmth).toHaveCSS("opacity", "0.45");

  await toggle(page, "displays").uncheck();
  await expect(page.locator("[data-menu]")).toBeHidden();
  await expect(dim).toBeHidden();
  await expect(warmth).toBeHidden();
  await toggle(page, "displays").check();
  await expect(page.locator("[data-brightness]")).toHaveValue("100");
  await expect(page.getByRole("checkbox", { name: "Blue light filter" })).not.toBeChecked();
});

test("displays: the menu closes with Escape and gives the focus back", async ({ page }) => {
  await toggle(page, "displays").check();
  await action(page, "displays").click();
  await expect(page.locator("[data-menu]")).toBeHidden();
  await page.locator("[data-menu-button]").press("Enter");
  await page.locator("[data-brightness]").focus();
  await page.keyboard.press("Escape");
  await expect(page.locator("[data-menu]")).toBeHidden();
  await expect(page.locator("[data-menu-button]")).toBeFocused();
  await expect(page.locator("[data-menu-button]")).toHaveAttribute("aria-expanded", "false");
});

test("shelf: a picture dropped on the notch is parked once, and stays on the desk", async ({ page }) => {
  const notch = page.locator("[data-notch]");
  const to = await center(notch);
  await toggle(page, "shelf").check();
  for (let time = 0; time < 2; time++) {
    await grab(page, "forest");
    await expect(notch).toHaveClass(/ready/);
    await page.mouse.move(to.x, to.y, { steps: 5 });
    await expect(notch).toHaveClass(/over/);
    await page.mouse.up();
    await expect(notch).not.toHaveClass(/ready|over/);
    await expect(thumbs(page)).toHaveCount(1);
    await expect(page.locator('[data-file="forest"]')).toHaveCSS("transform", "none");
  }
});

test("shelf: a picture dropped elsewhere goes back, and nothing is parked while the module is off", async ({ page }) => {
  const notch = page.locator("[data-notch]");
  const to = await center(notch);
  await grab(page, "sea");
  await page.mouse.move(to.x, to.y, { steps: 5 });
  await expect(notch).not.toHaveClass(/ready/);
  await page.mouse.up();
  await page.locator('[data-file="sea"]').click();
  await toggle(page, "shelf").check();
  await expect(thumbs(page)).toHaveCount(0);

  await grab(page, "sea");
  await page.mouse.up();
  await expect(thumbs(page)).toHaveCount(0);
  await expect(page.locator('[data-file="sea"]')).toHaveCSS("transform", "none");
});

test("shelf: takes a picture dropped straight on it, also by its edge, and shows that it will", async ({ page }) => {
  await toggle(page, "shelf").check();
  const box = await settled(shelf(page));
  await grab(page, "forest");
  await expect(shelf(page)).toHaveClass(/ready/);
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, { steps: 5 });
  await expect(shelf(page)).toHaveClass(/over/);
  await page.mouse.up();
  await expect(shelf(page)).not.toHaveClass(/ready|over/);
  await expect(thumbs(page)).toHaveCount(1);

  await grab(page, "sea");
  await page.mouse.move(box.x - 25, box.y + box.height / 2, { steps: 5 });
  await expect(shelf(page)).toHaveClass(/over/);
  await page.mouse.up();
  await expect(thumbs(page)).toHaveCount(2);
});

test("shelf: dragging with a mouse works in a narrow window too", async ({ page }) => {
  await page.setViewportSize({ width: 900, height: 1300 });
  await toggle(page, "shelf").check();
  await settled(shelf(page));
  await shelf(page).scrollIntoViewIfNeeded();
  const to = await center(shelf(page));
  await grab(page, "forest");
  await page.mouse.move(to.x, to.y, { steps: 5 });
  await page.mouse.up();
  await expect(thumbs(page)).toHaveCount(1);
  // There is no notch here, so the corner where it would be takes nothing.
  await grab(page, "sea");
  await page.mouse.move(5, 5, { steps: 5 });
  await page.mouse.up();
  await expect(thumbs(page)).toHaveCount(1);
});

test("shelf: takes real files from outside the page, on the shelf and on the notch", async ({ page }) => {
  expect((await dragFiles(page, { x: 1400, y: 640 }, ["Report.pdf"])).taken).toBe(false);
  await toggle(page, "shelf").check();
  await settled(shelf(page));
  const onShelf = await center(shelf(page));
  const onNotch = await center(page.locator("[data-notch]"));

  expect(await dragFiles(page, onShelf, ["Report.pdf", "Plan.txt"])).toEqual({ taken: true, effect: "copy" });
  await expect(thumbs(page)).toHaveText(["Report.pdf", "Plan.txt"]);
  await expect(shelf(page)).not.toHaveClass(/ready|over/);
  await dragFiles(page, onNotch, ["Photo.png", "Plan.txt"]);
  await expect(thumbs(page)).toHaveText(["Report.pdf", "Plan.txt", "Photo.png"]);

  // Beside both, the page refuses the file: the browser must not open it and leave the page.
  expect(await dragFiles(page, { x: 20, y: 500 }, ["Lost.txt"])).toEqual({ taken: true, effect: "none" });
  await expect(thumbs(page)).toHaveCount(3);

  await page.getByRole("button", { name: "Remove from the shelf: Report.pdf" }).press("Enter");
  await expect(thumbs(page)).toHaveText(["Plan.txt", "Photo.png"]);
  await page.getByRole("button", { name: "Clear Shelf" }).press("Enter");
  await expect(thumbs(page)).toHaveCount(0);
  await expect(page.locator('[data-file="mountains"]')).toBeFocused();
});

test("shelf: many files scroll inside it", async ({ page }) => {
  await toggle(page, "shelf").check();
  await settled(shelf(page));
  const names = Array.from({ length: 12 }, (_, index) => `A rather long file name ${index}.txt`);
  await dragFiles(page, await center(shelf(page)), names);
  await expect(thumbs(page)).toHaveCount(12);
  const desk = await page.locator("[data-desk]").boundingBox();
  const box = await shelf(page).boundingBox();
  expect((box?.y ?? 0) + (box?.height ?? 0)).toBeLessThanOrEqual((desk?.y ?? 0) + (desk?.height ?? 0));
  await expect(page.getByRole("button", { name: "Clear Shelf" })).toBeInViewport();
});

test("shelf: a drag the system interrupts leaves nothing behind", async ({ page }) => {
  await toggle(page, "shelf").check();
  await grab(page, "sea");
  await page.locator('[data-file="sea"]').dispatchEvent("pointercancel");
  await expect(page.locator("[data-notch]")).not.toHaveClass(/ready/);
  await expect(page.locator('[data-file="sea"]')).toHaveCSS("transform", "none");
  await page.mouse.up();
  await expect(thumbs(page)).toHaveCount(0);
});

test("shelf: works from the keyboard, also right after a drag", async ({ page }) => {
  await toggle(page, "shelf").check();
  await grab(page, "sea");
  await page.mouse.up();
  await page.locator('[data-file="sea"]').press("Enter");
  await page.locator('[data-file="forest"]').press("Enter");
  await expect(thumbs(page)).toHaveCount(2);

  await page.getByRole("button", { name: "Remove from the shelf: Sea.jpg" }).press("Enter");
  await expect(thumbs(page)).toHaveCount(1);
  await expect(page.locator('[data-thumb="forest"]')).toBeFocused();
  await page.getByRole("button", { name: "Clear Shelf" }).press("Enter");
  await expect(thumbs(page)).toHaveCount(0);
  await expect(page.getByText("Drop files here")).toBeVisible();
  await expect(page.locator('[data-file="forest"]')).toBeFocused();
});

test("shelf: switching it off hides it and keeps what is on it", async ({ page }) => {
  await toggle(page, "shelf").check();
  await page.locator('[data-file="sea"]').click();
  await expect(thumbs(page)).toHaveCount(1);
  await toggle(page, "shelf").uncheck();
  await expect(shelf(page)).toBeHidden();
  await toggle(page, "shelf").check();
  await expect(thumbs(page)).toHaveCount(1);
});

test("switcher: arrows choose, Return brings the window to the front", async ({ page }) => {
  const front = () =>
    page
      .locator("[data-window]")
      .evaluateAll((all) =>
        all.reduce((a, b) => (Number(getComputedStyle(a).zIndex) > Number(getComputedStyle(b).zIndex) ? a : b)).getAttribute("data-window"),
      );
  expect(await front()).toBe("terminal");
  await toggle(page, "switcher").check();
  await action(page, "switcher").press("Enter");
  await expect(page.locator("[data-pick]")).toHaveCount(3);
  await expect(page.locator('[data-pick="preview"]')).toBeFocused();
  await page.keyboard.press("ArrowDown");
  await expect(page.locator('[data-pick="notes"]')).toBeFocused();
  await page.keyboard.press("ArrowDown");
  await expect(page.locator('[data-pick="terminal"]')).toBeFocused();
  await page.keyboard.press("ArrowUp");
  await page.keyboard.press("Enter");
  await expect(page.locator("[data-switcher]")).toBeHidden();
  expect(await front()).toBe("notes");
  await expect(action(page, "switcher")).toBeFocused();

  await action(page, "switcher").click();
  await expect(page.locator("[data-pick]").first()).toHaveAttribute("data-pick", "notes");
  await page.keyboard.press("Escape");
  await expect(page.locator("[data-switcher]")).toBeHidden();
  await expect(action(page, "switcher")).toBeFocused();
  expect(await front()).toBe("notes");
});

test("switcher: closes with a click beside it and when it is switched off", async ({ page }) => {
  await toggle(page, "switcher").check();
  await action(page, "switcher").click();
  await page.mouse.click(8, 500);
  await expect(page.locator("[data-switcher]")).toBeHidden();
  await action(page, "switcher").click();
  await toggle(page, "switcher").evaluate((node: HTMLInputElement) => node.click());
  await expect(page.locator("[data-switcher]")).toBeHidden();
});

test("layouts: arranges three windows, says so for 2.5 s after the last time, and scatters them", async ({ page }) => {
  await page.clock.install();
  const stage = page.locator("[data-stage]");
  const hud = page.locator("[data-hud]");
  const share = (id: string) =>
    page.locator(`[data-window="${id}"]`).evaluate((node) => {
      const all = node.parentElement?.getBoundingClientRect();
      const own = node.getBoundingClientRect();
      return Math.round(((own.width * own.height) / ((all?.width ?? 1) * (all?.height ?? 1))) * 100);
    });
  await toggle(page, "layouts").check();
  await action(page, "layouts").click();
  await expect(action(page, "layouts")).toHaveText("Scatter");
  await page.clock.runFor(2000);
  await expect.poll(() => share("notes")).toBe(49);
  await expect.poll(() => share("preview")).toBe(24);
  await expect.poll(() => share("terminal")).toBe(24);

  await page.locator("[data-menu-button]").click();
  await page.locator("[data-menu-arrange]").click();
  await page.clock.runFor(2000);
  await expect(hud).toBeVisible();
  await page.clock.runFor(600);
  await expect(hud).toBeHidden();

  await action(page, "layouts").click();
  await expect(stage).not.toHaveClass(/arranged/);
  await expect(action(page, "layouts")).toHaveText("Arrange");
  await action(page, "layouts").click();
  await toggle(page, "layouts").uncheck();
  await expect(stage).not.toHaveClass(/arranged/);
  await expect(hud).toBeHidden();
});

test("the menu has only the items of the modules that are on", async ({ page }) => {
  const menu = page.locator("[data-menu]");
  await toggle(page, "shelf").check();
  await page.locator("[data-menu-button]").click();
  await expect(menu.getByRole("button")).toHaveText(["Hide Shelf"]);
  await menu.getByRole("button", { name: "Hide Shelf" }).click();
  await expect(shelf(page)).toBeHidden();
  await expect(menu.getByRole("button")).toHaveText(["Show Shelf"]);
  await expect(menu.locator("[data-brightness]")).toBeHidden();
});

test("on a low screen Arrange and Switch bring the windows into view", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 780 });
  await toggle(page, "layouts").check();
  await action(page, "layouts").click();
  await inView(page.locator("[data-stage]"));
  await page.evaluate(() => window.scrollTo(0, 0));
  await toggle(page, "switcher").check();
  await action(page, "switcher").click();
  await inView(page.locator("[data-switcher]"));
  await page.locator('[data-pick="preview"]').click();
  await inView(page.locator("[data-stage]"));
});

test("reduced motion: the same end state at once", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await toggle(page, "layouts").check();
  await action(page, "layouts").click();
  await expect(page.locator('[data-window="notes"]')).toHaveCSS("transition-property", "none");
  await expect(page.locator("[data-stage]")).toHaveClass(/arranged/);
});

test.describe("on a phone", () => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true });

  test("a tap parks a picture, targets are large, the mouse module explains itself", async ({ page }) => {
    await expect(page.locator("[data-notch]")).toBeHidden();
    await toggle(page, "mouse").check();
    await expect(row(page, "mouse")).toContainText("Try it on your Mac", { useInnerText: true });
    await toggle(page, "shelf").check();
    await page.locator('[data-file="sea"]').tap();
    await expect(thumbs(page)).toHaveCount(1);
    await inView(shelf(page));
    for (const module of ["displays", "switcher", "layouts"]) await toggle(page, module).check();
    const small = await page.locator(".desk button:visible, .desk label:visible, .bar a:visible").evaluateAll((all) =>
      all.filter((node) => node.getBoundingClientRect().height < 44).map((node) => node.outerHTML.slice(0, 80)),
    );
    expect(small).toEqual([]);
  });
});
