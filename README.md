# Deskhand

![Deskhand: a spare hand for your desk. The settings window with all five modules on, and the shelf at the screen's edge](apps/mac/docs/images/hero.webp)

Mouse, displays, a file shelf, a window switcher and window layouts in one macOS menu bar app.

I was running four utilities and using a part of each. Deskhand is the parts I needed, in one place. Every module has
its own switch and everything starts **off**: turn on only what you want. A module that is off stops completely and
keeps its settings.

**Requires** macOS 26 or later and Apple silicon. The interface is in English and Polish. Free, [MIT licensed](LICENSE).
It goes online only to look for a new version, and only if you let it.

[Mouse](#mouse) | [Displays](#displays) | [Shelf](#shelf) | [Window Switcher](#window-switcher) | [Layouts](#layouts) |
[Install](#install) | [Build it yourself](apps/mac/README.md)

> Deskhand started as a personal tool and is tested on one desk. Please report what breaks on yours.

## Modules

### Mouse

![A mouse profile: pointer acceleration off, the wheel reversed and linear, and what holding Option does while scrolling](apps/mac/docs/images/mouse.webp)

- A profile per device: pointer speed, acceleration off, reversed and linear wheel scrolling.
- Pick what holding ⌥ ⇧ ⌃ or ⌘ does in a profile: scroll faster, slower or sideways.
- Three- and four-finger trackpad swipes that run a shell command, press a shortcut or open the window switcher.

### Displays

![The menu with brightness and mode of two displays, next to the brightness overlay](apps/mac/docs/images/displays.webp)

- Hardware brightness for the built-in display and external monitors (DDC/CI), linked or separate.
- Brightness keys that act on the display under the pointer, or on all of them.
- Blue light filter, Apple's display presets, and a filtered list of display modes. A new mode goes back by itself
  unless you confirm it.

### Shelf

![The shelf floating with five files in it, and docked to the screen edge as a list](apps/mac/docs/images/shelf.webp)

- Park files, text, images and links while you drag, and take them out somewhere else.
- Floats or docks to a screen edge; also takes drops on the notch and the menu bar icon.
- Stacks, Quick Look, locks, renaming, and an *Add Selected Files to Shelf* Service for Finder.

### Window Switcher

![Five windows with thumbnails, the second one selected](apps/mac/docs/images/switcher.webp)

- ⌘⇥ for windows instead of apps, ⌘⌥⇥ with thumbnails, ⌘\` for the windows of one app.
- Search, close, minimize and quit from the list. Change the shortcuts and rules, or exclude apps.

### Layouts

![Three windows put back in their places, with the Arranged Work overlay](apps/mac/docs/images/layouts.webp)

- Arrange your windows by hand, capture them, and put them back with one shortcut.
- A separate arrangement for each set of displays.

## Install

<!-- unreleased -->
Deskhand is not released yet. Until it is, [build it yourself](apps/mac/README.md).

<!-- released
1. Download the latest `Deskhand-*.zip` from [Releases](https://github.com/teziovsky/deskhand/releases), unzip it and move the app to Applications,
   or use [Homebrew](https://brew.sh): `brew install --cask teziovsky/tap/deskhand`.
2. Open it. Settings open at **General › Modules**: turn on what you need.
-->

### Updates

On its second launch Deskhand asks whether it may check for updates. If you say yes, it checks once a day and shows a new
version in its menu; nothing installs until you click it. You can also check yourself in **General › Updates**.
A copy you build yourself does not update itself.

### Permissions

| Permission | Used for | When it asks |
|---|---|---|
| **Accessibility** | Scrolling, gestures, brightness keys, switching and arranging windows | When you turn on a module that needs it. The Shelf works without it. |
| **Screen Recording** | Window thumbnails in the switcher | Only if you ask for thumbnails. Without it you see app icons. |

Deskhand collects nothing. It goes online only for updates: it reads the list of versions from
`deskhand.jakubsoboczynski.pl` and downloads a new one from GitHub, without sending anything about you or your Mac.
Until you allow it or click **Check Now**, it makes no network connections. Settings and the shelf stay on your Mac, in
`~/Library/Application Support/Deskhand/` (you can move the settings file, for example to iCloud Drive).

## Good to know

- **It uses private macOS APIs** for display brightness, display modes, pointer settings and ⌘⇥. They are looked up at
  run time. If a macOS update removes one, the feature that needs it stops working and the rest of the app still works.
  This is also why Deskhand cannot be on the Mac App Store.
- **⌘⇥ belongs to Deskhand while the Window Switcher is on.** It goes back to macOS when you turn the module off or quit.
  If the app is force-quit, ⌘⇥ stays off until you open Deskhand again.
- Not every monitor accepts brightness over DDC/CI, and some hubs and adapters block it.
- Turn off similar apps first. If another app controls your mouse or brightness, the two get in each other's way.

## AeroSpace

With [AeroSpace](https://github.com/nikitabobko/AeroSpace) running, the switcher and the layouts use its workspaces.
Let Deskhand know when the workspace changes, in `aerospace.toml`:

```toml
exec-on-workspace-change = ['/bin/bash', '-c', 'open -g deskhand://switcher-refresh']
```

## Build it yourself

How to build, run and test it: [apps/mac/README.md](apps/mac/README.md).

## Credits

- Mouse handling is derived from [LinearMouse](https://github.com/linearmouse/linearmouse) (MIT).
- Brightness over DDC/CI follows the approach of [MonitorControl](https://github.com/MonitorControl/MonitorControl) (MIT).
- Updates are handled by [Sparkle](https://github.com/sparkle-project/Sparkle) (MIT).
- BetterDisplay, Yoink, Dropover, Contexts and Hammerspoon showed how good these tools can be. If you need more than
  Deskhand does, go and get them. Deskhand is not affiliated with any of them and contains none of their code.

Their licences are in [`LICENSES`](apps/mac/LICENSES) and inside the app, in `Contents/Resources/Licenses`.

## License

[MIT](LICENSE)
