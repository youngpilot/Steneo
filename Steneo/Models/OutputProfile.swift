import Foundation

/// A named preset of the text-output settings, so dictation can adapt to where the
/// text is going: verbatim and pasted into an editor, fillers removed in Mail.
///
/// "Standard" is deliberately NOT stored here — it *is* the app's existing Text
/// Output settings (`SettingsStore.cleanupMode` and friends). That keeps the
/// settings screen editing exactly what it always edited, and means there is no
/// migration to get wrong: everyone's current setup simply becomes Standard.
struct OutputProfile: Codable, Hashable, Identifiable {
    var name: String
    var cleanupMode: CleanupMode
    var insertionMode: InsertionMode
    var prefixText: String = ""
    var suffixText: String = ""

    var id: String { name }

    init(
        name: String, cleanupMode: CleanupMode,
        insertionMode: InsertionMode, prefixText: String = "", suffixText: String = ""
    ) {
        self.name = name
        self.cleanupMode = cleanupMode
        self.insertionMode = insertionMode
        self.prefixText = prefixText
        self.suffixText = suffixText
    }

    /// Decoded field by field instead of using the synthesised initialiser: that
    /// one throws on any key it doesn't find, and a throw here means the whole
    /// profile list falls back to the shipped defaults — the user's edits gone,
    /// silently. Adding a field in a later version must not do that.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        // "ai" from before 1.10 becomes "rules" (see `CleanupMode.init(stored:)`); a
        // stored "formatMode" is simply no longer read.
        cleanupMode = try c.decodeIfPresent(CleanupMode.self, forKey: .cleanupMode) ?? .off
        insertionMode = try c.decodeIfPresent(InsertionMode.self, forKey: .insertionMode) ?? .auto
        prefixText = try c.decodeIfPresent(String.self, forKey: .prefixText) ?? ""
        suffixText = try c.decodeIfPresent(String.self, forKey: .suffixText) ?? ""
    }

    /// The profile that mirrors the global Text Output settings.
    static let standardName = "Standard"

    /// The profiles shipped alongside Standard. Code stays verbatim and pastes
    /// atomically (direct typing fights editor autocompletion); the others remove
    /// fillers. Until 1.10 Note and Email also reformatted into paragraphs and
    /// Email ran the on-device language model; both are gone (see `CleanupMode`).
    static let shippedExtras: [OutputProfile] = [
        OutputProfile(name: "Note", cleanupMode: .rules, insertionMode: .auto),
        OutputProfile(name: "Email", cleanupMode: .rules, insertionMode: .auto),
        OutputProfile(name: "Chat", cleanupMode: .rules, insertionMode: .auto),
        OutputProfile(name: "Code", cleanupMode: .off, insertionMode: .clipboard),
    ]

    /// Picks the profile for a target app.
    ///
    /// Pure, so the rule itself is unit-testable: no app, an unmapped app, an
    /// explicit mapping to Standard, or a mapping to a profile that no longer
    /// exists all fall back to Standard. Falling back is always safe — Standard is
    /// whatever the user already configured.
    static func resolve(
        bundleID: String?,
        mapping: [String: String],
        profiles: [OutputProfile],
        standard: OutputProfile
    ) -> OutputProfile {
        guard let bundleID,
              let name = mapping[bundleID],
              name != standardName
        else { return standard }
        return profiles.first { $0.name == name } ?? standard
    }
}
