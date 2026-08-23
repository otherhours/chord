import Foundation

/// Live-reads Vivaldi's macOS keyboard catalog from the app bundle and overlays
/// user remaps from the profile `Preferences` file (`vivaldi.actions` only).
enum VivaldiShortcutCatalogue {
  static let bundleIdentifier = "com.vivaldi.Vivaldi"
  static let snapshotBundleIdentifier = "com.vivaldi.Vivaldi.snapshot"

  /// Curated menubar keep-list (12–20). Labels are explicit; chords come from Vivaldi JSON.
  static let keepCommands: [(command: String, label: String)] = [
    ("COMMAND_NEW_TAB", "New Tab"),
    ("COMMAND_CLOSE_TAB", "Close Tab"),
    ("COMMAND_TAB_REOPEN_RECENTLY_CLOSED", "Reopen Closed Tab"),
    ("COMMAND_NEW_WINDOW", "New Window"),
    ("COMMAND_NEW_PRIVATE_WINDOW", "New Private Window"),
    ("COMMAND_FOCUS_ADDRESSFIELD", "Focus Address Field"),
    ("COMMAND_FOCUS_SEARCHFIELD", "Focus Search Field"),
    ("COMMAND_PAGE_REFRESH", "Reload Page"),
    ("COMMAND_FIND_IN_PAGE", "Find in Page"),
    ("COMMAND_SHOW_QUICK_COMMANDS", "Quick Commands"),
    ("COMMAND_SHOW_HISTORY", "Show History"),
    ("COMMAND_ADD_BOOKMARK", "Add Bookmark"),
    ("COMMAND_SHOW_BOOKMARKS", "Show Bookmarks"),
    ("COMMAND_PAGE_BACK", "Go Back"),
    ("COMMAND_PAGE_FORWARD", "Go Forward"),
    ("COMMAND_SHOW_KEYBOARDSHORTCUTS", "Keyboard Shortcuts Cheat Sheet"),
    ("COMMAND_DEVELOPER_TOOLS", "Developer Tools"),
    ("COMMAND_TOGGLE_PANEL", "Toggle Panel"),
  ]

  static var supportedBundleIdentifiers: Set<String> {
    [bundleIdentifier, snapshotBundleIdentifier]
  }

  static func applies(toBundleIdentifier bundleIdentifier: String?) -> Bool {
    guard let bundleIdentifier else { return false }
    return supportedBundleIdentifiers.contains(bundleIdentifier)
  }

  /// Menubar bindings for the frontmost Vivaldi window. Returns `[]` when Vivaldi
  /// is not frontmost, or when the app/catalog cannot be resolved.
  static func menuBindings(
    forBundleIdentifier bundleIdentifier: String?,
    fileManager: FileManager = .default,
    prefsDefinitionsURL: URL? = nil,
    preferencesURL: URL? = nil
  ) -> [Binding] {
    guard let bundleIdentifier, applies(toBundleIdentifier: bundleIdentifier) else {
      return []
    }

    let definitionsURL =
      prefsDefinitionsURL
      ?? resolvePrefsDefinitionsURL(fileManager: fileManager)
    guard let definitionsURL,
          let defaults = (try? loadDefaultMacActions(from: definitionsURL))
    else {
      return []
    }

    let prefsURL =
      preferencesURL
      ?? resolvePreferencesURL(forBundleIdentifier: bundleIdentifier, fileManager: fileManager)
    let overrides = prefsURL.flatMap { try? loadActionsOverlay(from: $0) } ?? [:]
    let merged = merge(defaults: defaults, overrides: overrides)

    return keepCommands.compactMap { entry in
      guard let spec = merged[entry.command],
            let chord = preferredShortcut(from: spec.shortcuts),
            let keys = VivaldiKeyFormatter.format(chord)
      else {
        return nil
      }
      return Binding(
        label: entry.label,
        keys: keys,
        scope: .app(bundleIdentifier: bundleIdentifier)
      )
    }
  }

  // MARK: - Path resolution

  static func resolvePrefsDefinitionsURL(fileManager: FileManager = .default) -> URL? {
    let candidates = [
      "/Applications/Vivaldi.app/Contents/Frameworks/Vivaldi Framework.framework/Versions/Current/Resources/vivaldi/prefs_definitions.json",
      "/Applications/Vivaldi Snapshot.app/Contents/Frameworks/Vivaldi Framework.framework/Versions/Current/Resources/vivaldi/prefs_definitions.json",
    ]
    return candidates
      .map { URL(fileURLWithPath: $0) }
      .first { fileManager.fileExists(atPath: $0.path) }
  }

  static func resolvePreferencesURL(
    forBundleIdentifier bundleIdentifier: String,
    fileManager: FileManager = .default
  ) -> URL? {
    let supportName =
      bundleIdentifier == snapshotBundleIdentifier ? "Vivaldi Snapshot" : "Vivaldi"
    let userData = fileManager.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/\(supportName)", isDirectory: true)

    let profileDirectoryName = resolveActiveProfileDirectoryName(
      userDataURL: userData,
      fileManager: fileManager
    )
    let preferences = userData
      .appendingPathComponent(profileDirectoryName, isDirectory: true)
      .appendingPathComponent("Preferences")

    guard fileManager.fileExists(atPath: preferences.path) else { return nil }
    return preferences
  }

  /// Chromium `Local State` → `profile.last_used`, else first of `last_active_profiles`, else `Default`.
  static func resolveActiveProfileDirectoryName(
    userDataURL: URL,
    fileManager: FileManager = .default
  ) -> String {
    let localStateURL = userDataURL.appendingPathComponent("Local State")
    guard fileManager.fileExists(atPath: localStateURL.path),
          let data = try? Data(contentsOf: localStateURL),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let profile = root["profile"] as? [String: Any]
    else {
      return "Default"
    }

    if let lastUsed = profile["last_used"] as? String, !lastUsed.isEmpty {
      return lastUsed
    }
    if let active = profile["last_active_profiles"] as? [String], let first = active.first, !first.isEmpty
    {
      return first
    }
    return "Default"
  }

  // MARK: - JSON loading (vivaldi.actions only)

  struct ActionSpec: Hashable {
    var shortcuts: [String]
  }

  static func loadDefaultMacActions(from prefsDefinitionsURL: URL) throws -> [String: ActionSpec] {
    let data = try Data(contentsOf: prefsDefinitionsURL)
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let vivaldi = root["vivaldi"] as? [String: Any],
          let actions = vivaldi["actions"] as? [String: Any]
    else {
      return [:]
    }

    let macList =
      (actions["default_mac"] as? [[String: Any]])
      ?? (actions["default"] as? [[String: Any]])
      ?? []
    guard let table = macList.first else { return [:] }
    return parseActionTable(table)
  }

  /// Reads **only** `vivaldi.actions` from a Chromium Preferences file.
  static func loadActionsOverlay(from preferencesURL: URL) throws -> [String: ActionSpec] {
    let data = try Data(contentsOf: preferencesURL)
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let vivaldi = root["vivaldi"] as? [String: Any],
          let actionsValue = vivaldi["actions"]
    else {
      return [:]
    }

    // Seeded profiles store actions as a one-element array of command maps.
    if let list = actionsValue as? [[String: Any]], let table = list.first {
      return parseActionTable(table)
    }
    if let table = actionsValue as? [String: Any] {
      return parseActionTable(table)
    }
    return [:]
  }

  static func merge(
    defaults: [String: ActionSpec],
    overrides: [String: ActionSpec]
  ) -> [String: ActionSpec] {
    var merged = defaults
    for (command, spec) in overrides {
      merged[command] = spec
    }
    return merged
  }

  static func parseActionTable(_ table: [String: Any]) -> [String: ActionSpec] {
    var result: [String: ActionSpec] = [:]
    for (command, value) in table {
      guard command.hasPrefix("COMMAND_"),
            let dict = value as? [String: Any]
      else {
        continue
      }
      let shortcuts = (dict["shortcuts"] as? [String]) ?? []
      result[command] = ActionSpec(shortcuts: shortcuts)
    }
    return result
  }

  /// Prefer a modifier chord over single-key / unbound entries.
  static func preferredShortcut(from shortcuts: [String]) -> String? {
    let trimmed = shortcuts
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    guard !trimmed.isEmpty else { return nil }
    if let withModifiers = trimmed.first(where: { $0.contains("+") }) {
      return withModifiers
    }
    return trimmed.first
  }
}

enum VivaldiKeyFormatter {
  private static let modifierSymbols: [String: String] = [
    "ctrl": "⌃",
    "control": "⌃",
    "alt": "⌥",
    "option": "⌥",
    "shift": "⇧",
    "meta": "⌘",
    "cmd": "⌘",
    "command": "⌘",
  ]

  /// Display order matching macOS menus / the Firefox-Zen catalogue: ⌃⌥⇧⌘.
  private static let modifierOrder = ["ctrl", "alt", "shift", "meta"]

  private static let keyLabels: [String: String] = [
    "left": "←",
    "right": "→",
    "up": "↑",
    "down": "↓",
    "pageup": "PgUp",
    "pagedown": "PgDn",
    "home": "Home",
    "end": "End",
    "esc": "Esc",
    "escape": "Esc",
    "enter": "Return",
    "return": "Return",
    "tab": "Tab",
    "space": "Space",
    "spacebar": "Space",
    "backspace": "Delete",
    "delete": "Delete",
    "del": "Delete",
    "f1": "F1",
    "f2": "F2",
    "f3": "F3",
    "f4": "F4",
    "f5": "F5",
    "f6": "F6",
    "f7": "F7",
    "f8": "F8",
    "f9": "F9",
    "f10": "F10",
    "f11": "F11",
    "f12": "F12",
  ]

  /// Formats a Vivaldi chord such as `shift+meta+t` into `⇧⌘T`.
  static func format(_ chord: String) -> String? {
    let parts = chord
      .split(separator: "+", omittingEmptySubsequences: false)
      .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
      .filter { !$0.isEmpty }

    guard !parts.isEmpty else { return nil }

    var modifierKinds: [String] = []
    var keyToken: String?

    for part in parts {
      if let kind = modifierKind(for: part) {
        if !modifierKinds.contains(kind) {
          modifierKinds.append(kind)
        }
      } else {
        keyToken = part
      }
    }

    let modifierPart = modifierOrder.compactMap { kind -> String? in
      guard modifierKinds.contains(kind) else { return nil }
      return modifierSymbols[kind]
    }.joined()

    guard let keyToken else {
      return modifierPart.isEmpty ? nil : modifierPart
    }

    let keyPart = keyLabel(for: keyToken)
    if modifierPart.isEmpty {
      return keyPart
    }
    return modifierPart + keyPart
  }

  private static func modifierKind(for token: String) -> String? {
    switch token {
    case "ctrl", "control": return "ctrl"
    case "alt", "option": return "alt"
    case "shift": return "shift"
    case "meta", "cmd", "command": return "meta"
    default: return nil
    }
  }

  private static func keyLabel(for token: String) -> String {
    if let label = keyLabels[token] {
      return label
    }
    if token.count == 1, let character = token.first, character.isLetter {
      return String(character).uppercased()
    }
    if token.count == 1 {
      return token
    }
    if token.hasPrefix("f"), token.dropFirst().allSatisfy(\.isNumber) {
      return token.uppercased()
    }
    return token.capitalized
  }
}
