import AppKit
import CoreGraphics
import Darwin
import Foundation
import HoldpadCore

/// Executes configured `HoldpadAction` items locally on macOS.
@MainActor
final class ActionExecutor {
    static let shared = ActionExecutor()

    private typealias CoreDockSendNotificationFn = @convention(c) (CFString, UnsafeMutableRawPointer?) -> Void
    private typealias SACLockScreenImmediateFn = @convention(c) () -> Void

    private let coreDockNotify: CoreDockSendNotificationFn?
    private let lockScreenImmediate: SACLockScreenImmediateFn?

    private init() {
        var dockFn: CoreDockSendNotificationFn?
        if let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW),
           let sym = dlsym(handle, "CoreDockSendNotification") {
            dockFn = unsafeBitCast(sym, to: CoreDockSendNotificationFn.self)
        }
        self.coreDockNotify = dockFn

        var lockFn: SACLockScreenImmediateFn?
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let sym = dlsym(handle, "SACLockScreenImmediate") {
            lockFn = unsafeBitCast(sym, to: SACLockScreenImmediateFn.self)
        }
        self.lockScreenImmediate = lockFn
    }

    func execute(_ action: HoldpadAction) {
        switch action {
        case .none:
            break

        case .keyboardShortcut(let shortcut):
            postShortcut(shortcut)

        case .openApp(let target):
            openApp(target)

        case .openFile(let path):
            guard !path.isEmpty else { return }
            NSWorkspace.shared.open(URL(fileURLWithPath: path))

        case .openURL(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
            if let url = URL(string: normalized) {
                NSWorkspace.shared.open(url)
            }

        case .media(let media):
            executeMedia(media)

        case .system(let system):
            executeSystem(system)

        case .runShortcut(let name):
            runAppleShortcut(named: name)
        }
    }

    // MARK: - Media

    private func executeMedia(_ media: MediaAction) {
        switch media {
        case .playPause:
            MediaKeySender.send(.playPause)
        case .nextTrack:
            MediaKeySender.send(.nextTrack)
        case .previousTrack:
            MediaKeySender.send(.previousTrack)
        case .volumeUp:
            _ = AudioController.shared.adjustVolume(by: 1.0 / 16.0)
        case .volumeDown:
            _ = AudioController.shared.adjustVolume(by: -1.0 / 16.0)
        case .mute:
            _ = AudioController.shared.toggleMute()
        }
    }

    // MARK: - System

    private func executeSystem(_ system: SystemAction) {
        switch system {
        case .showDesktop:
            if let coreDockNotify {
                coreDockNotify("com.apple.showdesktop.awake" as CFString, nil)
            } else {
                postShortcut(KeyShortcut(keyCode: 103, modifiers: [])) // F11
            }

        case .missionControl:
            if let coreDockNotify {
                coreDockNotify("com.apple.expose.awake" as CFString, nil)
            } else {
                openApp("/System/Applications/Mission Control.app")
            }

        case .appExpose:
            if let coreDockNotify {
                coreDockNotify("com.apple.expose.front.awake" as CFString, nil)
            }

        case .launchpad:
            if let coreDockNotify {
                coreDockNotify("com.apple.launchpad.toggle" as CFString, nil)
            } else {
                openApp("/System/Applications/Launchpad.app")
            }

        case .screenshotInteractive:
            if AccessibilityHelper.isTrusted {
                postShortcut(KeyShortcut(keyCode: 21, modifiers: [.command, .shift], keyDisplay: "4"))
            } else {
                runProcess(path: "/usr/sbin/screencapture", arguments: ["-i", "-c"])
            }

        case .screenshotFullScreen:
            if AccessibilityHelper.isTrusted {
                postShortcut(KeyShortcut(keyCode: 20, modifiers: [.command, .shift], keyDisplay: "3"))
            } else {
                runProcess(path: "/usr/sbin/screencapture", arguments: ["-c"])
            }

        case .spotlight:
            postShortcut(KeyShortcut(keyCode: 49, modifiers: [.command], keyDisplay: "Space"))

        case .lockScreen:
            if let lockScreenImmediate {
                lockScreenImmediate()
            } else {
                postShortcut(KeyShortcut(keyCode: 12, modifiers: [.control, .command], keyDisplay: "Q"))
            }

        case .sleepDisplay:
            runProcess(path: "/usr/bin/pmset", arguments: ["displaysleepnow"])

        case .brightnessUp:
            _ = BrightnessController.shared.adjustBrightness(by: 1.0 / 16.0)

        case .brightnessDown:
            _ = BrightnessController.shared.adjustBrightness(by: -1.0 / 16.0)
        }
    }

    // MARK: - Helpers

    private func openApp(_ target: String) {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if trimmed.hasPrefix("/") {
            let url = URL(fileURLWithPath: trimmed)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return
        }

        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return
        }

        let appCandidates = [
            "/Applications/\(trimmed).app",
            "/System/Applications/\(trimmed).app",
            "/System/Applications/Utilities/\(trimmed).app"
        ]
        for candidate in appCandidates where FileManager.default.fileExists(atPath: candidate) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: candidate),
                configuration: NSWorkspace.OpenConfiguration()
            )
            return
        }
    }

    private func postShortcut(_ shortcut: KeyShortcut) {
        guard let source = CGEventSource(stateID: .privateState) else { return }

        var cgFlags: CGEventFlags = []
        if shortcut.modifiers.contains(.command) { cgFlags.insert(.maskCommand) }
        if shortcut.modifiers.contains(.shift)   { cgFlags.insert(.maskShift) }
        if shortcut.modifiers.contains(.option)  { cgFlags.insert(.maskAlternate) }
        if shortcut.modifiers.contains(.control) { cgFlags.insert(.maskControl) }

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false) else {
            return
        }

        keyDown.flags = cgFlags
        keyUp.flags = cgFlags
        keyDown.setIntegerValueField(.eventSourceUserData, value: EventInterceptor.syntheticEventTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: EventInterceptor.syntheticEventTag)

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private func runAppleShortcut(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runProcess(path: "/usr/bin/shortcuts", arguments: ["run", trimmed])
    }

    private func runProcess(path: String, arguments: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
    }

    /// Lists installed macOS Shortcuts asynchronously for the Settings picker.
    nonisolated static func fetchInstalledShortcuts(completion: @escaping @MainActor @Sendable ([String]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice

            var names: [String] = []
            if (try? process.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if let output = String(data: data, encoding: .utf8) {
                    names = output
                        .split(whereSeparator: \.isNewline)
                        .map { String($0).trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                }
            }
            let result = names
            Task { @MainActor in
                completion(result)
            }
        }
    }
}
