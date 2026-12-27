import AppKit
import Combine
import Foundation
import HoldpadCore

/// Central runtime coordinator wiring hardware input, gesture engine, actions, HUD, menu bar, and settings.
@MainActor
final class AppCoordinator: ObservableObject {
    @Published var config: HoldpadConfig {
        didSet {
            guard config != oldValue else { return }
            applyConfigChange()
        }
    }

    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isModifierHeld: Bool = false
    @Published private(set) var connectedDevices: [TrackpadDeviceInfo] = []
    @Published private(set) var frontmostBundleID: String? = nil

    private let configStore: ConfigStore
    private let gestureEngine: GestureEngine
    private let eventInterceptor = EventInterceptor()
    private let hudController = HUDWindowController()

    private var menuBarController: MenuBarController?
    private var settingsController: SettingsWindowController?
    private var frontmostObserver: NSObjectProtocol?
    private var feedbackResetTask: Task<Void, Never>?
    private var lastMediaSkipDirection: MediaSkipDirection?

    var configFileURL: URL {
        configStore.fileURL
    }

    var activeLayoutDisplayName: String {
        let resolved = LayoutResolver.resolve(config: config, bundleIdentifier: frontmostBundleID)
        if resolved.isDisabledForApp {
            return resolved.activeAppName.map { "\($0) (Disabled)" } ?? "Paused"
        }
        return resolved.activeAppName.map { "\($0) Layout" } ?? "Global Layout"
    }

    init(configStore: ConfigStore = ConfigStore()) {
        self.configStore = configStore
        let loaded = configStore.load()
        self.config = loaded
        self.gestureEngine = GestureEngine(config: loaded)
        self.isAccessibilityGranted = AccessibilityHelper.isTrusted
    }

    func start() {
        frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        gestureEngine.activeBundleIdentifier = frontmostBundleID

        menuBarController = MenuBarController(coordinator: self)
        settingsController = SettingsWindowController(coordinator: self)

        installFrontmostAppWatcher()
        wireHardwareAndEvents()
        syncInterceptorConfig()

        MultitouchManager.shared.start()
        eventInterceptor.start()

        if !AccessibilityHelper.isTrusted {
            AccessibilityHelper.requestPermissionPrompt()
        }
        menuBarController?.refresh()
    }

    func stop() {
        feedbackResetTask?.cancel()
        eventInterceptor.stop()
        MultitouchManager.shared.stop()
        if let frontmostObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(frontmostObserver)
            self.frontmostObserver = nil
        }
    }

    // MARK: - User Commands

    func toggleEnabled() {
        config.isEnabled.toggle()
    }

    func openSettings() {
        settingsController?.show()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if LaunchAtLogin.setEnabled(enabled) {
            config.launchAtLogin = enabled
        } else {
            config.launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    func rescanTrackpads() {
        MultitouchManager.shared.rescanDevices()
    }

    func revealConfigInFinder() {
        try? configStore.save(config)
        NSWorkspace.shared.activateFileViewerSelecting([configStore.fileURL])
    }

    func resetToDefaults() {
        config = .default
    }

    // MARK: - Wiring

    private func wireHardwareAndEvents() {
        let interceptor = eventInterceptor
        MultitouchManager.shared.onRawTouchingCountChanged = { count in
            interceptor.updateRawTouchingCount(count)
        }

        MultitouchManager.shared.onDevicesChanged = { [weak self] devices in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.connectedDevices = devices
                self.menuBarController?.refresh()
            }
        }

        MultitouchManager.shared.onFrame = { [weak self] frame in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let events = self.gestureEngine.process(frame: frame)
                self.handleEngineEvents(events)
            }
        }

        eventInterceptor.onModifierStateChanged = { [weak self] held in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isModifierHeld = held
                let events = self.gestureEngine.setModifierHeld(held, timestamp: ProcessInfo.processInfo.systemUptime)
                self.handleEngineEvents(events)
                self.menuBarController?.refresh()
            }
        }

        eventInterceptor.onAccessibilityChanged = { [weak self] granted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isAccessibilityGranted = granted
                if !granted {
                    let events = self.gestureEngine.cancelAll()
                    self.handleEngineEvents(events)
                }
                self.menuBarController?.refresh()
            }
        }
    }

    private func installFrontmostAppWatcher() {
        frontmostObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.frontmostBundleID = bundleID
                self.gestureEngine.activeBundleIdentifier = bundleID
                self.syncInterceptorConfig()
                self.menuBarController?.refresh()
            }
        }
    }

    private func applyConfigChange() {
        gestureEngine.config = config
        syncInterceptorConfig()
        try? configStore.save(config)
        menuBarController?.refresh()
    }

    private func syncInterceptorConfig() {
        let resolved = LayoutResolver.resolve(config: config, bundleIdentifier: frontmostBundleID)
        eventInterceptor.updateConfiguration(
            modifier: config.activationModifier,
            isEnabled: config.isEnabled,
            isDisabledForApp: resolved.isDisabledForApp
        )
    }

    // MARK: - Gesture Engine Event Dispatch

    private func handleEngineEvents(_ events: [GestureEngineEvent]) {
        guard !events.isEmpty else { return }

        let resolved = gestureEngine.resolvedLayout
        let hud = hudController.viewModel

        for event in events {
            switch event {
            case .activated:
                feedbackResetTask?.cancel()
                AudioController.shared.refresh()
                BrightnessController.shared.refresh()
                lastMediaSkipDirection = nil
                hud.topButtons = config.zones.topEdgeEnabled ? resolved.layout.topButtons : []
                hud.highlightedButtonIndex = nil
                hud.isPassthrough = false
                hud.activeControl = .idle
                hud.activeAppLayoutName = resolved.activeAppName
                hud.modifierHint = config.activationModifier.shortSymbol
                if config.showOverlay {
                    hudController.show()
                }

            case .deactivated:
                hud.highlightedButtonIndex = nil
                hud.isPassthrough = false
                if case .feedback = hud.activeControl {
                    hudController.hide(afterDelay: 0.45)
                } else {
                    hud.activeControl = .idle
                    hudController.hide()
                }

            case .passthroughChanged(let passthrough):
                hud.isPassthrough = passthrough
                if passthrough {
                    hud.highlightedButtonIndex = nil
                    hud.activeControl = .idle
                }

            case .topButtonHighlighted(let index):
                hud.highlightedButtonIndex = index
                if index != nil {
                    hud.activeControl = .idle
                }
                hudController.updateLayout()

            case .volumeDelta(let delta):
                let result = AudioController.shared.adjustVolume(by: delta)
                hud.activeControl = .volume(level: result.level, muted: result.muted)
                hudController.updateLayout()

            case .brightnessDelta(let delta):
                let level = BrightnessController.shared.adjustBrightness(by: delta)
                hud.activeControl = .brightness(level: level)
                hudController.updateLayout()

            case .mediaScrubProgress(let progress):
                if abs(progress) < 0.001 && !isModifierHeld {
                    hud.activeControl = .idle
                } else {
                    hud.activeControl = .mediaScrub(progress: progress, lastDirection: lastMediaSkipDirection)
                }
                hudController.updateLayout()

            case .strokeUpdated(let points):
                if points.isEmpty {
                    if case .drawing = hud.activeControl {
                        hud.activeControl = .idle
                    }
                } else {
                    hud.activeControl = .drawing(points: points)
                }
                hudController.updateLayout()

            case .shapeRecognized(let match):
                showFeedback(
                    title: "\(match.binding.name) → \(match.binding.action.summary)",
                    symbol: match.binding.symbol,
                    accent: .green
                )

            case .shapeNotRecognized:
                showFeedback(
                    title: "Shape not recognized",
                    symbol: "questionmark.circle",
                    accent: .orange
                )

            case .triggerAction(let action, let source):
                ActionExecutor.shared.execute(action)
                switch source {
                case .topButton(_, let button):
                    showFeedback(title: button.title, symbol: button.symbol, accent: .blue)
                case .corner(let corner):
                    showFeedback(title: "\(corner.displayName): \(action.summary)", symbol: action.defaultSymbol, accent: .blue)
                case .bottomEdge(let direction):
                    lastMediaSkipDirection = direction
                    hud.activeControl = .mediaScrub(progress: direction == .forward ? 1.0 : -1.0, lastDirection: direction)
                    hudController.updateLayout()
                case .shape:
                    break // Feedback already shown by `.shapeRecognized`
                }

            case .haptic(let tick):
                HapticController.perform(tick, enabled: config.hapticsEnabled)
            }
        }
    }

    private func showFeedback(title: String, symbol: String, accent: HUDViewModel.FeedbackAccent) {
        feedbackResetTask?.cancel()
        hudController.viewModel.activeControl = .feedback(title: title, symbol: symbol, accent: accent)
        hudController.updateLayout()

        feedbackResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            guard let self, !Task.isCancelled else { return }
            if self.isModifierHeld {
                self.hudController.viewModel.activeControl = .idle
                self.hudController.updateLayout()
            } else {
                self.hudController.hide()
            }
        }
    }
}
