import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct MenuBarView: View {
    @State private var recordingManager = RecordingManager.shared
    @State private var settings = SettingsStore.shared
    @State private var audioService = SystemAudioService.shared
    @State private var updater = UpdateService.shared
    @State private var footerHover = false
    @State private var showUpToDate = false
    @State private var topHover = false
    @State private var copiedFeedback = false
    @State private var copyCardHover = false
    @State private var updateBannerHover = false
    @State private var showSettings = false
    @State private var copiedHistoryId: UUID?
    @State private var savedHistoryId: UUID?
    @State private var hoveredHistoryId: UUID?
    @State private var expandedHistoryId: UUID?
    @State private var showResetConfirm = false
    @State private var historyPage = 0
    @State private var hoveringRecordings = false
    @State private var showClearConfirm = false
    @State private var fileDropTargeted = false
    @State private var showProfileInfo = false
    /// Which settings card to open expanded (set when jumping straight to one).
    @State private var settingsInitialSection: String? = nil

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.m) {
            if showSettings {
                settingsSection
            } else {
                mainSection
            }
        }
        .padding(DesignTokens.Spacing.m)
        .frame(width: 360)
        .background(DesignTokens.Color.backdrop.ignoresSafeArea())
        .contentShape(Rectangle())
        .focusEffectDisabled()
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: Self.isAudioFile) else { return false }
            recordingManager.transcribeFile(url)
            return true
        } isTargeted: { fileDropTargeted = $0 }
        .overlay {
            if fileDropTargeted {
                // Warm yellow — the same tone the menubar mic uses while processing,
                // so "drop here / recognized" and "transcribing" read as one cue.
                let warmYellow = Color(red: 0.902, green: 0.635, blue: 0.235)
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(warmYellow, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(warmYellow.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        Label {
                            Text("Drop audio to transcribe").font(.body).fontWeight(.medium)
                        } icon: {
                            Image(systemName: "mic.fill").foregroundStyle(warmYellow)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.12), value: fileDropTargeted)
        .animation(.easeInOut(duration: 0.2), value: recordingManager.statusMessage)
    }

    /// Whether a dragged/picked URL is an audio file we can transcribe.
    static func isAudioFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .audio) ?? false
    }

    /// Open a file picker for an audio file and transcribe the chosen one.
    private func pickAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Transcribe"
        panel.message = "Choose an audio file to transcribe"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            recordingManager.transcribeFile(url)
        }
    }

    /// Thin separator between segments of the top-right control group.
    private var segmentDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 1, height: 16)
    }

    // MARK: - Main View

    /// Kept recordings: what a silent loss looks like once it stops being silent.
    @ViewBuilder
    private var recoverySection: some View {
        let entries = recordingManager.recoveryStore.entries
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.badge.exclamationmark")
                    .foregroundStyle(.blue)
                Text(entries.count == 1 ? "1 recording produced no text"
                                        : "\(entries.count) recordings produced no text")
                    .font(.body)
                Spacer()
                Button("Clear") { recordingManager.recoveryStore.deleteAll() }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(entries.prefix(3)) { entry in
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.date, format: .dateTime.day().month().hour().minute())
                            .font(.caption)
                        Text(entry.reason.message)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Try again") { recordingManager.retryRecovered(entry) }
                        .font(.caption)
                        .disabled(recordingManager.isTranscribingFile)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Show in Finder")
                    Button {
                        recordingManager.recoveryStore.delete(entry)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Delete this recording")
                }
            }
            if entries.count > 3 {
                Text("and \(entries.count - 3) more")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(DesignTokens.Spacing.s)
        .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.blue.opacity(0.3), lineWidth: 0.5))
    }

    @ViewBuilder
    private var mainSection: some View {
        // Update banner (only when a newer release is available)
        if updater.updateAvailable, let url = updater.releaseURL {
            Link(destination: url) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.green)
                    Text("Update available" + (updater.latestVersion.map { " — v\($0)" } ?? ""))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.forward.app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .font(.body)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.green.opacity(updateBannerHover ? 0.20 : 0.12), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { updateBannerHover = $0 }
        }

        // Top bar: Shortcut hint (hover → Start/Stop button) + Settings + Quit
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(HotkeyChoice.allCases.filter { settings.hotkeys.contains($0) }.map { $0.label }.joined(separator: " or "))
                        .font(.body)
                        .fontWeight(.medium)
                    Text("Right-click the menubar icon")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .opacity(topHover ? 0 : 1)

                Button {
                    recordingManager.toggle()
                } label: {
                    HStack(spacing: 6) {
                        if recordingManager.isRecording {
                            Image(systemName: "stop.fill")
                        } else {
                            Image(nsImage: SteneoApp.micIdleIcon)
                                .resizable()
                                .renderingMode(.template)
                                .frame(width: 14, height: 14)
                        }
                        Text(recordingManager.isRecording ? "Stop" : "Record")
                    }
                    .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(GroupedButtonStyle())
                .disabled(recordingManager.modelLoadError != nil && !recordingManager.isModelLoaded)
                .opacity(topHover ? 1 : 0)
                .allowsHitTesting(topHover)
            }
            .onHover { topHover = $0 }

            Spacer(minLength: 8)

            // Compact control group: transcribe a file · settings · quit
            HStack(spacing: 0) {
                Button {
                    pickAudioFile()
                } label: {
                    Group {
                        if recordingManager.isTranscribingFile {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "waveform.badge.plus")
                        }
                    }
                    .frame(width: 36, height: 28)
                }
                .buttonStyle(SegmentButtonStyle())
                .disabled(!recordingManager.isModelLoaded || recordingManager.isRecording
                          || recordingManager.isStarting || recordingManager.isTranscribingFile)
                .help("Transcribe an audio file (or drop one here)")
                .accessibilityLabel("Transcribe an audio file")

                segmentDivider

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { showSettings = true }
                } label: {
                    Image(systemName: "gearshape.fill")
                        .frame(width: 36, height: 28)
                }
                .buttonStyle(SegmentButtonStyle())
                .keyboardShortcut(",", modifiers: .command)
                .help("Settings")
                .accessibilityLabel("Settings")

                segmentDivider

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 36, height: 28)
                }
                .buttonStyle(SegmentButtonStyle())
                .keyboardShortcut("q", modifiers: .command)
                .help("Quit Steneo")
                .accessibilityLabel("Quit Steneo")
            }
            .font(.system(size: 14, weight: .medium))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .fixedSize()
        }

        // Which profile the next recording will use, for the app in front. The
        // picker doubles as the assignment UI: pick here and that app keeps it.
        profileRow
            .onAppear { recordingManager.refreshTargetApp() }

        // Model loading progress
        if recordingManager.isModelLoading {
            ProgressView(recordingManager.modelLoadingStep.isEmpty
                ? "Loading model..."
                : recordingManager.modelLoadingStep)
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
        }

        // Error with retry
        if let error = recordingManager.modelLoadError {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Model loading failed")
                        .font(.body)
                        .fontWeight(.medium)
                    Text(error)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button("Retry") {
                    Task { await recordingManager.setup() }
                }
                .font(.body)
                .buttonStyle(BorderedHoverButtonStyle())
                .controlSize(.small)
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.red.opacity(0.3), lineWidth: 0.5))
        }

        // File transcription progress
        if recordingManager.isTranscribingFile {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Transcribing \(recordingManager.fileTranscriptionName ?? "file")…")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
        }

        // Transient status (copied / saved / file errors) — auto-dismissed
        if let status = recordingManager.statusMessage {
            HStack(spacing: 6) {
                Image(systemName: status.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(status.isError ? .red : .green)
                Text(status.text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder((status.isError ? Color.red : Color.green).opacity(0.3), lineWidth: 0.5))
            .transition(.opacity)
        }

        // Recording on a fallback microphone: stays until a start needs none.
        if let notice = recordingManager.microphoneNotice {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "mic.badge.xmark")
                    .foregroundStyle(.orange)
                Text(notice)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.orange.opacity(0.3), lineWidth: 0.5))
        }

        // Recordings that produced no text. They used to vanish without a word;
        // now the audio is here and can be run again.
        if !recordingManager.recoveryStore.entries.isEmpty {
            recoverySection
        }

        // Microphone permission warning
        if recordingManager.needsMicrophone {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Microphone access needed")
                        .font(.body)
                        .fontWeight(.medium)
                    Text("Steneo can't hear you until you allow the microphone.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Grant") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
                .font(.body)
                .controlSize(.small)
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.orange.opacity(0.3), lineWidth: 0.5))
        }

        // Accessibility permission warning
        if recordingManager.needsAccessibility {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Accessibility permission required")
                        .font(.body)
                        .fontWeight(.medium)
                    Text("Steneo needs this to type text into other apps.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Grant") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                .font(.body)
                .controlSize(.small)
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.orange.opacity(0.3), lineWidth: 0.5))
        }

        // Audio level + transcription preview while recording
        if recordingManager.isRecording {
            // Input-level meter
            WaveformView()
                .accessibilityHidden(true)

            if !recordingManager.currentText.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recordingManager.currentText, forType: .string)
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedFeedback = false
                    }
                } label: {
                    HStack(alignment: .top, spacing: 4) {
                        Text(copiedFeedback ? "Copied!" : recordingManager.currentText)
                            .font(.body)
                            .foregroundStyle(copiedFeedback ? .green : .secondary)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !copiedFeedback {
                            Image(systemName: "doc.on.doc")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(DesignTokens.Spacing.s)
                .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(copyCardHover ? 0.07 : 0)))
                .onHover { copyCardHover = $0 }
            }
        }

        // History
        if !recordingManager.historyService.entries.isEmpty {
            Divider()
            historySection
        }

        // Status bar. Hovering anywhere below the separator (incl. the existing
        // gap) reveals the version + GitHub link — no extra spacing added.
        VStack(spacing: DesignTokens.Spacing.m) {
            Divider()

            ZStack {
            // Default status row: one line when status + stats both fit, otherwise
            // two (status on top, stats below). Also home of the install link.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    statusLeading
                    Spacer(minLength: 12)
                    statusTrailing
                }
                VStack(alignment: .center, spacing: 3) {
                    statusLeading
                    statusTrailing
                }
                .frame(maxWidth: .infinity)
            }
            .opacity(showHoverLayer ? 0 : 1)

            // Revealed on hover (only when there is no pending update to install) — centered.
            HStack {
                Spacer()
                Button {
                    Task {
                        await updater.checkNow()
                        if !updater.updateAvailable {
                            showUpToDate = true
                            try? await Task.sleep(for: .seconds(2.5))
                            showUpToDate = false
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        // Glyph sized + spaced exactly like the status dot above.
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 8, height: 8)
                        Text(checkForUpdateLabel)
                    }
                }
                .buttonStyle(LinkHoverButtonStyle())
                .disabled(updater.isChecking)
                Spacer()
            }
            .font(.caption)
            .opacity(showHoverLayer ? 1 : 0)
            .allowsHitTesting(showHoverLayer)
            }
        }
        .contentShape(Rectangle())
        .onHover { footerHover = $0 }
    }

    // MARK: - Output profile for the front app

    @ViewBuilder
    private var profileRow: some View {
        if settings.useAppProfiles,
           let bundleID = recordingManager.targetBundleID,
           let appName = recordingManager.targetAppName {
            HStack(spacing: 6) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // Spelled out on purpose: "Claude · Standard" alone reads like a
                // setting belonging to that app, not like a profile choice for it.
                Text("Profile for \(appName)")
                    .font(.body)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Button {
                    showProfileInfo.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(IconHoverButtonStyle())
                .help("What this is")
                .accessibilityLabel("About output profiles")
                .popover(isPresented: $showProfileInfo, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Output profile")
                            .fontWeight(.medium)
                        Text("A profile sets how your dictation comes out: cleanup, formatting, insertion, prefix and suffix.")
                        Text("Named above is the app in front. Pick a profile and it stays with that app; Standard covers all the rest.")
                        Text("The profile is fixed the moment you press the shortcut.")
                            .foregroundStyle(.secondary)
                        Button("Manage profiles") {
                            showProfileInfo = false
                            settingsInitialSection = "App Profiles"
                            withAnimation(.easeInOut(duration: 0.15)) { showSettings = true }
                        }
                        .buttonStyle(LinkHoverButtonStyle())
                    }
                    .font(.body)
                    .padding(12)
                    .frame(width: 300, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)
                Picker("", selection: Binding(
                    get: { settings.profile(forBundleID: bundleID).name },
                    set: { settings.setProfile(named: $0, forBundleID: bundleID) }
                )) {
                    ForEach(settings.allProfiles) { profile in
                        Text(profile.name).tag(profile.name)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            .help("The output profile Steneo uses when you dictate into \(appName)")
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Output profile for \(appName)")
        }
    }

    // MARK: - Settings View

    @ViewBuilder
    private var settingsSection: some View {
        ZStack {
            Text("Settings")
                .font(.body)
                .fontWeight(.medium)

            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showSettings = false
                    }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(BorderedHoverButtonStyle())
                .controlSize(.regular)

                Spacer()

                Button {
                    showResetConfirm = true
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(BorderedHoverButtonStyle())
                .controlSize(.regular)
                .help("Reset to Defaults")
                .accessibilityLabel("Reset to defaults")
            }
        }

        if showResetConfirm {
            VStack(spacing: DesignTokens.Spacing.s) {
                Text("Reset to Defaults?")
                    .font(.body)
                    .fontWeight(.medium)
                Text(resetSummary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Cancel") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showResetConfirm = false
                        }
                    }
                    .buttonStyle(BorderedHoverButtonStyle())
                    Spacer()
                    Button("Reset") {
                        SettingsStore.shared.resetToDefaults()
                        TextReplacementService.shared.removeAll()
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showResetConfirm = false
                        }
                    }
                    .buttonStyle(BorderedHoverButtonStyle(tint: .red))
                }
                .font(.body)
            }
            .padding(DesignTokens.Spacing.s)
            .background(DesignTokens.Color.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.red.opacity(0.3), lineWidth: 0.5))
        }

        Divider()

        InlineSettingsView(initialSection: settingsInitialSection)
    }

    private var resetSummary: String {
        var items: [String] = []
        let s = SettingsStore.shared
        let r = TextReplacementService.shared

        if s.hotkeys != [.doubleRightOption] { items.append("Shortcuts → Double-press Right ⌥ only") }
        if s.autoStopTimeout != .thirty { items.append("Stop after silence: \(s.autoStopTimeout.label) → 30s") }
        if !s.silenceMediaWhileRecording { items.append("Silence media while recording: off → on") }
        if !s.pauseMediaApps { items.append("Pause Spotify/Apple Music: off → on") }
        if !s.prefixText.isEmpty { items.append("Prefix: \"\(s.prefixText)\" → empty") }
        if !s.suffixText.isEmpty { items.append("Suffix: \"\(s.suffixText)\" → empty") }
        if s.translateTo != .none { items.append("Language: \(s.translateTo.label) → As spoken") }

        let wordCount = r.replacements.count + r.boostWords.count
        if wordCount > 0 { items.append("\(wordCount) word correction\(wordCount == 1 ? "" : "s") will be removed") }

        if items.isEmpty { return "All settings are already at defaults." }
        return "This will reset:\n\n" + items.joined(separator: "\n")
    }

    // MARK: - History

    @ViewBuilder
    private var historySection: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let allEntries = recordingManager.historyService.entries
            let pageSize = settings.historyPageSize
            let totalPages = max(1, (allEntries.count + pageSize - 1) / pageSize)
            let safePage = min(historyPage, totalPages - 1)
            let pageEntries = Array(allEntries.dropFirst(safePage * pageSize).prefix(pageSize))

            VStack(spacing: DesignTokens.Spacing.xs) {
                historyHeader(totalPages: totalPages, safePage: safePage)

                ForEach(pageEntries) { entry in
                    historyRow(entry)
                }
            }
        }
        .onChange(of: recordingManager.historyService.entries.count) {
            historyPage = 0
        }
    }

    @ViewBuilder
    private func historyHeader(totalPages: Int, safePage: Int) -> some View {
        HStack {
            Text("Recordings")
                .font(.body)
                .foregroundStyle(.secondary)
                .fontWeight(.medium)

            Spacer()

            if totalPages > 1 {
                Button {
                    historyPage = max(0, historyPage - 1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(BorderedHoverButtonStyle())
                .controlSize(.regular)
                .disabled(safePage == 0)
                .accessibilityLabel("Previous recordings")

                Text("\(safePage + 1)/\(totalPages)")
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()

                Button {
                    historyPage = min(totalPages - 1, historyPage + 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(BorderedHoverButtonStyle())
                .controlSize(.regular)
                .disabled(safePage >= totalPages - 1)
                .accessibilityLabel("Next recordings")
            }

            Spacer()

            if showClearConfirm {
                Button("Confirm") {
                    recordingManager.historyService.clearHistory()
                    historyPage = 0
                    showClearConfirm = false
                }
                .buttonStyle(BorderedHoverButtonStyle(tint: .red))
                .controlSize(.regular)
            } else {
                Button("Clear") {
                    showClearConfirm = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        showClearConfirm = false
                    }
                }
                .buttonStyle(BorderedHoverButtonStyle())
                .controlSize(.regular)
            }
        }
    }

    @ViewBuilder
    private func historyRow(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let rid = entry.recordingId {
                    Text("#\(rid)")
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                }
                if entry.recordingId != nil, entry.duration != nil {
                    Text("·").foregroundStyle(.quaternary)
                }
                if let duration = entry.duration {
                    Text(formatDuration(duration))
                        .fontWeight(.medium)
                }
                Text("·").foregroundStyle(.quaternary)
                Text(roughTimestamp(entry.timestamp))
                Text("·").foregroundStyle(.quaternary)
                Text("\(entry.text.count) chars")
                if let wpm = entry.wpm {
                    Text("·").foregroundStyle(.quaternary)
                    Text("\(Int(wpm.rounded())) wpm")
                }
            }
            .font(.caption)
            .foregroundStyle(.tertiary)

            Text(entry.text)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(SettingsStore.shared.historyPreviewLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DesignTokens.Spacing.s)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(DesignTokens.Color.card)
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hoveredHistoryId == entry.id ? 0.12 : 0))
            }
        )
        .overlay {
            let isActive = copiedHistoryId == entry.id || savedHistoryId == entry.id
            RoundedRectangle(cornerRadius: 8)
                .fill(.green.opacity(isActive ? 0.15 : 0))
                .overlay {
                    Text(savedHistoryId == entry.id ? "Saved" : "Copied")
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundStyle(.green)
                        .opacity(isActive ? 1 : 0)
                }
                .animation(.easeIn(duration: 0.1), value: isActive)
                .animation(.easeOut(duration: 0.6).delay(0.8), value: !isActive)
                .allowsHitTesting(false)
        }
        .onHover { hovering in hoveredHistoryId = hovering ? entry.id : nil }
        .contentShape(Rectangle())
        .onTapGesture { copyEntry(entry) }
        .help("Click to copy")
        .contextMenu {
            Button {
                TranscriptWindowPresenter.shared.show(
                    title: "Recording #\(entry.formattedId)", text: entry.text)
            } label: {
                Label("Open in Window", systemImage: "macwindow")
            }
            Button {
                copyEntry(entry)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            Button {
                saveEntryAsTxt(entry)
            } label: {
                Label("Save as .txt", systemImage: "square.and.arrow.down")
            }
            Divider()
            Button(role: .destructive) {
                recordingManager.historyService.deleteEntry(entry.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Helpers

    private func saveEntryAsTxt(_ entry: HistoryEntry) {
        let dir = SettingsStore.shared.exportDirectory
        let filename = "Steneo_\(entry.formattedId)_\(formatDurationFilename(entry.duration)).txt"
        let url = URL(fileURLWithPath: dir).appendingPathComponent(filename)

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var content = "Steneo Recording #\(entry.formattedId)\n"
        content += "Date: \(dateFormatter.string(from: entry.timestamp))\n"
        if let duration = entry.duration {
            content += "Duration: \(formatDuration(duration))\n"
        }
        content += "Characters: \(entry.text.count)\n"
        content += "\n---\n\n"
        content += entry.text

        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            savedHistoryId = entry.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if savedHistoryId == entry.id {
                    savedHistoryId = nil
                }
            }
        } catch {
            // Silently fail
        }
    }

    private func formatDurationFilename(_ duration: TimeInterval?) -> String {
        guard let duration else { return "0s" }
        let seconds = Int(duration)
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m\(String(format: "%02d", seconds % 60))s" }
        return "\(seconds / 3600)h\(String(format: "%02d", (seconds % 3600) / 60))m"
    }

    private func copyEntry(_ entry: HistoryEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.text, forType: .string)
        copiedHistoryId = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedHistoryId == entry.id {
                copiedHistoryId = nil
            }
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let seconds = Int(duration)
        if seconds < 60 {
            return "\(seconds)s"
        }
        if seconds < 3600 {
            return "\(seconds / 60):\(String(format: "%02d", seconds % 60))m"
        }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        return "\(h):\(String(format: "%02d", m)):\(String(format: "%02d", seconds % 60))h"
    }

    private func formatCharCount(_ count: Int) -> String {
        if count < 1000 { return "\(count)" }
        return String(format: "%.1fk", Double(count) / 1000)
    }

    private func durationColor(_ duration: TimeInterval) -> Color {
        if duration < 10 { return .blue }
        if duration < 30 { return .green }
        if duration < 60 { return .orange }
        return .purple
    }

    private func roughTimestamp(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 5 { return "\(minutes)m ago" }
        if minutes < 10 { return "5m ago" }
        if minutes < 20 { return "15m ago" }
        if minutes < 40 { return "30m ago" }
        if minutes < 60 { return "45m ago" }
        let hours = minutes / 60
        if hours == 1 { return "1 hour ago" }
        if hours < 5 {
            let halfHours = (minutes + 15) / 30
            let h = halfHours / 2
            if halfHours % 2 == 1 { return "\(h).5 hours ago" }
            return "\(h) hours ago"
        }
        if hours < 24 { return "\(hours) hours ago" }
        let days = hours / 24
        if days == 1 { return "yesterday" }
        return "\(days) days ago"
    }

    /// The hover row (Check for Update) is only revealed when there isn't already
    /// an update to install — otherwise the install link stays put and clickable.
    private var showHoverLayer: Bool {
        footerHover && !updater.updateAvailable
    }

    private var checkForUpdateLabel: String {
        let v = updater.currentVersion
        if updater.isChecking { return "Steneo \(v) - Checking…" }
        if showUpToDate { return "Steneo \(v) - Up to date" }
        if updater.lastCheckFailed { return "Steneo \(v) - Check failed, retry" }
        return "Steneo \(v) - Check for Update"
    }

    /// Left side of the footer status: the install link when an update is pending,
    /// otherwise the status dot + text.
    @ViewBuilder private var statusLeading: some View {
        if updater.updateAvailable, !recordingManager.isRecording, let url = updater.releaseURL {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                Text("Install Steneo Update (\(updater.currentVersion))→(\(updater.latestVersion ?? ""))")
                    .font(.caption)
                    .foregroundStyle(Color.blue)
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Right side of the footer status: lifetime stats (idle, with history only).
    @ViewBuilder private var statusTrailing: some View {
        if !updater.updateAvailable, !recordingManager.isRecording, !recordingManager.isModelLoading {
            let h = recordingManager.historyService
            if h.totalRecordings > 0 {
                let avgWpm = h.averageWPM
                Text("\(StatFormat.totalDuration(h.totalDuration)) · \(formatCharCount(h.totalCharacters)) chars"
                     + (avgWpm > 0 ? " · \(Int(avgWpm.rounded())) wpm avg" : ""))
                    .font(.caption)
                    .foregroundStyle(.quaternary)
            }
        }
    }

    private var statusText: String {
        if recordingManager.isRecording { return "Recording..." }
        if recordingManager.isModelLoading {
            let step = recordingManager.modelLoadingStep
            return step.isEmpty ? "Loading model..." : step
        }
        if recordingManager.modelLoadError != nil { return "Model error" }
        if recordingManager.isModelLoaded {
            if settings.silenceMediaWhileRecording, !audioService.supportsVolumeControl {
                return "Steneo is Ready — can't mute this audio device"
            }
            return "Steneo is Ready"
        }
        return "Initializing..."
    }

    private var statusColor: Color {
        if recordingManager.isRecording { return .red }
        if recordingManager.isModelLoading { return .orange }
        if recordingManager.modelLoadError != nil { return .red }
        if recordingManager.isModelLoaded {
            if settings.silenceMediaWhileRecording, !audioService.supportsVolumeControl { return .orange }
            return .green
        }
        return .secondary
    }
}

// MARK: - Button style

/// Borderless button with a clearly visible hover and press highlight.
/// Number/stat formatting for the footer. Pure + testable.
enum StatFormat {
    /// Lifetime duration, rounded to whole minutes: "17 minutes" / "1 minute"
    /// under an hour; "1,5 hours" / "2 hours" / "1 hour" at or above one hour
    /// (one decimal, German comma, whole values shown without a decimal).
    static func totalDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        if minutes < 60 {
            return "\(minutes) minute\(minutes == 1 ? "" : "s")"
        }
        let hours = (Double(minutes) / 60.0 * 10).rounded() / 10   // one decimal place
        if hours == hours.rounded() {
            let h = Int(hours)
            return "\(h) hour\(h == 1 ? "" : "s")"
        }
        let text = String(format: "%.1f", hours).replacingOccurrences(of: ".", with: ",")
        return "\(text) hours"
    }
}

/// A standalone rounded control that matches the top-right group's container
/// (same fill, hairline border, corner radius and 28pt height) — used for the
/// Record button so the top bar reads as one visual family.
private struct GroupedButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : (hovering ? 0.12 : 0.06)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = isEnabled && $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// One segment of the compact top-right control group. Full-segment hit target,
/// subtle per-segment hover/press fill; the group clips the outer corners.
private struct SegmentButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(Color.primary.opacity(configuration.isPressed ? 0.18 : (hovering ? 0.10 : 0)))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = isEnabled && $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct PopoverButtonStyle: ButtonStyle {
    var prominent = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, prominent ? 14 : 9)
            .padding(.vertical, prominent ? 8 : 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.20 : (hovering ? 0.13 : 0.06)))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Bordered button with a clearly visible hover/press highlight. Looks like the
/// native `.bordered` at rest but reacts on hover. Tint-, controlSize- and
/// enabled-aware, so it drops in wherever `.buttonStyle(.bordered)` was used.
private struct BorderedHoverButtonStyle: ButtonStyle {
    var tint: Color? = nil
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        let base = tint ?? .primary
        let compact = controlSize == .small || controlSize == .mini
        let pressed = configuration.isPressed
        return configuration.label
            .foregroundStyle(tint ?? .primary)
            .padding(.horizontal, compact ? 8 : 11)
            .padding(.vertical, compact ? 3 : 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(base.opacity(pressed ? 0.28 : (hovering ? 0.18 : 0.10)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(base.opacity(hovering ? 0.32 : 0.16), lineWidth: 0.75)
            )
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onHover { hovering = isEnabled && $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Link-style button (accent text) that underlines on hover.
private struct LinkHoverButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.accentColor)
            .underline(hovering)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
            .pointerStyle(.link)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Borderless icon button (e.g. +) with a soft rounded hover fill.
private struct IconHoverButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.20 : (hovering ? 0.13 : 0)))
            )
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onHover { hovering = isEnabled && $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - Settings Card

private struct SettingsCard<Content: View>: View {
    var title: String? = nil
    var isExpanded: Bool = true
    var onToggle: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @State private var blockHover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                // The header is the toggle target. Its own padding makes the hit
                // area fill the whole container when collapsed, and keeps that exact
                // header-band size when expanded — a consistent, easy-to-hit target.
                HStack {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fontWeight(.medium)
                    Spacer()
                    if onToggle != nil {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(DesignTokens.Spacing.s)
                .contentShape(Rectangle())
                .onTapGesture { onToggle?() }
            }
            if isExpanded {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DesignTokens.Spacing.s)
                .padding(.bottom, DesignTokens.Spacing.s)
                .padding(.top, title == nil ? DesignTokens.Spacing.s : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Hovering anywhere over a collapsible category lifts the whole block.
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(DesignTokens.Color.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(blockHover && onToggle != nil ? 0.06 : 0))
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { blockHover = $0 }
        .animation(.easeOut(duration: 0.12), value: blockHover)
    }
}

// MARK: - Inline Settings

private struct InlineSettingsView: View {
    /// Which card to show expanded on open. `nil` keeps the usual General.
    init(initialSection: String? = nil) {
        _expandedSection = State(initialValue: initialSection ?? "General")
    }

    @State private var settings = SettingsStore.shared
    @State private var replacementService = TextReplacementService.shared
    @State private var audioService = SystemAudioService.shared
    @State private var recordingManager = RecordingManager.shared
    @State private var updater = UpdateService.shared
    @State private var newFrom = ""
    @State private var newTo = ""
    @State private var newName = ""
    /// Whether translation can run for the chosen language: checked when it changes.
    @State private var translationReady: Bool?
    @State private var showFnKeyHint = false
    @State private var showShortcutPicker = false
    @State private var expandedSection: String?
    /// Microphones for the picker, read when the Recording card opens.
    @State private var inputDevices: [AudioDevice] = []

    /// One line, and only when it says something the picker does not.
    private var microphoneCaption: String? {
        AudioDeviceResolver.usageCaption(
            chosenName: settings.preferredInputUID.isEmpty ? nil : settings.preferredInputName,
            inUse: recordingManager.microphoneName)
    }

    /// The explanation lives in the tooltip, for whoever wants it.
    private let microphoneHelp = "Automatic records with the microphone that hears you soonest. "
        + "The time next to each one is how long it needs after the shortcut. If you pick one "
        + "yourself, the Mac's own microphone records until yours is ready."

    /// What the closed picker shows: the name alone. The start time belongs in
    /// the open list, where microphones are compared.
    private var chosenMicrophoneLabel: String {
        guard !settings.preferredInputUID.isEmpty else { return "Automatic" }
        return inputDevices.first { $0.uid == settings.preferredInputUID }?.name
            ?? "\(settings.preferredInputName) (not connected)"
    }

    private var microphonePicker: some View {
        Picker("Microphone", selection: Binding(
            get: { settings.preferredInputUID },
            set: { uid in
                settings.preferredInputUID = uid
                settings.preferredInputName = inputDevices.first { $0.uid == uid }?.name ?? ""
                recordingManager.refreshMicrophone()
            }
        )) {
            Text("Automatic").tag("")
            Divider()
            ForEach(inputDevices) { device in
                Text(AudioDeviceResolver.startLabel(
                    name: device.name,
                    milliseconds: settings.inputStartTimes[device.uid],
                    isBluetooth: device.isBluetooth)).tag(device.uid)
            }
            // A chosen device that is unplugged right now stays selectable,
            // so the choice survives until it is back.
            if !settings.preferredInputUID.isEmpty,
               !inputDevices.contains(where: { $0.uid == settings.preferredInputUID }) {
                Text("\(settings.preferredInputName) (not connected)").tag(settings.preferredInputUID)
            }
        } currentValueLabel: {
            Text(chosenMicrophoneLabel)
        }
        .labelsHidden()
    }

    /// One quiet line under a control. Short, or it is not a hint: what needs
    /// a paragraph goes into `detail`, which is the tooltip. `attached` pulls it
    /// up to the control above when the two are siblings in a card.
    private func hint(_ text: String, systemImage: String? = nil, tint: Color? = nil,
                      attached: Bool = false, detail: String? = nil) -> some View {
        let style = tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary)
        let line = HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(style)
        .padding(.top, attached ? -DesignTokens.Spacing.xs : 0)
        return Group {
            if let detail { line.help(detail) } else { line }
        }
    }
    /// Which extra profile the App Profiles card is currently editing.
    @State private var editedProfileName = OutputProfile.shippedExtras[0].name

    private let labelFont = Font.body

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.s) {
            // General
            SettingsCard(title: "General", isExpanded: expandedSection == "General", onToggle: { toggleSection("General") }) {
                Toggle("Launch at Login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.launchAtLogin = $0 }
                ))
                .font(labelFont)
                .onAppear { settings.refreshLaunchAtLoginStatus() }

                Button {
                    showShortcutPicker.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text("Shortcut: " + HotkeyChoice.allCases
                            .filter { settings.hotkeys.contains($0) }
                            .map { $0.label }
                            .joined(separator: " or "))
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .font(labelFont)
                }
                .buttonStyle(BorderedHoverButtonStyle())
                .popover(isPresented: $showShortcutPicker, arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(HotkeyChoice.allCases) { choice in
                            Toggle(choice.label, isOn: Binding(
                                get: { settings.hotkeys.contains(choice) },
                                set: { enabled in
                                    var updated = settings.hotkeys
                                    if enabled {
                                        updated.insert(choice)
                                    } else if updated.count > 1 {
                                        updated.remove(choice)
                                    }
                                    settings.hotkeys = updated
                                    showFnKeyHint = updated.contains(.f5)
                                }
                            ))
                            .toggleStyle(.checkbox)
                        }
                        if showFnKeyHint || settings.hotkeys.contains(.f5) {
                            Divider()
                            Label("Enable standard function keys", systemImage: "info.circle.fill")
                                .foregroundStyle(.blue)
                            Text("System Settings → Keyboard →\n\"Use F1, F2, etc. as standard function keys\"")
                                .foregroundStyle(.secondary)
                            Button("Open Keyboard Settings") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                            }
                            .buttonStyle(LinkHoverButtonStyle())
                        }
                    }
                    .font(labelFont)
                    .padding(12)
                    .frame(minWidth: 220)
                }

                settingsRow("Activation") {
                    Picker("", selection: Binding(
                        get: { settings.activationMode },
                        set: { settings.activationMode = $0 }
                    )) {
                        ForEach(ActivationMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                if settings.activationMode == .hold {
                    hint("Hold to record, release to stop. Best with F5 or a Space combo.", attached: true,
                         detail: "A bare modifier like Right ⌥ can trigger by accident.")
                }

                Divider().opacity(0.5)

                settingsRow("History preview") {
                    Picker("", selection: Binding(
                        get: { settings.historyPreviewLines },
                        set: { settings.historyPreviewLines = $0 }
                    )) {
                        ForEach(1...9, id: \.self) { n in
                            Text("\(n) lines").tag(n)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                settingsRow("Recordings per page") {
                    Picker("", selection: Binding(
                        get: { settings.historyPageSize },
                        set: { settings.historyPageSize = $0 }
                    )) {
                        ForEach([1, 3, 5, 7, 10], id: \.self) { n in
                            Text("\(n)").tag(n)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                settingsRow("History length") {
                    Picker("", selection: Binding(
                        get: { settings.historyLength },
                        set: { newValue in
                            settings.historyLength = newValue
                            HistoryService.shared.enforceLimit()
                        }
                    )) {
                        ForEach(HistoryLength.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                HStack {
                    Text("Export folder")
                        .font(labelFont)
                    Spacer()
                    Button {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.allowsMultipleSelection = false
                        panel.directoryURL = URL(fileURLWithPath: settings.exportDirectory)
                        if panel.runModal() == .OK, let url = panel.url {
                            settings.exportDirectory = url.path
                        }
                    } label: {
                        Text(URL(fileURLWithPath: settings.exportDirectory).lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Image(systemName: "folder")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }

                Divider().opacity(0.5)

                settingsRow("Check for updates") {
                    Picker("", selection: Binding(
                        get: { settings.updateCheckMode },
                        set: { newMode in
                            settings.updateCheckMode = newMode
                            if newMode == .daily { updater.maybeAutoCheck() }
                        }
                    )) {
                        ForEach(UpdateCheckMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }

                hint(settings.updateCheckMode == .daily
                     ? "Once a day: one request to GitHub, nothing sent."
                     : "No network calls unless you press Check Now.", attached: true)

                HStack(spacing: 8) {
                    Button {
                        Task { await updater.checkNow() }
                    } label: {
                        Text(updater.isChecking ? "Checking…" : "Check Now")
                    }
                    .buttonStyle(BorderedHoverButtonStyle())
                    .controlSize(.small)
                    .disabled(updater.isChecking)
                    // What the last check said, next to the button that ran it.
                    if !(updater.updateAvailable && updater.latestVersion != nil && updater.releaseURL != nil) {
                        if updater.lastCheckFailed {
                            hint("Couldn't reach GitHub.", tint: .orange)
                        } else if updater.lastSuccess != nil {
                            hint("Up to date (v\(updater.currentVersion)).")
                        }
                    }
                    Spacer()
                }

                if updater.updateAvailable, let v = updater.latestVersion, let url = updater.releaseURL {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Update available: v\(v)")
                            Link("Download from GitHub", destination: url)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(labelFont)
                }

                Divider().opacity(0.5)

                Button("Show welcome screen again") {
                    OnboardingPresenter.shared.show()
                }
                .buttonStyle(LinkHoverButtonStyle())
                .font(labelFont)
            }

            // Recording
            SettingsCard(title: "Recording", isExpanded: expandedSection == "Recording", onToggle: { toggleSection("Recording") }) {
                // Input: which microphone, and when a recording ends by itself.
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: DesignTokens.Spacing.s) {
                        Text("Microphone")
                            .fixedSize()
                            .layoutPriority(1)
                        // As wide as its content when that fits; otherwise the
                        // name is shortened, never the label next to it.
                        ViewThatFits(in: .horizontal) {
                            microphonePicker.fixedSize()
                            microphonePicker
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(labelFont)
                    .help(microphoneHelp)
                    if let microphoneCaption { hint(microphoneCaption) }
                }
                // On the container, which always exists while the card is open:
                // property reads only, no device is opened by listing them.
                .onAppear {
                    inputDevices = AudioDeviceResolver.inputDevices()
                    recordingManager.refreshMicrophone()
                }
                // Once per microphone, ever: measure how long it takes to start.
                // "Automatic" decides on these numbers. Opens the device for that
                // moment, so not while recording, and never for Bluetooth (it
                // would pull a headset into call mode).
                .task(id: inputDevices.map(\.uid)) {
                    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
                    for device in inputDevices where !device.isBluetooth && settings.inputStartTimes[device.uid] == nil {
                        guard !recordingManager.isRecording, !recordingManager.isStarting else { return }
                        let measured = await Task.detached(priority: .utility) {
                            AudioDeviceResolver.measureStart(of: device)
                        }.value
                        if let measured { settings.inputStartTimes[device.uid] = measured }
                    }
                    recordingManager.refreshMicrophone()
                }

                // Which model listens: information, not a choice. Ultra is more
                // accurate than v3 in every language measured and not slower.
                VStack(alignment: .leading, spacing: 4) {
                    settingsRow("Speech model") {
                        Text(recordingManager.speechModelName.isEmpty ? "Loading…" : recordingManager.speechModelName)
                            .foregroundStyle(.secondary)
                    }
                    .help("Runs on this Mac. 25 languages, including German and English.")
                    if recordingManager.isUpgradingSpeechModel {
                        hint("Downloading a more accurate model in the background. Dictation keeps working.",
                             systemImage: "arrow.down.circle", attached: true)
                    }
                }

                settingsRow("Stop after silence") {
                    Picker("", selection: Binding(
                        get: { settings.autoStopTimeout },
                        set: { settings.autoStopTimeout = $0 }
                    )) {
                        ForEach(AutoStopOption.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                Divider().opacity(0.5)

                // Other audio while a recording runs.
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Mute Media Playback while recording", isOn: Binding(
                        get: { settings.silenceMediaWhileRecording },
                        set: { settings.silenceMediaWhileRecording = $0 }
                    ))
                    .font(labelFont)
                    if settings.silenceMediaWhileRecording, !audioService.supportsVolumeControl {
                        hint("This audio device can't be muted by software.",
                             systemImage: "exclamationmark.triangle.fill", tint: .orange)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Pause Spotify & Apple Music", isOn: Binding(
                        get: { settings.pauseMediaApps },
                        set: { settings.pauseMediaApps = $0 }
                    ))
                    .font(labelFont)
                    if settings.pauseMediaApps {
                        if let app = audioService.detectedMediaApp {
                            hint("\(app) pauses while you record.", systemImage: "pause.circle.fill")
                        } else {
                            hint("macOS asks for permission the first time.")
                        }
                    }
                }
            }

            // Text Output
            SettingsCard(title: "Text Output", isExpanded: expandedSection == "Text Output", onToggle: { toggleSection("Text Output") }) {
                settingsRow("Insertion") {
                    Picker("", selection: Binding(
                        get: { settings.insertionMode },
                        set: { settings.insertionMode = $0 }
                    )) {
                        ForEach(InsertionMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                if settings.insertionMode == .direct {
                    hint("Types letter by letter. A busy app can drop characters.", attached: true,
                         detail: "Works in apps that block pasting. Use it only if Clipboard fails you.")
                } else if settings.insertionMode == .clipboard {
                    hint("Clipboard paste. Briefly replaces your clipboard.", attached: true)
                } else {
                    hint("Through the clipboard. Cannot drop characters. Recommended.", attached: true)
                }

                Divider().opacity(0.5)

                Toggle("Voice Commands", isOn: Binding(
                    get: { settings.enableVoiceCommands },
                    set: { settings.enableVoiceCommands = $0 }
                ))
                .font(labelFont)

                if settings.enableVoiceCommands {
                    hint("Say the phrase to insert it, like \"new paragraph\".", attached: true)

                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(VoiceCommandID.allCases) { cmd in
                            Toggle(cmd.label, isOn: Binding(
                                get: { settings.enabledVoiceCommandIDs.contains(cmd.id) },
                                set: { on in
                                    var ids = settings.enabledVoiceCommandIDs
                                    if on { ids.insert(cmd.id) } else { ids.remove(cmd.id) }
                                    settings.enabledVoiceCommandIDs = ids
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .font(labelFont)
                        }
                    }
                    .padding(.leading, 8)
                }

                Toggle("Emoji by Voice", isOn: Binding(
                    get: { settings.enableEmojiCommands },
                    set: { settings.enableEmojiCommands = $0 }
                ))
                .font(labelFont)

                if settings.enableEmojiCommands {
                    hint("Say \"smile emoji\" or \"emoji fire\".", attached: true,
                         detail: "A curated list, matched on your Mac.")
                }

                Divider().opacity(0.5)

                settingsRow("Prefix") {
                    TextField("", text: Binding(
                        get: { settings.prefixText },
                        set: { settings.prefixText = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                }

                settingsRow("Suffix") {
                    TextField("", text: Binding(
                        get: { settings.suffixText },
                        set: { settings.suffixText = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                }

                Divider().opacity(0.5)

                settingsRow("Cleanup") {
                    Picker("", selection: Binding(
                        get: { settings.cleanupMode },
                        set: { settings.cleanupMode = $0 }
                    )) {
                        ForEach(CleanupMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                if settings.cleanupMode == .rules {
                    hint("Drops fillers (um, äh). Never changes your wording.", attached: true,
                         detail: "Instant and on-device. Punctuation and capitalisation come from the speech model.")
                } else if settings.cleanupMode == .ai {
                    hint("Removes fillers and tidies grammar. May rephrase.", attached: true,
                         detail: "Apple's on-device model. Stays on your Mac. For verbatim or mixed-language dictation, prefer Rules.")
                    if !TextCleanupService.shared.usesAppleIntelligence {
                        hint("Apple Intelligence isn't available here, so AI falls back to Rules.", attached: true)
                    }
                }

                settingsRow("Language") {
                    Picker("", selection: Binding(
                        get: { settings.translateTo },
                        set: { settings.translateTo = $0 }
                    )) {
                        ForEach(TranslationTarget.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .task(id: settings.translateTo) {
                    translationReady = settings.translateTo == .none
                        ? nil : await DictationTranslator.shared.isReady(for: settings.translateTo)
                }
                if settings.translateTo != .none {
                    if translationReady == false {
                        hint(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
                             ? "Download German and English in System Settings › General › Language & Region › Translation Languages."
                             : "Translation needs macOS 26.",
                             systemImage: "exclamationmark.triangle.fill", tint: .orange, attached: true)
                    } else {
                        hint(settings.translateTo == .english
                             ? "Spoken German is inserted in English."
                             : "Spoken English is inserted in German.",
                             attached: true,
                             detail: "Translated on this Mac with Apple's translation models, the ones of the Translate app. "
                                + "A question is translated, never answered. Names on your names list stay as they are. "
                                + "Text already in that language is left alone. Short colloquial phrases translate less well.")
                    }
                }

                settingsRow("Format") {
                    Picker("", selection: Binding(
                        get: { settings.formatMode },
                        set: { settings.formatMode = $0 }
                    )) {
                        ForEach(FormatMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                if settings.formatMode == .paragraphs {
                    hint("Paragraphs at topic shifts. Keeps your wording.", attached: true,
                         detail: "Runs on your Mac.")
                } else if settings.formatMode == .bullets {
                    hint("A bullet list. Keeps the meaning, may tighten wording.", attached: true,
                         detail: "Runs on your Mac.")
                }
                if settings.formatMode != .none, !FormattingService.shared.usesAppleIntelligence {
                    hint("Needs Apple Intelligence, which isn't available here. Text stays as it is.", attached: true)
                }
            }

            // App Profiles
            SettingsCard(title: "App Profiles", isExpanded: expandedSection == "App Profiles", onToggle: { toggleSection("App Profiles") }) {
                hint("Settings for single apps. Every other app uses Standard.",
                     detail: "Standard is the Text Output settings above. Assign another profile to an app and Steneo uses it whenever you dictate there.")

                Toggle("Use app profiles", isOn: Binding(
                    get: { settings.useAppProfiles },
                    set: { settings.useAppProfiles = $0 }
                ))
                .font(labelFont)

                if !settings.useAppProfiles {
                    hint("Off: every app uses Standard. Your assignments are kept.", attached: true)
                }

                // Everything below stays visible while switched off, just inert:
                // seeing the assignments is what explains why they aren't acting.
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
                settingsRow("Edit profile") {
                    Picker("", selection: $editedProfileName) {
                        ForEach(settings.extraProfiles) { profile in
                            Text(profile.name).tag(profile.name)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                if let edited = settings.extraProfiles.first(where: { $0.name == editedProfileName }) {
                    settingsRow("Cleanup") {
                        Picker("", selection: profileBinding(edited, \.cleanupMode)) {
                            ForEach(CleanupMode.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    settingsRow("Language") {
                        Picker("", selection: profileBinding(edited, \.translateTo)) {
                            ForEach(TranslationTarget.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    settingsRow("Format") {
                        Picker("", selection: profileBinding(edited, \.formatMode)) {
                            ForEach(FormatMode.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    settingsRow("Insertion") {
                        Picker("", selection: profileBinding(edited, \.insertionMode)) {
                            ForEach(InsertionMode.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    settingsRow("Prefix") {
                        TextField("", text: profileBinding(edited, \.prefixText))
                            .textFieldStyle(.roundedBorder)
                    }
                    settingsRow("Suffix") {
                        TextField("", text: profileBinding(edited, \.suffixText))
                            .textFieldStyle(.roundedBorder)
                    }
                }

                Divider()
                    .padding(.vertical, 2)

                Text("Assigned apps")
                    .font(labelFont)
                    .fontWeight(.medium)

                if settings.appProfiles.isEmpty {
                    hint("None yet.")
                } else {
                    ForEach(assignedApps, id: \.self) { bundleID in
                        HStack(spacing: 6) {
                            Text(appDisplayName(bundleID))
                                .font(labelFont)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Picker("", selection: Binding(
                                get: { settings.appProfiles[bundleID] ?? OutputProfile.standardName },
                                set: { settings.setProfile(named: $0, forBundleID: bundleID) }
                            )) {
                                ForEach(settings.allProfiles) { profile in
                                    Text(profile.name).tag(profile.name)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                            Button {
                                settings.setProfile(named: nil, forBundleID: bundleID)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(IconHoverButtonStyle())
                            .help("Remove — this app goes back to Standard")
                            .accessibilityLabel("Remove assignment for \(appDisplayName(bundleID))")
                        }
                    }
                }

                // The row in the menu can only ever cover the app you're in right
                // now; this covers every other app.
                Menu {
                    ForEach(runningApps, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "?") {
                            if let id = app.bundleIdentifier {
                                settings.setProfile(named: editedProfileName, forBundleID: id)
                            }
                        }
                    }
                    Divider()
                    Button("Choose an app…") { chooseAppAndAssign() }
                } label: {
                    Text("Add app as \(editedProfileName)…")
                }
                .font(labelFont)
                .fixedSize()
                }
                .disabled(!settings.useAppProfiles)
                .opacity(settings.useAppProfiles ? 1 : 0.45)
            }

            // Word Corrections
            SettingsCard(title: "Names & Corrections", isExpanded: expandedSection == "Word Corrections", onToggle: { toggleSection("Word Corrections") }) {
                // Names: Steneo listens for them, however they come out.
                hint("Names to write your way: products, companies, people.",
                     detail: "Steneo listens for these names and writes them as listed, in German and English. "
                        + "A name one letter away from an ordinary word, like Steneo and stereo, can replace that word. "
                        + "Needs a second model: a one-time 98 MB download.")
                HStack(spacing: 4) {
                    TextField("Name", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addName() }
                    Button { addName() } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .disabled(NameList.usable([newName]).isEmpty)
                    .buttonStyle(IconHoverButtonStyle())
                }
                .font(labelFont)
                if !newName.isEmpty, NameList.usable([newName]).isEmpty {
                    hint("A name needs at least \(NameList.minimumLength) letters.", attached: true)
                } else if recordingManager.namesState == .loading {
                    hint("Loading the model that listens for names…", attached: true)
                } else if recordingManager.namesState == .failed {
                    hint("The model for names could not be loaded. Capitals are still corrected.",
                         systemImage: "exclamationmark.triangle.fill", tint: .orange, attached: true)
                }

                Divider().opacity(0.5)

                // Corrections: one fixed spelling for another.
                hint("For words the model keeps mishearing.", detail: "Enter the wrong spelling and its correction. Applied to every transcript.")

                HStack(spacing: 4) {
                    TextField("Wrong", text: $newFrom)
                        .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.tertiary)
                    TextField("Correct", text: $newTo)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addWord() }
                    Button { addWord() } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .disabled(newFrom.isEmpty || newTo.isEmpty)
                    .buttonStyle(IconHoverButtonStyle())
                }
                .font(labelFont)
            }

            // Word list — outside SettingsCard so @Observable triggers correctly
            if expandedSection == "Word Corrections" {
                wordListSection
            }

            HStack {
                Button {
                    if let url = URL(string: "https://github.com/youngpilot/Steneo") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text("Steneo on GitHub →")
                }
                .buttonStyle(LinkHoverButtonStyle())
                Spacer()
                Text("Steneo v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .foregroundStyle(.tertiary)
            }
            .font(.caption)
        }
    }

    private func toggleSection(_ section: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            expandedSection = expandedSection == section ? nil : section
        }
    }

    // MARK: - App profiles

    /// Writes an edited field straight back through the store, so there is no
    /// second copy of a profile that could drift out of sync with what's saved.
    private func profileBinding<V>(
        _ profile: OutputProfile, _ keyPath: WritableKeyPath<OutputProfile, V>
    ) -> Binding<V> {
        Binding(
            get: { profile[keyPath: keyPath] },
            set: {
                var updated = profile
                updated[keyPath: keyPath] = $0
                settings.updateExtraProfile(updated)
            }
        )
    }

    /// Assigned bundle ids, ordered by the name the user sees.
    private var assignedApps: [String] {
        settings.appProfiles.keys.sorted {
            appDisplayName($0).localizedCaseInsensitiveCompare(appDisplayName($1)) == .orderedAscending
        }
    }

    /// Assigns a profile to an app that isn't running, picked from disk. Reads the
    /// bundle id from the chosen bundle rather than guessing it from the name.
    private func chooseAppAndAssign() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Assign"
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier
        else { return }
        settings.setProfile(named: editedProfileName, forBundleID: bundleID)
    }

    /// Open apps with a normal window presence, so the list is the apps someone
    /// would actually dictate into — no daemons, no other menubar items.
    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .sorted {
                ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending
            }
    }

    /// A readable name for a bundle id. Falls back to the id itself when the app
    /// isn't installed any more — better a visible leftover than a blank row.
    private func appDisplayName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
    }

    // MARK: - Reusable row

    private func settingsRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(labelFont)
            Spacer()
            content()
                .font(labelFont)
        }
    }

    // MARK: - Word list

    @ViewBuilder
    private var wordListSection: some View {
        if !replacementService.boostWords.isEmpty || !replacementService.replacements.isEmpty {
            WordPillsView(
                boostWords: replacementService.boostWords.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending },
                replacements: replacementService.replacements.sorted(by: { $0.key < $1.key }),
                onRemoveBoost: { replacementService.removeBoostWord($0); recordingManager.namesChanged() },
                onRemoveReplacement: { replacementService.removeReplacement(from: $0) }
            )
        }
    }

    private func addName() {
        guard let name = NameList.usable([newName]).first else { return }
        replacementService.addBoostWord(name)
        recordingManager.namesChanged()
        newName = ""
    }

    private func addWord() {
        guard !newFrom.isEmpty, !newTo.isEmpty else { return }
        replacementService.addReplacement(from: newFrom, to: newTo)
        newFrom = ""
        newTo = ""
    }
}

// MARK: - Word Pills

private struct WordPillsView: View {
    let boostWords: [String]
    let replacements: [(key: String, value: String)]
    let onRemoveBoost: (String) -> Void
    let onRemoveReplacement: (String) -> Void

    var body: some View {
        let allPills: [(id: String, label: String)] = {
            let b = boostWords.map { (id: "b:\($0)", label: $0) }
            let r = replacements.map { (id: "r:\($0.key)", label: "\($0.key) → \($0.value)") }
            return (b + r).sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
        }()

        WrappingHStack(spacing: 5) {
            ForEach(allPills, id: \.id) { pill in
                WordPill(label: pill.label) {
                    if pill.id.hasPrefix("b:") {
                        onRemoveBoost(String(pill.id.dropFirst(2)))
                    } else {
                        onRemoveReplacement(String(pill.id.dropFirst(2)))
                    }
                }
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.s)
    }
}

private struct WordPill: View {
    let label: String
    let onRemove: () -> Void
    @State private var xHover = false

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .lineLimit(1)
            Button { onRemove() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(xHover ? .primary : .secondary)
                    .frame(width: 18, height: 18)
                    .background(Color.primary.opacity(xHover ? 0.28 : 0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .contentShape(Circle().inset(by: -4))
            .onHover { xHover = $0 }
            .accessibilityLabel("Remove word")
        }
        .font(.body)
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.5), in: Capsule())
    }
}

// MARK: - Wrapping HStack Layout

private struct WrappingHStack: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout CGFloat) -> CGSize {
        cache = proposal.width ?? 300
        let rows = computeRows(maxWidth: cache, subviews: subviews)
        var height: CGFloat = 0
        for (i, row) in rows.enumerated() {
            height += row.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
            if i > 0 { height += spacing }
        }
        return CGSize(width: cache, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout CGFloat) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            let rowHeight = row.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
            var x = bounds.minX
            for subview in row {
                let size = subview.sizeThatFits(.unspecified)
                subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += rowHeight + spacing
        }
    }

    func makeCache(subviews: Subviews) -> CGFloat { 300 }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [[LayoutSubviews.Element]] {
        var rows: [[LayoutSubviews.Element]] = [[]]
        var currentWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentWidth + size.width > maxWidth, !rows[rows.count - 1].isEmpty {
                rows.append([])
                currentWidth = 0
            }
            rows[rows.count - 1].append(subview)
            currentWidth += size.width + spacing
        }
        return rows
    }
}
