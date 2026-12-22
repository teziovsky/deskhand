import type { ModuleId, PictureId } from "../i18n/copy";

/**
 * The demo on the first screen. All markup and every word is already in the page (components/Desk.astro);
 * this only switches classes, attributes and `hidden`.
 */

type WindowId = "notes" | "preview" | "terminal";

const desk = find("[data-desk]");
const menu = find("[data-menu]");
const menuButton = find("[data-menu-button]");
const notch = find("[data-notch]");
const files = find("[data-files]");
const stage = find("[data-stage]");
const notes = find("[data-notes]");
const shelf = find("[data-shelf]");
const parked = find("[data-parked]");
const clear = find("[data-clear]");
const menuShelf = find("[data-menu-shelf]");
const hud = find("[data-hud]");
const switcher = find("[data-switcher]");
const switcherList = find("[data-switcher-list]");
const brightness = find<HTMLInputElement>("[data-brightness]");
const filter = find<HTMLInputElement>("[data-filter]");
const strength = find<HTMLInputElement>("[data-strength]");

const on = new Set<ModuleId>();
/** Back to front. */
let order: WindowId[] = ["notes", "preview", "terminal"];
let hudTimer = 0;

function find<T extends HTMLElement = HTMLElement>(selector: string, root: ParentNode = document): T {
  const element = root.querySelector<T>(selector);
  if (!element) throw new Error(`The desk has no ${selector}`);
  return element;
}

function isOpen(element: HTMLElement): boolean {
  return !element.hidden;
}

function actionOf(module: ModuleId): HTMLElement {
  return find(`[data-module="${module}"] [data-action]`);
}

function setActionUsed(module: ModuleId, used: boolean) {
  const button = actionOf(module);
  button.textContent = (used ? button.dataset["back"] : button.dataset["start"]) ?? "";
}

/** Scrolls the page just enough to show the element. */
function reveal(element: HTMLElement) {
  const { top, bottom } = element.getBoundingClientRect();
  const margin = 16;
  const down = Math.min(bottom + margin - window.innerHeight, top - margin);
  const distance = top < margin ? top - margin : Math.max(0, down);
  if (distance) window.scrollBy({ top: distance });
}

// Menu

function setMenu(open: boolean) {
  if (!open && menu.contains(document.activeElement)) menuButton.focus({ preventScroll: true });
  menu.hidden = !open;
  menuButton.setAttribute("aria-expanded", String(open));
  setActionUsed("displays", open);
}

function updateMenuItems() {
  const groups = [...menu.querySelectorAll<HTMLElement>("[data-menu-for]")];
  for (const group of groups) group.hidden = !on.has(group.dataset["menuFor"] as ModuleId);
  find("[data-menu-empty]").hidden = groups.some((group) => !group.hidden);
}

// Displays

function updateDisplays() {
  const dim = find("[data-dim]");
  const warmth = find("[data-warmth]");
  dim.hidden = brightness.valueAsNumber === 100;
  dim.style.opacity = String(((100 - brightness.valueAsNumber) / 100) * 0.85);
  warmth.hidden = !filter.checked;
  warmth.style.opacity = String((strength.valueAsNumber / 100) * 0.45);
  find("[data-brightness-value]").textContent = `${brightness.value}%`;
  find("[data-strength-value]").textContent = `${strength.value}%`;
}

function resetDisplays() {
  brightness.value = "100";
  filter.checked = false;
  updateDisplays();
}

// Mouse

function scrollFaster(event: WheelEvent) {
  if (!event.altKey) return;
  event.preventDefault();
  const pixels = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? event.deltaY * 16 : event.deltaY;
  notes.scrollTop += pixels * 3;
}

// Shelf

function setShelf(out: boolean) {
  shelf.classList.toggle("out", out);
  menuShelf.textContent = (out ? menuShelf.dataset["hide"] : menuShelf.dataset["show"]) ?? "";
}

function updateShelf() {
  const empty = !parked.querySelector("[data-thumb]:not([hidden])");
  find("[data-shelf-empty]").hidden = !empty;
  parked.hidden = empty;
  clear.hidden = empty;
}

function park(id: PictureId) {
  if (!on.has("shelf")) return;
  putOnShelf([find(`[data-thumb="${id}"]`)]);
}

/** Real files dropped from outside the page. Only their names are read, and nothing leaves the browser. */
function parkFiles(dropped: FileList) {
  const template = find<HTMLTemplateElement>("[data-file-thumb]");
  putOnShelf(
    [...dropped].map((file) => {
      const key = `${file.name}/${file.size}/${file.lastModified}`;
      const parkedAlready = [...parked.children].find((thumb) => (thumb as HTMLElement).dataset["thumb"] === key);
      if (parkedAlready) return parkedAlready as HTMLElement;
      const thumb = find("[data-thumb]", template.content.cloneNode(true) as DocumentFragment);
      thumb.dataset["thumb"] = key;
      thumb.setAttribute("aria-label", `${thumb.getAttribute("aria-label")} ${file.name}`);
      find("[data-name]", thumb).textContent = file.name;
      thumb.hidden = true;
      return thumb;
    }),
  );
}

function putOnShelf(thumbs: HTMLElement[]) {
  for (const thumb of thumbs) {
    if (!thumb.hidden) continue;
    thumb.hidden = false;
    parked.append(thumb);
  }
  updateShelf();
  setShelf(true);
  reveal(shelf);
}

/** The desk keeps the picture: like the app's, this shelf holds references. */
function takeOff(thumbs: HTMLElement[]) {
  if (!thumbs.length) return;
  for (const thumb of thumbs) thumb.hidden = true;
  updateShelf();
  const last = files.querySelector<HTMLElement>(`[data-file="${CSS.escape(thumbs.at(-1)?.dataset["thumb"] ?? "")}"]`);
  const next = parked.querySelector<HTMLElement>("[data-thumb]:not([hidden])") ?? last ?? find("[data-file]", files);
  next.focus({ preventScroll: true });
}

function isOver(element: HTMLElement, point: MouseEvent, reach: number): boolean {
  const { left, right, top, bottom, width } = element.getBoundingClientRect();
  return (
    width > 0 &&
    point.clientX > left - reach &&
    point.clientX < right + reach &&
    point.clientY > top - reach &&
    point.clientY < bottom + reach
  );
}

/** The places that take a drop. The reach is about half a picture, so its edge is enough. */
function dropTargetAt(point: MouseEvent): HTMLElement | undefined {
  if (!on.has("shelf")) return undefined;
  return [notch, shelf].find((target) => (target === notch || target.classList.contains("out")) && isOver(target, point, 36));
}

/** Shows where a drop is possible and which place would take it now. `null` ends the drag. */
function showDropTargets(point: MouseEvent | null) {
  const target = point && dropTargetAt(point);
  for (const place of [notch, shelf]) {
    place.classList.toggle("ready", point !== null && on.has("shelf"));
    place.classList.toggle("over", place === target);
  }
}

function makeDraggable(file: HTMLElement) {
  const id = file.dataset["file"] as PictureId;
  let start: { x: number; y: number } | null = null;
  let moved = false;

  const letGo = () => {
    start = null;
    file.style.transform = "";
    file.classList.remove("dragging");
    files.classList.remove("dragging");
    showDropTargets(null);
  };

  file.addEventListener("pointerdown", (event) => {
    moved = false;
    // On a phone a tap does it, and a finger scrolls the page.
    if (event.button !== 0 || (event.pointerType === "touch" && !notch.offsetWidth)) return;
    file.setPointerCapture(event.pointerId);
    start = { x: event.clientX, y: event.clientY };
  });
  file.addEventListener("pointermove", (event) => {
    if (!start) return;
    const x = event.clientX - start.x;
    const y = event.clientY - start.y;
    if (!moved && Math.hypot(x, y) < 5) return;
    moved = true;
    file.style.transform = `translate(${x}px, ${y}px)`;
    file.classList.add("dragging");
    files.classList.add("dragging");
    showDropTargets(event);
  });
  file.addEventListener("pointerup", (event) => {
    const dropped = start && moved && dropTargetAt(event);
    letGo();
    if (dropped) park(id);
  });
  file.addEventListener("pointercancel", letGo);
  file.addEventListener("click", (event) => {
    // A drag ends with a click too. A click from the keyboard has no detail.
    if (!moved || event.detail === 0) park(id);
    moved = false;
  });
}

// Windows

function raise(id: WindowId) {
  order = [...order.filter((other) => other !== id), id];
  order.forEach((other, index) => {
    find(`[data-window="${other}"]`).style.zIndex = String(index + 1);
  });
}

function setArranged(arranged: boolean) {
  window.clearTimeout(hudTimer);
  stage.classList.toggle("arranged", arranged);
  setActionUsed("layouts", arranged);
  hud.hidden = !arranged;
  if (!arranged) return;
  hudTimer = window.setTimeout(() => {
    hud.hidden = true;
  }, 2500);
  reveal(stage);
}

function arrange() {
  setSwitcher(false);
  setMenu(false);
  setArranged(true);
}

// Window switcher

function setSwitcher(open: boolean) {
  if (open === isOpen(switcher)) return;
  if (!open) {
    if (switcher.contains(document.activeElement)) actionOf("switcher").focus({ preventScroll: true });
    switcher.hidden = true;
    return;
  }
  for (const id of [...order].reverse()) switcherList.append(find(`[data-pick="${id}"]`, switcherList));
  switcher.hidden = false;
  // The window before this one, as ⌘⇥ does.
  choices()[1]?.focus({ preventScroll: true });
  reveal(switcher);
}

function choices(): HTMLElement[] {
  return [...switcherList.querySelectorAll<HTMLElement>("[data-pick]")];
}

function moveChoice(step: number) {
  const all = choices();
  const index = all.indexOf(document.activeElement as HTMLElement);
  all[(index + step + all.length) % all.length]?.focus();
}

// Modules

const switchedOn: Partial<Record<ModuleId, () => void>> = {
  mouse: () => notes.addEventListener("wheel", scrollFaster, { passive: false }),
  displays: () => setMenu(true),
  shelf: () => setShelf(true),
};

const switchedOff: Partial<Record<ModuleId, () => void>> = {
  mouse: () => notes.removeEventListener("wheel", scrollFaster),
  displays: () => {
    resetDisplays();
    setMenu(false);
  },
  shelf: () => setShelf(false),
  switcher: () => setSwitcher(false),
  layouts: () => setArranged(false),
};

for (const row of desk.querySelectorAll<HTMLElement>("[data-module]")) {
  const id = row.dataset["module"] as ModuleId;
  const toggle = find<HTMLInputElement>("[data-switch]", row);
  // Some browsers bring the old state back after a reload.
  toggle.checked = false;
  toggle.addEventListener("change", () => {
    row.classList.toggle("on", toggle.checked);
    if (toggle.checked) on.add(id);
    else on.delete(id);
    const action = row.querySelector<HTMLElement>("[data-action]");
    if (action) action.hidden = !toggle.checked;
    (toggle.checked ? switchedOn : switchedOff)[id]?.();
    updateMenuItems();
  });
}

actionOf("displays").addEventListener("click", () => setMenu(!isOpen(menu)));
actionOf("switcher").addEventListener("click", () => setSwitcher(!isOpen(switcher)));
actionOf("layouts").addEventListener("click", () => {
  if (stage.classList.contains("arranged")) setArranged(false);
  else arrange();
});

menuButton.addEventListener("click", () => setMenu(!isOpen(menu)));
find("[data-menu-arrange]").addEventListener("click", arrange);
menuShelf.addEventListener("click", () => setShelf(!shelf.classList.contains("out")));
brightness.addEventListener("input", updateDisplays);
filter.addEventListener("change", updateDisplays);
strength.addEventListener("input", () => {
  filter.checked = true;
  updateDisplays();
});
resetDisplays();
updateShelf();

for (const file of files.querySelectorAll<HTMLElement>("[data-file]")) makeDraggable(file);
parked.addEventListener("click", (event) => {
  const thumb = (event.target as Element).closest<HTMLElement>("[data-thumb]");
  if (thumb) takeOff([thumb]);
});
clear.addEventListener("click", () => takeOff([...parked.querySelectorAll<HTMLElement>("[data-thumb]:not([hidden])")]));

// While the shelf is on, a file dropped beside it is refused: the browser would open it and leave the page.
document.addEventListener("dragover", (event) => {
  if (!on.has("shelf") || !event.dataTransfer?.types.includes("Files")) return;
  event.preventDefault();
  event.dataTransfer.dropEffect = dropTargetAt(event) ? "copy" : "none";
  showDropTargets(event);
});
document.addEventListener("dragleave", (event) => {
  if (!event.relatedTarget) showDropTargets(null);
});
document.addEventListener("drop", (event) => {
  if (!on.has("shelf") || !event.dataTransfer?.files.length) return;
  event.preventDefault();
  const taken = dropTargetAt(event);
  showDropTargets(null);
  if (taken) parkFiles(event.dataTransfer.files);
});

for (const element of stage.querySelectorAll<HTMLElement>("[data-window]")) {
  element.addEventListener("pointerdown", () => raise(element.dataset["window"] as WindowId));
}

for (const choice of choices()) {
  choice.addEventListener("pointermove", () => choice.focus({ preventScroll: true }));
  choice.addEventListener("click", () => {
    raise(choice.dataset["pick"] as WindowId);
    setSwitcher(false);
    reveal(stage);
  });
}
switcher.addEventListener("keydown", (event) => {
  const step = { ArrowDown: 1, ArrowUp: -1, Tab: event.shiftKey ? -1 : 1 }[event.key];
  if (!step) return;
  event.preventDefault();
  moveChoice(step);
});

document.addEventListener("keydown", (event) => {
  if (event.key !== "Escape") return;
  if (isOpen(switcher)) setSwitcher(false);
  else if (isOpen(menu)) setMenu(false);
});
document.addEventListener("pointerdown", (event) => {
  const target = event.target as Node;
  if (!switcher.contains(target) && !actionOf("switcher").contains(target)) setSwitcher(false);
});
