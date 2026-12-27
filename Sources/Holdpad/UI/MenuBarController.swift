import AppKit
import Foundation
import HoldpadCore

/// Manages the macOS menu bar status item and its dropdown menu.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private weak var coordinator: AppCoordinator?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        configureButton()
        rebuildMenu()
    }

    func refresh() {
        configureButton()
        rebuildMenu()
    }

    private func configureButton() {
        guard let button = statusItem.button, let coordinator else { return }
        let symbolName: String
        if !coordinator.isAccessibilityGranted {
            symbolName = "hand.raised.slash"
        } else if !coordinator.config.isEnabled {
            symbolName = "rectangle.slash"
        } else if coordinator.isModifierHeld {
            symbolName = "rectangle.inset.filled"
        } else {
            symbolName = "rectangle.and.hand.point.up.left"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Holdpad")
        image?.isTemplate = true
        button.image = image
        button.toolTip = statusSummary(for: coordinator)
    }

    private func rebuildMenu() {
        guard let coordinator else { return }
        let menu = NSMenu()

        // Status Header
        let statusItemTitle = statusSummary(for: coordinator)
        let header = NSMenuItem(title: statusItemTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        // Trackpad Hardware Status
        let deviceText: String
        if coordinator.connectedDevices.isEmpty {
            deviceText = "Trackpad: None detected (idle)"
        } else {
            let names = coordinator.connectedDevices.map(\.displayName).joined(separator: ", ")
            deviceText = "Trackpad: \(names)"
        }
        let deviceItem = NSMenuItem(title: deviceText, action: nil, keyEquivalent: "")
        deviceItem.isEnabled = false
        menu.addItem(deviceItem)

        // Active Layout Indicator
        let layoutName = coordinator.activeLayoutDisplayName
        let layoutItem = NSMenuItem(title: "Layout: \(layoutName)", action: nil, keyEquivalent: "")
        layoutItem.isEnabled = false
        menu.addItem(layoutItem)

        menu.addItem(.separator())

        // Accessibility warning if needed
        if !coordinator.isAccessibilityGranted {
            let axItem = NSMenuItem(
                title: "Grant Accessibility Permission…",
                action: #selector(requestAccessibility),
                keyEquivalent: ""
            )
            axItem.target = self
            menu.addItem(axItem)
            menu.addItem(.separator())
        }

        // Master Enable Toggle
        let toggleItem = NSMenuItem(
            title: coordinator.config.isEnabled ? "Pause Holdpad" : "Enable Holdpad",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        // Settings
        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let revealConfigItem = NSMenuItem(
            title: "Reveal Config JSON in Finder",
            action: #selector(revealConfig),
            keyEquivalent: ""
        )
        revealConfigItem.target = self
        menu.addItem(revealConfigItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Holdpad",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func statusSummary(for coordinator: AppCoordinator) -> String {
        if !coordinator.isAccessibilityGranted {
            return "Holdpad — Accessibility Required"
        }
        if !coordinator.config.isEnabled {
            return "Holdpad — Paused"
        }
        if coordinator.connectedDevices.isEmpty {
            return "Holdpad — Idle (Waiting for Trackpad)"
        }
        return "Holdpad — Ready (Hold \(coordinator.config.activationModifier.shortSymbol))"
    }

    @objc private func toggleEnabled() {
        coordinator?.toggleEnabled()
    }

    @objc private func openSettings() {
        coordinator?.openSettings()
    }

    @objc private func requestAccessibility() {
        AccessibilityHelper.requestPermissionPrompt()
        AccessibilityHelper.openSystemSettings()
    }

    @objc private func revealConfig() {
        coordinator?.revealConfigInFinder()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
