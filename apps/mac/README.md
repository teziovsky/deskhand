# Deskhand: building and testing

What Deskhand is and how to install it: [README](../../README.md). This page is for building it yourself.

## Build

You need Xcode 26 or later, on a Mac with Apple silicon and macOS 26 or later. Run everything here from this directory.

```sh
swift test                     # the tests of DeskhandCore and DeskhandApp
scripts/build-app.sh           # a debug build: build/Deskhand.app
scripts/build-app.sh release   # an optimized one
open build/Deskhand.app
```

The app is signed with your Apple Development certificate if you have one, otherwise ad hoc. macOS ties Accessibility to
the signature, so after an ad-hoc rebuild you have to grant it again. A copy you build does not update itself.
`scripts/release.sh` makes a notarized build for other people and needs a Developer ID certificate.

## Trying a build next to the installed app

A build uses the same identifier, settings and `deskhand://` links as an installed Deskhand, so run one at a time:
quit the installed copy first. To start from a clean slate without touching your settings, give the build another
identifier and its own home folder:

```sh
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.example.deskhand.try" \
  -c "Add :LSEnvironment dict" -c "Add :LSEnvironment:CFFIXED_USER_HOME string $HOME/deskhand-try" \
  build/Deskhand.app/Contents/Info.plist
codesign --force --sign - --entitlements Support/Deskhand.entitlements build/Deskhand.app
```

## Where things are

- `Sources/DeskhandCore`: the logic, without any UI. `Sources/DeskhandApp`: the app.
- `Tests/DeskhandCoreTests` and `Tests/DeskhandTests`: the tests `swift test` runs.
- `Support`: `Info.plist`, entitlements, the icon and the Services menu titles.
- `release-notes/<version>.md`: what changed, shown before an update installs.

<details>
<summary>Files and behaviour</summary>

- `settings.json` can be edited by hand; press **Reload** on the General page afterwards. Values are kept in their valid
  range. An invalid file is set aside as `settings.json.broken-*`.
- `shelf.json` holds what is on the shelf. The shelf keeps references to your files, not copies. Dropped text, images and
  links become files in `Shelf Items/` and are deleted once they leave the shelf.
- `shortcuts.json` is an export of all shortcuts, for your own scripts.
- Pointer speed is ignored while acceleration is off, as in LinearMouse.

</details>
