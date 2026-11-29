import ServiceManagement
import SwiftUI
import Observation
import os

private let launchLoginLogger = Logger(subsystem: "com.youngpilot.Steneo", category: "LaunchAtLogin")

enum AutoStopOption: Int, CaseIterable, Identifiable {
    case ten = 10
    case twenty = 20
    case thirty = 30
    case sixty = 60
    case twoMin = 120
    case fiveMin = 300
    case off = 0

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .ten: "10s"
        case .twenty: "20s"
        case .thirty: "30s"
        case .sixty: "1 min"
        case .twoMin: "2 min"
        case .fiveMin: "5 min"
        case .off: "Off"
        }
    }
}


enum HotkeyChoice: String, CaseIterable, Identifiable {
    case doubleRightOption = "doubleRightOption"
    case doubleRightCmd = "doubleRightCmd"
    case optionSpace = "optionSpace"
    case fnSpace = "fnSpace"
    case f5 = "f5"
    case doubleFn = "doubleFn"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .doubleRightOption: "Double-press Right ⌥"
        case .doubleRightCmd: "Double-press Right ⌘"
        case .optionSpace: "⌥ + Space"
        case .fnSpace: "Fn + Space"
        case .f5: "F5"
        case .doubleFn: "Double-press Fn/🌐"
        }
    }

    var needsFunctionKeyHint: Bool {
        self == .f5
    }
}

enum UpdateCheckMode: String, CaseIterable, Identifiable {
    case manual = "manual"   // no automatic outbound calls
    case daily = "daily"     // one background check per 24h

    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual: "Manual"
        case .daily: "Daily"
        }
    }
}

enum HistoryLength: Int, CaseIterable, Identifiable {
    case none = 0
    case ten = 10
    case twenty = 20
    case fifty = 50
    case hundred = 100
    case unlimited = -1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: "None"
        case .unlimited: "Unlimited"
        default: "\(rawValue)"
        }
    }

    /// Max entries to keep; nil = unlimited.
    var cap: Int? {
        switch self {
        case .none: 0
        case .unlimited: nil
        default: rawValue
        }
    }
}

@Observable
@MainActor
final class SettingsStore {
    static let shared = SettingsStore()

    // Stored properties for @Observable tracking, synced to UserDefaults

    /// Stored mirror of the login-item state. This MUST be a stored property:
    /// `@Observable` only tracks stored properties, so the previous computed
    /// `{ SMAppService.mainApp.status == .enabled }` was invisible to SwiftUI —
    /// toggling it never re-rendered the bound Toggle, so it looked dead even
    /// though registration had succeeded. We update this optimistically and
    /// reconcile with the real status (reverting + logging on failure).
    private(set) var launchAtLoginEnabled: Bool = (SMAppService.mainApp.status == .enabled)

    var launchAtLogin: Bool {
        get { launchAtLoginEnabled }
        set { setLaunchAtLogin(newValue) }
    }

    /// Re-reads the authoritative status (e.g. the user may have toggled the app
    /// off in System Settings › General › Login Items while we weren't running).
    func refreshLaunchAtLoginStatus() {
        let actual = (SMAppService.mainApp.status == .enabled)
        if actual != launchAtLoginEnabled { launchAtLoginEnabled = actual }
    }

    /// Registers/unregisters the main app as a login item, surfacing the real
    /// failure reason instead of swallowing it with `try?`. `SMAppService.mainApp`
    /// requires a Developer ID-signed app in a stable location (e.g. /Applications);
    /// a translocated or unsigned build throws `Operation not permitted`.
    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        let before = service.status
        launchAtLoginEnabled = enabled  // optimistic — UI reflects the click immediately
        do {
            if enabled {
                if before != .enabled { try service.register() }
            } else {
                if before == .enabled { try service.unregister() }
            }
            if enabled && service.status == .requiresApproval {
                // macOS parked it pending user approval — send them to the toggle.
                launchLoginLogger.notice("Launch at login requires approval in System Settings › General › Login Items")
                SMAppService.openSystemSettingsLoginItems()
            }
            launchLoginLogger.info(
                "Launch at login \(enabled ? "enabled" : "disabled", privacy: .public); status \(before.rawValue) -> \(service.status.rawValue)")
        } catch {
            launchAtLoginEnabled = (service.status == .enabled)  // revert to reality
            launchLoginLogger.error(
                "Launch at login \(enabled ? "register" : "unregister", privacy: .public) failed (status \(before.rawValue)): \(error.localizedDescription, privacy: .public)")
        }
    }

    var hotkeys: Set<HotkeyChoice> {
        didSet {
            UserDefaults.standard.set(Array(hotkeys.map { $0.rawValue }), forKey: "hotkeys")
            onHotkeyChanged?(hotkeys)
        }
    }

    /// How the hotkey activates recording: Toggle (tap on/off) or Hold (push-to-talk).
    var activationMode: ActivationMode {
        didSet { UserDefaults.standard.set(activationMode.rawValue, forKey: "activationMode") }
    }

    var politenessMode: Bool {
        didSet {
            UserDefaults.standard.set(politenessMode, forKey: "politenessMode")
            if politenessMode && suffixText.isEmpty {
                suffixText = "Thank you!"
            } else if !politenessMode && suffixText == "Thank you!" {
                suffixText = ""
            }
        }
    }

    var suffixText: String {
        didSet { UserDefaults.standard.set(suffixText, forKey: "suffixText") }
    }

    var prefixText: String {
        didSet { UserDefaults.standard.set(prefixText, forKey: "prefixText") }
    }

    var autoStopTimeout: AutoStopOption {
        didSet { UserDefaults.standard.set(autoStopTimeout.rawValue, forKey: "autoStopTimeout") }
    }

    /// The microphone the user picked, by its stable UID. Empty means
    /// "automatic": follow the system input. The name is kept next to it so a
    /// device that is unplugged right now can still be shown and named.
    var preferredInputUID: String {
        didSet { UserDefaults.standard.set(preferredInputUID, forKey: "preferredInputUID") }
    }
    var preferredInputName: String {
        didSet { UserDefaults.standard.set(preferredInputName, forKey: "preferredInputName") }
    }

    /// How long each microphone takes until it hears, in milliseconds, by UID.
    /// "Automatic" picks the smallest. A measurement, not a preference: it
    /// survives "reset to defaults". Stored under a new key since 1.7: the
    /// numbers under the old one counted the first buffer, not the first sound.
    var inputStartTimes: [String: Double] {
        didSet { UserDefaults.standard.set(inputStartTimes, forKey: "inputHearTimes") }
    }

    /// When recording, mute all system output to silence. On by default.
    var silenceMediaWhileRecording: Bool {
        didSet { UserDefaults.standard.set(silenceMediaWhileRecording, forKey: "silenceMediaWhileRecording") }
    }

    /// When recording, pause Spotify / Apple Music if playing (and resume
    /// after). Independent of muting. On by default.
    var pauseMediaApps: Bool {
        didSet { UserDefaults.standard.set(pauseMediaApps, forKey: "pauseMediaApps") }
    }

    var enableVocabBoosting: Bool {
        didSet { UserDefaults.standard.set(enableVocabBoosting, forKey: "enableVocabBoosting") }
    }

    /// How dictated text is cleaned up after recording: Off / Rules (deterministic
    /// filler removal) / AI (on-device Foundation Models). Default Off. Text never
    /// leaves the Mac in any mode.
    var cleanupMode: CleanupMode {
        didSet { UserDefaults.standard.set(cleanupMode.rawValue, forKey: "cleanupMode") }
    }

    /// How dictated text is structured after cleanup: None / Paragraphs / Bullets.
    /// Default None. Paragraphs/Bullets use the on-device LLM; text never leaves the Mac.
    var formatMode: FormatMode {
        didSet { UserDefaults.standard.set(formatMode.rawValue, forKey: "formatMode") }
    }

    var insertionMode: InsertionMode {
        didSet { UserDefaults.standard.set(insertionMode.rawValue, forKey: "insertionMode") }
    }

    /// The language dictation is inserted in, translated on this Mac. Default: as spoken.
    var translateTo: TranslationTarget {
        didSet { UserDefaults.standard.set(translateTo.rawValue, forKey: "translateTo") }
    }

    var enableVoiceCommands: Bool {
        didSet { UserDefaults.standard.set(enableVoiceCommands, forKey: "enableVoiceCommands") }
    }

    /// Which individual voice commands are active (when `enableVoiceCommands` is on).
    var enabledVoiceCommandIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabledVoiceCommandIDs), forKey: "enabledVoiceCommandIDs") }
    }

    /// "<word> emoji" / "emoji <word>" → a fitting emoji (curated, on-device).
    var enableEmojiCommands: Bool {
        didSet { UserDefaults.standard.set(enableEmojiCommands, forKey: "enableEmojiCommands") }
    }

    var updateCheckMode: UpdateCheckMode {
        didSet { UserDefaults.standard.set(updateCheckMode.rawValue, forKey: "updateCheckMode") }
    }

    var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "hasCompletedOnboarding") }
    }

    var historyPreviewLines: Int {
        didSet { UserDefaults.standard.set(historyPreviewLines, forKey: "historyPreviewLines") }
    }

    /// How many recordings show per page in the menubar history (1…10).
    var historyPageSize: Int {
        didSet { UserDefaults.standard.set(historyPageSize, forKey: "historyPageSize") }
    }

    var historyLength: HistoryLength {
        didSet { UserDefaults.standard.set(historyLength.rawValue, forKey: "historyLength") }
    }

    var exportDirectory: String {
        didSet { UserDefaults.standard.set(exportDirectory, forKey: "exportDirectory") }
    }


    // MARK: - Output profiles

    /// The profiles beyond Standard. Standard is not stored here — it is the
    /// Text Output settings above, so nothing had to be migrated.
    var extraProfiles: [OutputProfile] {
        didSet {
            guard let data = try? JSONEncoder().encode(extraProfiles) else { return }
            UserDefaults.standard.set(data, forKey: "extraProfiles")
        }
    }

    /// Bundle id → profile name. A missing entry means Standard.
    var appProfiles: [String: String] {
        didSet { UserDefaults.standard.set(appProfiles, forKey: "appProfiles") }
    }

    /// Master switch for per-app profiles. Off means every app uses Standard —
    /// the assignments are kept, not deleted, so this is a pause and not a purge
    /// (useful for answering "was it the profile?" without losing the setup).
    var useAppProfiles: Bool {
        didSet { UserDefaults.standard.set(useAppProfiles, forKey: "useAppProfiles") }
    }

    /// The Text Output settings, seen as a profile.
    var standardProfile: OutputProfile {
        OutputProfile(
            name: OutputProfile.standardName,
            cleanupMode: cleanupMode,
            formatMode: formatMode,
            insertionMode: insertionMode,
            prefixText: prefixText,
            suffixText: suffixText,
            translateTo: translateTo)
    }

    var allProfiles: [OutputProfile] { [standardProfile] + extraProfiles }

    /// The profile a recording into `bundleID` should use.
    func profile(forBundleID bundleID: String?) -> OutputProfile {
        guard useAppProfiles else { return standardProfile }
        return OutputProfile.resolve(
            bundleID: bundleID, mapping: appProfiles,
            profiles: extraProfiles, standard: standardProfile)
    }

    /// Assigns a profile to an app. Standard (or nil) removes the mapping, so an
    /// app the user reset never lingers in the list.
    func setProfile(named name: String?, forBundleID bundleID: String) {
        if let name, name != OutputProfile.standardName {
            appProfiles[bundleID] = name
        } else {
            appProfiles.removeValue(forKey: bundleID)
        }
    }

    /// Writes back an edited extra profile (matched by name — names are the id).
    func updateExtraProfile(_ profile: OutputProfile) {
        guard let index = extraProfiles.firstIndex(where: { $0.name == profile.name }) else { return }
        extraProfiles[index] = profile
    }

    var onHotkeyChanged: ((Set<HotkeyChoice>) -> Void)?

    func resetToDefaults() {
        hotkeys = [.doubleRightOption]
        activationMode = .toggle
        politenessMode = false
        prefixText = ""
        suffixText = ""
        autoStopTimeout = .sixty
        preferredInputUID = ""
        preferredInputName = ""
        silenceMediaWhileRecording = true
        pauseMediaApps = true
        enableVocabBoosting = false
        cleanupMode = .off
        formatMode = .none
        insertionMode = .auto
        translateTo = .none
        enableVoiceCommands = false
        enabledVoiceCommandIDs = Set(VoiceCommandID.allCases.map(\.rawValue))
        enableEmojiCommands = false
        updateCheckMode = .manual
        historyPreviewLines = 3
        historyPageSize = 5
        historyLength = .twenty
        exportDirectory = SettingsStore.defaultDownloadsPath
        extraProfiles = OutputProfile.shippedExtras
        appProfiles = [:]
        useAppProfiles = true
    }

    private init() {
        let ud = UserDefaults.standard
        // Migrate from old single "hotkey" key if needed
        if let rawValues = ud.stringArray(forKey: "hotkeys") {
            let parsed = Set(rawValues.compactMap { HotkeyChoice(rawValue: $0) })
            self.hotkeys = parsed.isEmpty ? [.doubleRightOption] : parsed
        } else if let legacy = ud.string(forKey: "hotkey").flatMap({ HotkeyChoice(rawValue: $0) }) {
            self.hotkeys = [legacy]
        } else {
            self.hotkeys = [.doubleRightOption]
        }
        self.activationMode = ActivationMode(rawValue: ud.string(forKey: "activationMode") ?? "") ?? .toggle
        self.politenessMode = ud.bool(forKey: "politenessMode")
        self.suffixText = ud.string(forKey: "suffixText") ?? ""
        self.prefixText = ud.string(forKey: "prefixText") ?? ""
        self.preferredInputUID = ud.string(forKey: "preferredInputUID") ?? ""
        self.preferredInputName = ud.string(forKey: "preferredInputName") ?? ""
        self.inputStartTimes = ud.dictionary(forKey: "inputHearTimes") as? [String: Double] ?? [:]
        self.autoStopTimeout = {
            if ud.object(forKey: "autoStopTimeout") == nil { return .sixty }
            return AutoStopOption(rawValue: ud.integer(forKey: "autoStopTimeout")) ?? .sixty
        }()
        // New key wins; else migrate the old picker (.none → off, otherwise on); else default on.
        if ud.object(forKey: "silenceMediaWhileRecording") != nil {
            self.silenceMediaWhileRecording = ud.bool(forKey: "silenceMediaWhileRecording")
        } else if let legacy = ud.string(forKey: "mediaPlaybackOption") {
            self.silenceMediaWhileRecording = (legacy != "none")
        } else {
            self.silenceMediaWhileRecording = true
        }
        self.pauseMediaApps = ud.object(forKey: "pauseMediaApps") == nil ? true : ud.bool(forKey: "pauseMediaApps")
        self.enableVocabBoosting = ud.object(forKey: "enableVocabBoosting") == nil ? false : ud.bool(forKey: "enableVocabBoosting")
        // Migrate the old boolean toggle: on → Rules (the safe default), off → Off.
        if let raw = ud.string(forKey: "cleanupMode"), let mode = CleanupMode(rawValue: raw) {
            self.cleanupMode = mode
        } else {
            self.cleanupMode = ud.bool(forKey: "cleanupText") ? .rules : .off
        }
        self.formatMode = FormatMode(rawValue: ud.string(forKey: "formatMode") ?? "") ?? .none
        self.insertionMode = InsertionMode(rawValue: ud.string(forKey: "insertionMode") ?? "") ?? .auto
        self.translateTo = TranslationTarget(rawValue: ud.string(forKey: "translateTo") ?? "") ?? .none
        self.enableVoiceCommands = ud.bool(forKey: "enableVoiceCommands")
        self.enabledVoiceCommandIDs = (ud.array(forKey: "enabledVoiceCommandIDs") as? [String]).map(Set.init)
            ?? Set(VoiceCommandID.allCases.map(\.rawValue))
        self.enableEmojiCommands = ud.bool(forKey: "enableEmojiCommands")
        self.updateCheckMode = UpdateCheckMode(rawValue: ud.string(forKey: "updateCheckMode") ?? "") ?? .manual
        self.hasCompletedOnboarding = ud.bool(forKey: "hasCompletedOnboarding")
        self.historyPreviewLines = ud.object(forKey: "historyPreviewLines") == nil ? 3 : ud.integer(forKey: "historyPreviewLines")
        self.historyPageSize = ud.object(forKey: "historyPageSize") == nil ? 5 : ud.integer(forKey: "historyPageSize")
        self.historyLength = ud.object(forKey: "historyLength") == nil ? .twenty : (HistoryLength(rawValue: ud.integer(forKey: "historyLength")) ?? .twenty)
        self.exportDirectory = ud.string(forKey: "exportDirectory") ?? SettingsStore.defaultDownloadsPath
        if let data = ud.data(forKey: "extraProfiles"),
           let decoded = try? JSONDecoder().decode([OutputProfile].self, from: data),
           !decoded.isEmpty {
            self.extraProfiles = decoded
        } else {
            self.extraProfiles = OutputProfile.shippedExtras
        }
        self.appProfiles = (ud.dictionary(forKey: "appProfiles") as? [String: String]) ?? [:]
        self.useAppProfiles = ud.object(forKey: "useAppProfiles") == nil ? true : ud.bool(forKey: "useAppProfiles")
    }

    static let defaultDownloadsPath: String = {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path ?? "~/Downloads"
    }()
}
