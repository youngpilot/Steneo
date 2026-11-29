import XCTest
@testable import Steneo

/// The per-app profile rule. Every fallback here matters: resolving to the wrong
/// profile silently changes what gets typed (verbatim code turned into bullets,
/// a signature appended to a chat message), so the safe direction is always back
/// to Standard — which is whatever the user already configured.
final class OutputProfileTests: XCTestCase {

    private let standard = OutputProfile(
        name: OutputProfile.standardName,
        cleanupMode: .off, insertionMode: .auto)

    private let extras = OutputProfile.shippedExtras

    private func resolve(_ bundleID: String?, _ mapping: [String: String]) -> OutputProfile {
        OutputProfile.resolve(bundleID: bundleID, mapping: mapping, profiles: extras, standard: standard)
    }

    // MARK: - Resolution

    func testMappedAppGetsItsProfile() {
        let p = resolve("com.apple.mail", ["com.apple.mail": "Email"])
        XCTAssertEqual(p.name, "Email")
        XCTAssertEqual(p.cleanupMode, .rules)
    }

    func testUnmappedAppFallsBackToStandard() {
        XCTAssertEqual(resolve("com.apple.Safari", ["com.apple.mail": "Email"]).name, OutputProfile.standardName)
    }

    func testNoAppFallsBackToStandard() {
        XCTAssertEqual(resolve(nil, ["com.apple.mail": "Email"]).name, OutputProfile.standardName)
    }

    func testExplicitStandardMappingResolvesToStandard() {
        XCTAssertEqual(resolve("com.apple.mail", ["com.apple.mail": "Standard"]).name, OutputProfile.standardName)
    }

    func testMappingToAMissingProfileFallsBackInsteadOfCrashing() {
        // A profile that no longer exists (renamed, or settings carried over from
        // a build that shipped different profiles).
        XCTAssertEqual(resolve("com.apple.mail", ["com.apple.mail": "Ghost"]).name, OutputProfile.standardName)
    }

    func testStandardCarriesTheUsersOwnSettings() {
        let mine = OutputProfile(
            name: OutputProfile.standardName, cleanupMode: .rules,
            insertionMode: .direct, prefixText: "→ ", suffixText: " ✓")
        let p = OutputProfile.resolve(bundleID: "com.unknown.app", mapping: [:], profiles: extras, standard: mine)
        XCTAssertEqual(p.cleanupMode, .rules)
        XCTAssertEqual(p.insertionMode, .direct)
        XCTAssertEqual(p.prefixText, "→ ")
        XCTAssertEqual(p.suffixText, " ✓")
    }

    // MARK: - The shipped profiles

    func testCodeProfileStaysVerbatim() {
        let code = extras.first { $0.name == "Code" }
        XCTAssertEqual(code?.cleanupMode, .off, "code must never be reworded")
        XCTAssertEqual(code?.insertionMode, .clipboard, "direct typing fights editor autocompletion")
    }

    func testShippedProfileNamesAreUniqueAndNotStandard() {
        let names = extras.map(\.name)
        XCTAssertEqual(Set(names).count, names.count, "names are the identity — duplicates would shadow each other")
        XCTAssertFalse(names.contains(OutputProfile.standardName))
    }

    // MARK: - Persistence

    func testProfileSurvivesAJSONRoundTrip() throws {
        let original = OutputProfile(
            name: "Email", cleanupMode: .rules,
            insertionMode: .clipboard, prefixText: "Hi,\n", suffixText: "\nBest")
        let data = try JSONEncoder().encode([original])
        let decoded = try JSONDecoder().decode([OutputProfile].self, from: data)
        XCTAssertEqual(decoded, [original])
    }

    // MARK: - The store operations behind the settings list

    /// Exercises add → change → remove on the real store, because that is what the
    /// Assigned-apps list drives. The user's own assignments are snapshotted and
    /// put back, so running the suite can't disturb their setup.
    @MainActor
    func testAssignChangeAndRemoveAnApp() {
        let store = SettingsStore.shared
        let saved = store.appProfiles
        defer { store.appProfiles = saved }

        store.appProfiles = [:]
        let app = "com.example.testapp"

        XCTAssertEqual(store.profile(forBundleID: app).name, OutputProfile.standardName)

        store.setProfile(named: "Code", forBundleID: app)
        XCTAssertEqual(store.profile(forBundleID: app).name, "Code")
        XCTAssertEqual(store.profile(forBundleID: app).cleanupMode, .off)

        store.setProfile(named: "Email", forBundleID: app)
        XCTAssertEqual(store.profile(forBundleID: app).name, "Email")
        XCTAssertEqual(store.appProfiles.count, 1, "changing must replace, not add a second entry")

        store.setProfile(named: nil, forBundleID: app)
        XCTAssertEqual(store.profile(forBundleID: app).name, OutputProfile.standardName)
        XCTAssertTrue(store.appProfiles.isEmpty, "removing must drop the entry, not leave a dangling one")
    }

    /// Picking Standard in the list is a removal, not a stored mapping — otherwise
    /// the list would fill up with rows that say the same as no row at all.
    @MainActor
    func testAssigningStandardRemovesTheEntry() {
        let store = SettingsStore.shared
        let saved = store.appProfiles
        defer { store.appProfiles = saved }

        store.appProfiles = ["com.example.testapp": "Chat"]
        store.setProfile(named: OutputProfile.standardName, forBundleID: "com.example.testapp")
        XCTAssertTrue(store.appProfiles.isEmpty)
    }

    @MainActor
    func testEditingAProfileIsVisibleToResolution() {
        let store = SettingsStore.shared
        let savedProfiles = store.extraProfiles
        let savedApps = store.appProfiles
        defer { store.extraProfiles = savedProfiles; store.appProfiles = savedApps }

        store.appProfiles = ["com.example.testapp": "Chat"]
        var chat = store.extraProfiles.first { $0.name == "Chat" }!
        chat.suffixText = " — sent by voice"
        store.updateExtraProfile(chat)

        XCTAssertEqual(store.profile(forBundleID: "com.example.testapp").suffixText, " — sent by voice")
    }

    // MARK: - The master switch

    /// Off must be a pause, not a purge: every app falls back to Standard while the
    /// assignments survive untouched, so switching back restores the setup exactly.
    @MainActor
    func testTurningProfilesOffFallsBackToStandardAndKeepsAssignments() {
        let store = SettingsStore.shared
        let savedApps = store.appProfiles
        let savedFlag = store.useAppProfiles
        defer { store.appProfiles = savedApps; store.useAppProfiles = savedFlag }

        store.appProfiles = ["com.example.testapp": "Code"]
        store.useAppProfiles = true
        XCTAssertEqual(store.profile(forBundleID: "com.example.testapp").name, "Code")

        store.useAppProfiles = false
        XCTAssertEqual(store.profile(forBundleID: "com.example.testapp").name, OutputProfile.standardName)
        XCTAssertEqual(store.appProfiles, ["com.example.testapp": "Code"], "assignments must survive the pause")

        store.useAppProfiles = true
        XCTAssertEqual(store.profile(forBundleID: "com.example.testapp").name, "Code")
    }

    /// While off, Standard must still be the user's own Text Output settings — not
    /// some neutral default that quietly changes how their dictation comes out.
    @MainActor
    func testStandardStillCarriesTheUsersSettingsWhileOff() {
        let store = SettingsStore.shared
        let savedFlag = store.useAppProfiles
        let savedCleanup = store.cleanupMode
        defer { store.useAppProfiles = savedFlag; store.cleanupMode = savedCleanup }

        store.cleanupMode = .rules
        store.useAppProfiles = false
        XCTAssertEqual(store.profile(forBundleID: "com.example.testapp").cleanupMode, .rules)
    }

    // MARK: - Settings from before 1.10

    /// A profile saved with the language-model cleanup and a format must load,
    /// as "remove fillers", and must not take the other profiles down with it:
    /// a throw here would replace the user's whole list with the shipped one.
    func testAProfileWithTheRemovedAICleanupAndFormatStillLoads() throws {
        let json = #"[{"name":"Email","cleanupMode":"ai","formatMode":"paragraphs","insertionMode":"auto","prefixText":"","suffixText":"\nJulian"},{"name":"Code","cleanupMode":"off","formatMode":"none","insertionMode":"clipboard"}]"#
        let decoded = try JSONDecoder().decode([OutputProfile].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.map(\.name), ["Email", "Code"])
        XCTAssertEqual(decoded.first?.cleanupMode, .rules, "they wanted cleanup: they keep the safe part of it")
        XCTAssertEqual(decoded.first?.suffixText, "\nJulian", "everything else of the profile survives")
        XCTAssertEqual(decoded.last?.cleanupMode, .off)
    }

    func testStoredCleanupValuesMap() {
        XCTAssertEqual(CleanupMode(stored: "ai"), .rules)
        XCTAssertEqual(CleanupMode(stored: "rules"), .rules)
        XCTAssertEqual(CleanupMode(stored: "off"), .off)
        XCTAssertEqual(CleanupMode(stored: "something else"), .off, "unknown means leave the text alone")
    }

    func testNoShippedProfileUsesAnythingButFillerRemoval() {
        XCTAssertEqual(Set(extras.map(\.cleanupMode)), [.off, .rules])
    }

    func testDecodingSurvivesAProfileWithoutPrefixOrSuffix() throws {
        // Written by a build before prefix/suffix existed in the profile.
        let json = #"[{"name":"Chat","cleanupMode":"rules","formatMode":"none","insertionMode":"auto"}]"#
        let decoded = try JSONDecoder().decode([OutputProfile].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.first?.name, "Chat")
        XCTAssertEqual(decoded.first?.prefixText, "")
        XCTAssertEqual(decoded.first?.suffixText, "")
    }
}
