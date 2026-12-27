import AppKit
import HoldpadCore
import SwiftUI

/// Interactive control that records a keyboard shortcut combo (key + modifiers).
struct KeyShortcutRecorderView: View {
    @Binding var shortcut: KeyShortcut
    @ViewState private var isRecording = false
    @ViewState private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "Press shortcut…" : shortcut.displayString)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .tint(isRecording ? .orange : .accentColor)

            if isRecording {
                Text("Esc to cancel")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            if event.type == .leftMouseDown {
                DispatchQueue.main.async { stopRecording() }
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 && flags.isEmpty {
                stopRecording()
                return nil
            }
            var mods: KeyModifiers = []
            if flags.contains(.command) { mods.insert(.command) }
            if flags.contains(.shift)   { mods.insert(.shift) }
            if flags.contains(.option)  { mods.insert(.option) }
            if flags.contains(.control) { mods.insert(.control) }

            shortcut = KeyShortcut(keyCode: event.keyCode, modifiers: mods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}

/// Reusable editor for configuring any `HoldpadAction`.
struct ActionEditorView: View {
    @Binding var action: HoldpadAction
    var compact: Bool = false

    @ViewState private var availableShortcuts: [String]? = nil

    private enum ActionCategory: String, CaseIterable, Identifiable {
        case none = "None"
        case keyboardShortcut = "Keyboard Shortcut"
        case openApp = "Open App"
        case openFile = "Open File"
        case openURL = "Open URL"
        case media = "Media Control"
        case system = "System Action"
        case runShortcut = "Run Shortcut"

        var id: String { rawValue }
    }

    private var selectedCategory: ActionCategory {
        switch action {
        case .none: .none
        case .keyboardShortcut: .keyboardShortcut
        case .openApp: .openApp
        case .openFile: .openFile
        case .openURL: .openURL
        case .media: .media
        case .system: .system
        case .runShortcut: .runShortcut
        }
    }

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            Picker("Action", selection: Binding(
                get: { selectedCategory },
                set: { applyCategory($0) }
            )) {
                ForEach(ActionCategory.allCases) { category in
                    Text(category.rawValue).tag(category)
                }
            }
            .labelsHidden()
            .frame(width: compact ? 150 : 180)

            detailView
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch action {
        case .none:
            EmptyView()

        case .keyboardShortcut(let current):
            KeyShortcutRecorderView(
                shortcut: Binding(
                    get: { current },
                    set: { action = .keyboardShortcut($0) }
                )
            )

        case .openApp(let path):
            HStack(spacing: 6) {
                TextField("/System/Applications/Notes.app", text: Binding(
                    get: { path },
                    set: { action = .openApp($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 150, maxWidth: 240)

                Button("Choose…") {
                    if let chosen = chooseFile(allowAppsOnly: true) {
                        action = .openApp(chosen.path)
                    }
                }
            }

        case .openFile(let path):
            HStack(spacing: 6) {
                TextField("/path/to/file", text: Binding(
                    get: { path },
                    set: { action = .openFile($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 150, maxWidth: 240)

                Button("Choose…") {
                    if let chosen = chooseFile(allowAppsOnly: false) {
                        action = .openFile(chosen.path)
                    }
                }
            }

        case .openURL(let urlString):
            TextField("https://example.com", text: Binding(
                get: { urlString },
                set: { action = .openURL($0) }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 160, maxWidth: 260)

        case .media(let media):
            Picker("Media", selection: Binding(
                get: { media },
                set: { action = .media($0) }
            )) {
                ForEach(MediaAction.allCases) { item in
                    Label(item.displayName, systemImage: item.defaultSymbol).tag(item)
                }
            }
            .labelsHidden()
            .frame(width: 170)

        case .system(let system):
            Picker("System", selection: Binding(
                get: { system },
                set: { action = .system($0) }
            )) {
                ForEach(SystemAction.allCases) { item in
                    Label(item.displayName, systemImage: item.defaultSymbol).tag(item)
                }
            }
            .labelsHidden()
            .frame(width: 195)

        case .runShortcut(let name):
            HStack(spacing: 6) {
                if let list = availableShortcuts, !list.isEmpty {
                    Picker("Shortcut", selection: Binding(
                        get: { name },
                        set: { action = .runShortcut($0) }
                    )) {
                        Text("Select Shortcut…").tag("")
                        if !name.isEmpty, !list.contains(name) {
                            Text("\(name) (Custom)").tag(name)
                        }
                        ForEach(list, id: \.self) { shortcutName in
                            Text(shortcutName).tag(shortcutName)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                } else {
                    TextField("Shortcut name", text: Binding(
                        get: { name },
                        set: { action = .runShortcut($0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 150, maxWidth: 220)
                }

                Button {
                    loadShortcuts()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh installed macOS Shortcuts")
            }
            .onAppear {
                if availableShortcuts == nil {
                    loadShortcuts()
                }
            }
        }
    }

    private func applyCategory(_ category: ActionCategory) {
        switch category {
        case .none:
            action = .none
        case .keyboardShortcut:
            if case .keyboardShortcut = action { return }
            action = .keyboardShortcut(KeyShortcut(keyCode: 8, modifiers: [.command], keyDisplay: "C"))
        case .openApp:
            if case .openApp = action { return }
            action = .openApp("/System/Applications/Notes.app")
        case .openFile:
            if case .openFile = action { return }
            action = .openFile("")
        case .openURL:
            if case .openURL = action { return }
            action = .openURL("https://")
        case .media:
            if case .media = action { return }
            action = .media(.playPause)
        case .system:
            if case .system = action { return }
            action = .system(.showDesktop)
        case .runShortcut:
            if case .runShortcut = action { return }
            action = .runShortcut("")
            loadShortcuts()
        }
    }

    private func loadShortcuts() {
        ActionExecutor.fetchInstalledShortcuts { names in
            availableShortcuts = names
        }
    }

    private func chooseFile(allowAppsOnly: Bool) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = !allowAppsOnly
        panel.allowsMultipleSelection = false
        if allowAppsOnly {
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
