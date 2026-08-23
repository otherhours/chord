import XCTest
@testable import Chord

final class VivaldiShortcutCatalogueTests: XCTestCase {
  private var prefsDefinitionsURL: URL!
  private var preferencesOverlayURL: URL!

  override func setUpWithError() throws {
    try super.setUpWithError()
    prefsDefinitionsURL = try XCTUnwrap(
      Bundle.module.url(
        forResource: "vivaldi-prefs-definitions",
        withExtension: "json",
        subdirectory: "Fixtures"
      )
    )
    preferencesOverlayURL = try XCTUnwrap(
      Bundle.module.url(
        forResource: "vivaldi-preferences-overlay",
        withExtension: "json",
        subdirectory: "Fixtures"
      )
    )
  }

  func testKeepListSizeIsWithinMenubarBudget() {
    let count = VivaldiShortcutCatalogue.keepCommands.count
    XCTAssertGreaterThanOrEqual(count, 12)
    XCTAssertLessThanOrEqual(count, 20)
  }

  func testAppliesOnlyToVivaldiBundleIDs() {
    XCTAssertTrue(VivaldiShortcutCatalogue.applies(toBundleIdentifier: "com.vivaldi.Vivaldi"))
    XCTAssertTrue(
      VivaldiShortcutCatalogue.applies(toBundleIdentifier: "com.vivaldi.Vivaldi.snapshot")
    )
    XCTAssertFalse(VivaldiShortcutCatalogue.applies(toBundleIdentifier: "com.apple.Safari"))
    XCTAssertFalse(VivaldiShortcutCatalogue.applies(toBundleIdentifier: "org.mozilla.firefox"))
    XCTAssertFalse(VivaldiShortcutCatalogue.applies(toBundleIdentifier: nil))
  }

  func testMenuBindingsFromDefaultsOnly() throws {
    let bindings = VivaldiShortcutCatalogue.menuBindings(
      forBundleIdentifier: "com.vivaldi.Vivaldi",
      prefsDefinitionsURL: prefsDefinitionsURL,
      preferencesURL: nil
    )

    XCTAssertEqual(bindings.count, VivaldiShortcutCatalogue.keepCommands.count)
    XCTAssertTrue(bindings.contains { $0.label == "New Tab" && $0.keys == "⌘T" })
    XCTAssertTrue(bindings.contains { $0.label == "Quick Commands" && $0.keys == "⌘E" })
    XCTAssertTrue(bindings.contains { $0.label == "Go Back" && $0.keys == "⌘←" })
    XCTAssertTrue(bindings.contains { $0.label == "Show Bookmarks" && $0.keys == "⌃⌘B" })
    XCTAssertTrue(bindings.contains { $0.label == "Developer Tools" && $0.keys == "⌥⌘I" })
    XCTAssertTrue(bindings.contains { $0.label == "Toggle Panel" && $0.keys == "⌥⌘P" })
    XCTAssertFalse(bindings.contains { $0.label == "Create Event" })
    XCTAssertTrue(
      bindings.allSatisfy {
        if case .app(let id) = $0.scope { return id == "com.vivaldi.Vivaldi" }
        return false
      }
    )
  }

  func testPreferencesOverlayOverridesDefaults() throws {
    let bindings = VivaldiShortcutCatalogue.menuBindings(
      forBundleIdentifier: "com.vivaldi.Vivaldi",
      prefsDefinitionsURL: prefsDefinitionsURL,
      preferencesURL: preferencesOverlayURL
    )

    XCTAssertTrue(bindings.contains { $0.label == "New Tab" && $0.keys == "⇧⌘T" })
    XCTAssertTrue(bindings.contains { $0.label == "Find in Page" && $0.keys == "⌃⌘F" })
    // Cleared shortcuts drop the keep entry.
    XCTAssertFalse(bindings.contains { $0.label == "Quick Commands" })
    // Untouched keep commands still come from defaults.
    XCTAssertTrue(bindings.contains { $0.label == "Close Tab" && $0.keys == "⌘W" })
  }

  func testNonVivaldiBundleReturnsEmptyEvenWithPaths() {
    let bindings = VivaldiShortcutCatalogue.menuBindings(
      forBundleIdentifier: "com.apple.Safari",
      prefsDefinitionsURL: prefsDefinitionsURL,
      preferencesURL: preferencesOverlayURL
    )
    XCTAssertTrue(bindings.isEmpty)
  }

  func testLoadDefaultMacActionsParsesCommands() throws {
    let actions = try VivaldiShortcutCatalogue.loadDefaultMacActions(from: prefsDefinitionsURL)
    XCTAssertEqual(actions["COMMAND_NEW_TAB"]?.shortcuts, ["meta+t"])
    XCTAssertEqual(actions["COMMAND_FIND_IN_PAGE"]?.shortcuts, ["meta+f", "."])
    XCTAssertEqual(actions["COMMAND_APPEND_SELECTION_TO_NOTE"]?.shortcuts, [])
  }

  func testLoadActionsOverlayReadsOnlyVivaldiActions() throws {
    let overlay = try VivaldiShortcutCatalogue.loadActionsOverlay(from: preferencesOverlayURL)
    XCTAssertEqual(overlay["COMMAND_NEW_TAB"]?.shortcuts, ["shift+meta+t"])
    XCTAssertEqual(overlay["COMMAND_FIND_IN_PAGE"]?.shortcuts, ["ctrl+meta+f"])
    XCTAssertEqual(overlay["COMMAND_SHOW_QUICK_COMMANDS"]?.shortcuts, [])
    XCTAssertNil(overlay["extensions"])
  }

  func testPreferredShortcutPrefersModifierChords() {
    XCTAssertEqual(
      VivaldiShortcutCatalogue.preferredShortcut(from: ["backspace", "meta+left", "z"]),
      "meta+left"
    )
    XCTAssertEqual(
      VivaldiShortcutCatalogue.preferredShortcut(from: ["meta+f", "."]),
      "meta+f"
    )
    XCTAssertEqual(
      VivaldiShortcutCatalogue.preferredShortcut(from: ["c"]),
      "c"
    )
    XCTAssertNil(VivaldiShortcutCatalogue.preferredShortcut(from: []))
    XCTAssertNil(VivaldiShortcutCatalogue.preferredShortcut(from: ["", "  "]))
  }

  func testKeyFormatterMappings() {
    XCTAssertEqual(VivaldiKeyFormatter.format("meta+t"), "⌘T")
    XCTAssertEqual(VivaldiKeyFormatter.format("shift+meta+t"), "⇧⌘T")
    XCTAssertEqual(VivaldiKeyFormatter.format("alt+meta+i"), "⌥⌘I")
    XCTAssertEqual(VivaldiKeyFormatter.format("ctrl+meta+b"), "⌃⌘B")
    XCTAssertEqual(VivaldiKeyFormatter.format("alt+shift+meta+c"), "⌥⇧⌘C")
    XCTAssertEqual(VivaldiKeyFormatter.format("meta+left"), "⌘←")
    XCTAssertEqual(VivaldiKeyFormatter.format("meta+f1"), "⌘F1")
    XCTAssertEqual(VivaldiKeyFormatter.format("meta+."), "⌘.")
    XCTAssertEqual(VivaldiKeyFormatter.format("c"), "C")
    XCTAssertNil(VivaldiKeyFormatter.format(""))
  }

  func testMergeOverridesReplaceDefaults() {
    let defaults: [String: VivaldiShortcutCatalogue.ActionSpec] = [
      "COMMAND_NEW_TAB": .init(shortcuts: ["meta+t"]),
      "COMMAND_CLOSE_TAB": .init(shortcuts: ["meta+w"]),
    ]
    let overrides: [String: VivaldiShortcutCatalogue.ActionSpec] = [
      "COMMAND_NEW_TAB": .init(shortcuts: ["shift+meta+t"]),
    ]
    let merged = VivaldiShortcutCatalogue.merge(defaults: defaults, overrides: overrides)
    XCTAssertEqual(merged["COMMAND_NEW_TAB"]?.shortcuts, ["shift+meta+t"])
    XCTAssertEqual(merged["COMMAND_CLOSE_TAB"]?.shortcuts, ["meta+w"])
  }

  func testActiveProfileFallsBackToDefault() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    XCTAssertEqual(
      VivaldiShortcutCatalogue.resolveActiveProfileDirectoryName(userDataURL: directory),
      "Default"
    )

    let localState = directory.appendingPathComponent("Local State")
    let payload = """
      {"profile":{"last_used":"Profile 2","last_active_profiles":["Profile 1"]}}
      """
    try Data(payload.utf8).write(to: localState)
    XCTAssertEqual(
      VivaldiShortcutCatalogue.resolveActiveProfileDirectoryName(userDataURL: directory),
      "Profile 2"
    )
  }
}
