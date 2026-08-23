# Browser shortcut catalogues

Chord can show a trimmed set of **native** browser shortcuts under the frontmost app section in the menubar (same row style as Karabiner bindings). Sources differ by browser.

## Firefox / Zen (bundled JSON)

### Source of truth

- Data file: `Sources/Chord/AppShortcuts/firefox-zen-shortcuts.json`
- Loader / validation / menubar derivation: `Sources/Chord/AppShortcuts/BrowserShortcutCatalogue.swift`

Do **not** hard-code shortcut strings in the SwiftUI view. Edit the JSON `keep` flags; the menubar reads only `keep: true` records for the frontmost browser.

### Record schema

Each record includes: `id`, `action`, `category`, `browser`, `keys`, `availability`, `sourceUrl`, `sourceCheckedAt`, `notes`, `keep`, `keepReason`.

- `browser`: `firefox` | `zen` | `both` (only when the same action **and** binding were verified in both)
- `availability`: `default` | `version-dependent` | `conflict` | `unverified`
- Cheat sheet includes only `keep: true` with `availability: default`

### Refreshing after a browser update

1. Note installed versions:
   ```bash
   defaults read /Applications/Firefox.app/Contents/Info.plist CFBundleShortVersionString
   defaults read /Applications/Zen.app/Contents/Info.plist CFBundleShortVersionString
   ```
2. Re-check official sources:
   - Firefox: https://support.mozilla.org/en-US/kb/keyboard-shortcuts-perform-firefox-tasks-quickly
   - Zen: https://docs.zen-browser.app/user-manual/shortcuts
3. Cross-check Zen in-product defaults when docs look cross-platform (`Ctrl` tables often mean accel):
   ```bash
   unzip -p /Applications/Zen.app/Contents/Resources/browser/omni.ja \
     chrome/browser/content/browser/zen-components/ZenKeyboardShortcuts.mjs \
     | less
   ```
4. Update `browsersChecked`, `sourceCheckedAt`, and any changed records in the JSON.
5. Re-apply trimming rules (`keep` / `keepReason`) — target **12–20** retained shortcuts.
6. Run:
   ```bash
   swift test --filter BrowserShortcutCatalogueTests
   ```
7. Manually spot-check retained bindings in both apps; record results in `docs/firefox-zen-shortcuts-manual-verification.md`.

### Packaging note

`scripts/build.sh` copies `firefox-zen-shortcuts.json` into the app Resources so the packaged menubar app can load the catalogue outside SwiftPM’s `Bundle.module`.

---

## Vivaldi (live read)

Vivaldi ships a machine-readable keyboard catalog. Chord **live-reads** it and overlays the user’s remaps — it does not ship a static Vivaldi key table.

### Source of truth

- Defaults: `Vivaldi.app` → `…/Resources/vivaldi/prefs_definitions.json` → `vivaldi.actions.default_mac`
- User remaps (when seeded): `~/Library/Application Support/Vivaldi/<Profile>/Preferences` → `vivaldi.actions` only
- Loader / keep-list / chord formatting: `Sources/Chord/AppShortcuts/VivaldiShortcutCatalogue.swift`
- Bundle IDs: `com.vivaldi.Vivaldi`, `com.vivaldi.Vivaldi.snapshot`

Chord never writes Vivaldi preferences. Remapping stays in **Settings → Keyboard** (or Karabiner).

### Keep-list

`VivaldiShortcutCatalogue.keepCommands` is a curated **12–20** command list with explicit menubar labels. Chords are resolved at runtime from the merged catalog. Edit that list to change what appears; do not hard-code chords in SwiftUI.

Unbound keep entries (empty `shortcuts` after overlay) are omitted. When multiple chords exist for one command, Chord prefers the first modifier chord (e.g. `meta+f` over `.`).

### Seeding `vivaldi.actions`

Fresh profiles often have **no** `vivaldi.actions` key until Settings → Keyboard has been touched and Vivaldi has fully quit. Until then Chord shows defaults from `prefs_definitions.json`, which is still a complete catalog.

### Chord formatting

Vivaldi stores chords like `shift+meta+t`. Chord maps them to macOS menu glyphs (`⇧⌘T`) with order ⌃⌥⇧⌘.

### Tests

```bash
swift test --filter VivaldiShortcutCatalogueTests
```

Fixtures under `Tests/ChordTests/Fixtures/`:

- `vivaldi-prefs-definitions.json` — truncated `default_mac` table
- `vivaldi-preferences-overlay.json` — Preferences slice with `vivaldi.actions` overrides only
