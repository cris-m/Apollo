import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var serviceProvider: ServiceProvider?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let provider = ServiceProvider()
        self.serviceProvider = provider
        NSApp.servicesProvider = provider

        NSUpdateDynamicServices()

        Task { @MainActor in
            await SpeechEngine.shared.preheat()
        }
    }
}

@main
struct ApolloApp: App {
    private var settings = ApolloSettings.shared

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            ApolloPanel()
        } label: {
            Image(systemName: menuIcon(for: settings.state))
                .font(.system(size: 15, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(.bounce, value: settings.state)
                .accessibilityLabel(menuLabel(for: settings.state))
        }
        .menuBarExtraStyle(.window)
    }
}

private func menuIcon(for state: ApolloState) -> String {
    switch state {
    case .idle:      return "theatermasks"
    case .loading:   return "arrow.down.circle"
    case .preparing: return "sparkles"
    case .speaking:  return "theatermasks.fill"
    }
}

private func menuLabel(for state: ApolloState) -> String {
    switch state {
    case .idle:      return "Apollo, ready"
    case .loading:   return "Apollo, loading model"
    case .preparing: return "Apollo, preparing audio"
    case .speaking:  return "Apollo, speaking"
    }
}

enum DesignTokens {
    static let s4: CGFloat = 4
    static let s8: CGFloat = 8
    static let s12: CGFloat = 12
    static let s16: CGFloat = 16
    static let s20: CGFloat = 20

    static let cornerRowHover: CGFloat = 6
    static let cornerControl: CGFloat = 8
    static let cornerListRow: CGFloat = 5

    static let panelWidth: CGFloat = 300
    static let popoverWidth: CGFloat = 280
    static let popoverHeight: CGFloat = 360
}

struct ApolloPanel: View {
    @Bindable private var settings = ApolloSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            actionsSection
            Divider()
            languageSection
            Divider()
            voiceSection
            Divider()
            samplingSection
            Divider()
            footerSection
        }
        .frame(width: DesignTokens.panelWidth)
        .animation(.easeInOut(duration: 0.18), value: settings.state)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: DesignTokens.s12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Apollo")
                    .font(.headline)
                    .foregroundStyle(.primary)
                StatusOrSubtitle(state: settings.state)
            }
            Spacer()
            HeaderStatusChip(state: settings.state)
        }
        .padding(.horizontal, DesignTokens.s16)
        .padding(.vertical, DesignTokens.s12)
        .accessibilityElement(children: .combine)
    }

    private var actionsSection: some View {
        VStack(spacing: 0) {
            ActionRow(
                title: "Speak clipboard",
                icon: "doc.on.clipboard",
                shortcut: "⌘V",
                hint: "Read the text on the system clipboard aloud"
            ) {
                if let text = NSPasteboard.general.string(forType: .string),
                   !text.isEmpty {
                    speak(text)
                }
            }
            ActionRow(
                title: "Speak sample text",
                icon: "text.alignleft",
                shortcut: "⌘T",
                hint: "Speak a short sample phrase"
            ) {
                speak("Hello from Apollo. This is the narrator app reading aloud.")
            }
            ActionRow(
                title: "Stop",
                icon: "stop.circle",
                shortcut: "⌘.",
                tint: .red,
                hint: "Stop the current narration"
            ) {
                Task { @MainActor in SpeechEngine.shared.stop() }
            }
            .disabled(!settings.state.isBusy)
        }
        .padding(.horizontal, DesignTokens.s4)
        .padding(.vertical, DesignTokens.s4)
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.s8) {
            SectionLabel(title: "Language")
            LanguagePicker(selection: $settings.language)
        }
        .padding(.horizontal, DesignTokens.s16)
        .padding(.vertical, DesignTokens.s12)
    }

    private var voiceSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.s8) {
            SectionLabel(title: "Voice Selection")
            QwenSpeakerPicker(
                selection: $settings.qwenSpeaker,
                currentLanguage: settings.language
            )
        }
        .padding(.horizontal, DesignTokens.s16)
        .padding(.vertical, DesignTokens.s12)
    }

    private var samplingSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.s12) {
            SectionLabel(title: "Sampling Parameters")

            ParamSlider(
                name: "Temperature", value: $settings.temperature,
                range: 0.1...1.5, step: 0.05,
                hint: "Higher = more varied speech"
            )
            ParamSlider(
                name: "Top-p", value: $settings.topP,
                range: 0.5...1.0, step: 0.05,
                hint: "Nucleus sampling threshold"
            )
            ParamSlider(
                name: "Repetition", value: $settings.repetitionPenalty,
                range: 1.0...2.0, step: 0.05,
                hint: "Discourage repeating tokens"
            )
        }
        .padding(.horizontal, DesignTokens.s16)
        .padding(.vertical, DesignTokens.s12)
    }

    private var footerSection: some View {
        VStack(spacing: 0) {
            LoginItemToggle()
            ActionRow(
                title: "Reset defaults",
                icon: "arrow.counterclockwise",
                shortcut: nil,
                hint: "Restore all settings to their defaults"
            ) {
                settings.language = "en"
                settings.qwenSpeaker = "Ryan"
                settings.temperature = 0.7
                settings.topP = 0.9
                settings.repetitionPenalty = 1.05
            }
            ActionRow(
                title: "Quit Apollo",
                icon: "power",
                shortcut: "⌘Q",
                hint: "Quit the app"
            ) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(.horizontal, DesignTokens.s4)
        .padding(.vertical, DesignTokens.s4)
    }
}

struct StatusOrSubtitle: View {
    let state: ApolloState

    var body: some View {
        HStack(spacing: 5) {
            if let dot = statusDot {
                Circle()
                    .fill(dot)
                    .frame(width: 5, height: 5)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel(text)
        }
        .animation(.easeInOut(duration: 0.15), value: state)
    }

    private var text: String {
        switch state {
        case .idle:      return "Narrator of the gods"
        case .loading:   return "Loading model…"
        case .preparing: return "Preparing audio…"
        case .speaking:  return "Speaking"
        }
    }
    private var statusDot: Color? {
        switch state {
        case .idle:      return nil
        case .loading:   return .orange
        case .preparing: return .yellow
        case .speaking:  return .green
        }
    }
}

struct HeaderStatusChip: View {
    let state: ApolloState

    var body: some View {
        Image(systemName: chipIcon)
            .font(.system(size: 14, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .symbolEffect(.bounce, value: state)
            .foregroundStyle(iconColor)
            .frame(width: 30, height: 30)
            .background(
                Circle()
                    .fill(.quaternary)
            )
            .help(helpText)
            .accessibilityLabel(helpText)
    }

    private var chipIcon: String {
        switch state {
        case .idle:      return "theatermasks"
        case .loading:   return "arrow.down.circle"
        case .preparing: return "sparkles"
        case .speaking:  return "theatermasks.fill"
        }
    }
    private var iconColor: Color {
        switch state {
        case .idle:      return .secondary
        case .loading:   return .orange
        case .preparing: return .yellow
        case .speaking:  return .green
        }
    }
    private var helpText: String {
        switch state {
        case .idle:      return "Ready"
        case .loading:   return "Loading model…"
        case .preparing: return "Preparing audio…"
        case .speaking:  return "Speaking"
        }
    }
}

struct SectionLabel: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.tertiary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct ActionRow: View {
    let title: String
    let icon: String
    var shortcut: String? = nil
    var tint: Color? = nil
    var hint: String? = nil
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.s12) {
                Image(systemName: icon)
                    .font(.body)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(iconColor)
                    .frame(width: 18)
                Text(title)
                    .font(.body)
                    .foregroundStyle(textColor)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, DesignTokens.s12)
            .padding(.vertical, DesignTokens.s8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerRowHover, style: .continuous)
                    .fill(hovering && isEnabled ? hoverFill : .clear)
            )
            .animation(.easeInOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 && isEnabled }
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
        .accessibilityRemoveTraits(isEnabled ? [] : .isButton)
    }

    private var iconColor: Color {
        if !isEnabled { return Color(nsColor: .tertiaryLabelColor) }
        return tint ?? .secondary
    }

    private var textColor: Color {
        if !isEnabled { return Color(nsColor: .tertiaryLabelColor) }
        return tint ?? .primary
    }

    private var hoverFill: Color {
        if let tint {
            return tint.opacity(0.12)
        }
        return Color.primary.opacity(0.06)
    }
}

struct QwenSpeakerPicker: View {
    @Binding var selection: String
    let currentLanguage: String
    @State private var showing = false

    private var current: QwenSpeaker {
        ApolloSettings.qwenSpeakers.first(where: { $0.id == selection })
            ?? ApolloSettings.qwenSpeakers[0]
    }

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            HStack(spacing: DesignTokens.s12) {
                Image(systemName: "person.wave.2.fill")
                    .font(.caption)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(current.displayName)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text(current.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, DesignTokens.s12)
            .padding(.vertical, DesignTokens.s8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerControl, style: .continuous)
                    .fill(.quaternary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cornerControl, style: .continuous)
                    .strokeBorder(.separator, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Voice")
        .accessibilityValue(current.displayName)
        .accessibilityHint("Choose voice")
        .popover(isPresented: $showing, arrowEdge: .top) {
            QwenSpeakerList(
                selection: $selection,
                currentLanguage: currentLanguage,
                dismiss: { showing = false }
            )
        }
    }
}

struct QwenSpeakerList: View {
    @Binding var selection: String
    let currentLanguage: String
    let dismiss: () -> Void

    private var sortedSpeakers: [QwenSpeaker] {
        let all = ApolloSettings.qwenSpeakers
        let native = all.filter { $0.nativeLanguageId == currentLanguage }
        let others = all.filter { $0.nativeLanguageId != currentLanguage }
        return native + others
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 1) {
                ForEach(sortedSpeakers) { sp in
                    QwenSpeakerRow(
                        speaker: sp,
                        selected: sp.id == selection,
                        isNative: sp.nativeLanguageId == currentLanguage
                    ) {
                        selection = sp.id
                        dismiss()
                    }
                }
            }
            .padding(DesignTokens.s4)
        }
        .frame(width: DesignTokens.popoverWidth, height: DesignTokens.popoverHeight)
        .onExitCommand { dismiss() }
    }
}

struct QwenSpeakerRow: View {
    let speaker: QwenSpeaker
    let selected: Bool
    let isNative: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: DesignTokens.s12) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 12)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(speaker.displayName)
                            .font(.body)
                            .foregroundStyle(.primary)
                        if isNative {
                            Text("native")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(.green.opacity(0.15))
                                )
                                .accessibilityLabel("native language for this speaker")
                        }
                    }
                    Text(speaker.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, DesignTokens.s8)
            .padding(.vertical, DesignTokens.s8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerListRow, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : .clear)
            )
            .animation(.easeInOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(speaker.displayName), \(speaker.description)\(isNative ? ", native" : "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct LanguagePicker: View {
    @Binding var selection: String
    @State private var showing = false

    private var current: Language {
        ApolloSettings.language(for: selection)
    }

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            HStack(spacing: DesignTokens.s12) {
                Text(current.flag)
                    .font(.system(size: 16))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(current.nativeName)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if current.nativeName != current.englishName {
                        Text(current.englishName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, DesignTokens.s12)
            .padding(.vertical, DesignTokens.s8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerControl, style: .continuous)
                    .fill(.quaternary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cornerControl, style: .continuous)
                    .strokeBorder(.separator, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Language")
        .accessibilityValue(current.englishName)
        .accessibilityHint("Choose language")
        .popover(isPresented: $showing, arrowEdge: .top) {
            LanguageList(selection: $selection, dismiss: { showing = false })
        }
    }
}

struct LanguageList: View {
    @Binding var selection: String
    let dismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 1) {
                ForEach(ApolloSettings.supportedLanguages) { lang in
                    LanguageRow(
                        lang: lang,
                        selected: lang.id == selection
                    ) {
                        selection = lang.id
                        ApolloSettings.shared.qwenSpeaker =
                            ApolloSettings.defaultQwenSpeaker(for: lang.id)
                        dismiss()
                    }
                }
            }
            .padding(DesignTokens.s4)
        }
        .frame(width: 240, height: DesignTokens.popoverHeight)
        .onExitCommand { dismiss() }
    }
}

struct LanguageRow: View {
    let lang: Language
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: DesignTokens.s12) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 12)
                Text(lang.flag)
                    .font(.system(size: 15))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(lang.nativeName)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if lang.nativeName != lang.englishName {
                        Text(lang.englishName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, DesignTokens.s8)
            .padding(.vertical, DesignTokens.s8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerListRow, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : .clear)
            )
            .animation(.easeInOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(lang.englishName)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct ParamSlider: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var hint: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name)
                    .font(.callout)
                    .foregroundStyle(.primary)
                Spacer()
                Text(String(format: "%.2f", value))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
                .controlSize(.small)
                .tint(.accentColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue(String(format: "%.2f", value))
        .accessibilityHint(hint ?? "")
    }
}

struct LoginItemToggle: View {
    @State private var enabled = ApolloSettings.shared.launchAtLogin
    @State private var hovering = false

    var body: some View {
        HStack(spacing: DesignTokens.s12) {
            Image(systemName: "sunrise")
                .font(.body)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text("Launch at login")
                .font(.body)
                .foregroundStyle(.primary)
            Spacer()
            Toggle("", isOn: $enabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .onChange(of: enabled) { _, newValue in
                    ApolloSettings.shared.launchAtLogin = newValue
                    enabled = ApolloSettings.shared.launchAtLogin
                }
        }
        .padding(.horizontal, DesignTokens.s12)
        .padding(.vertical, DesignTokens.s8)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.cornerRowHover, style: .continuous)
                .fill(hovering ? Color.primary.opacity(0.06) : .clear)
        )
        .onHover { hovering = $0 }
        .onAppear { enabled = ApolloSettings.shared.launchAtLogin }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Launch at login")
        .accessibilityValue(enabled ? "on" : "off")
        .animation(.easeInOut(duration: 0.12), value: hovering)
    }
}
