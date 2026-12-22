export const moduleIds = ["mouse", "displays", "shelf", "switcher", "layouts"] as const;
export type ModuleId = (typeof moduleIds)[number];

export const pictureIds = ["mountains", "forest", "sea"] as const;
export type PictureId = (typeof pictureIds)[number];

export interface ModuleCopy {
  name: string;
  /** What the module is, when the demo cannot run (no JavaScript). */
  summary: string;
  /** What to try once it is on. `phone` replaces it where there is no notch. */
  hint: string;
  phone: string;
  /** Its button in the Modules window: what it says, and what it says once it has been used. */
  action?: { start: string; back: string };
  first: string;
  second: string;
  keys: string[];
}

/** Every word on the page, once per language. */
export interface Copy {
  lang: "en" | "pl";
  path: "/" | "/pl/";
  title: string;
  description: string;
  nav: { label: string; modules: string; privacy: string; before: string; install: string; menu: string };
  other: { label: string; path: "/" | "/pl/"; lang: "en" | "pl" };
  hero: { title: string; lead: string; download: string; source: string; fine: string };
  notYet: string;
  desk: {
    label: string;
    modules: string;
    intro: string;
    off: string;
    thisPage: string;
    brightness: string;
    filter: string;
    strength: string;
    filterStrength: string;
    arrange: string;
    layout: string;
    showShelf: string;
    hideShelf: string;
    allOff: string;
    shelf: string;
    dropHere: string;
    clearShelf: string;
    removeFromShelf: string;
    arranged: string;
    arrangedDetail: string;
    switcher: string;
    switcherTitle: string;
    switcherHelp: string;
    notes: string;
    notesTitle: string;
    notesItems: string[];
    preview: string;
    terminal: string;
    desktop: string;
  };
  pictures: Record<PictureId, string>;
  modules: Record<ModuleId, ModuleCopy>;
  modulesTitle: string;
  modulesLead: string;
  privacyTitle: string;
  privacyLead: string;
  permissions: { name: string; text: string }[];
  beforeTitle: string;
  facts: { title: string; text: string }[];
  /** Added to the last fact, about updates, when there is a cask. */
  installTitle: string;
  installButton: (version: string) => string;
  installFine: string;
  notarized: string;
  homebrew: { label: string; copy: string; copied: string; step: string };
  steps: string[];
  credits: string;
  licence: string;
}
