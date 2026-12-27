import Foundation
import Testing
@testable import HoldpadCore

@Suite("Config and Layout Resolution")
struct ConfigTests {
    @Test("Default configuration uses Right Command and 5 default top buttons")
    func defaultConfig() {
        let config = HoldpadConfig.default
        #expect(config.activationModifier == .rightCommand)
        #expect(config.globalLayout.topButtons.map(\.title) == [
            "Notes", "Screenshot", "Show Desktop", "Play/Pause", "Mute"
        ])
        #expect(config.globalLayout.action(for: .bottomRight) == .media(.mute))
        #expect(config.globalLayout.shapes.count >= 5)
    }

    @Test("Right Command flag check distinguishes right from left Command")
    func activationModifierFlags() {
        let rightCmdFlags: UInt64 = 0x0010_0000 | 0x0000_0010
        let leftCmdFlags: UInt64  = 0x0010_0000 | 0x0000_0008
        let bothCmdFlags: UInt64  = 0x0010_0000 | 0x0000_0018

        #expect(ActivationModifier.rightCommand.isHeld(in: rightCmdFlags))
        #expect(!ActivationModifier.rightCommand.isHeld(in: leftCmdFlags))
        #expect(ActivationModifier.rightCommand.isHeld(in: bothCmdFlags))

        #expect(ActivationModifier.leftCommand.isHeld(in: leftCmdFlags))
        #expect(!ActivationModifier.leftCommand.isHeld(in: rightCmdFlags))

        let fnFlags: UInt64 = 0x0080_0000
        #expect(ActivationModifier.fnGlobe.isHeld(in: fnFlags))
        #expect(!ActivationModifier.fnGlobe.isHeld(in: rightCmdFlags))
    }

    @Test("ConfigStore saves and loads JSON round-trip accurately")
    func configStoreRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("holdpad-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: fileURL)

        var original = HoldpadConfig.default
        original.activationModifier = .rightOption
        original.launchAtLogin = true
        original.zones.rightEdgeWidth = 0.18
        original.appOverrides = [
            AppLayoutOverride(
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                disableHoldpad: false,
                layout: PadLayout(
                    topButtons: [
                        TopButton(title: "New Tab", symbol: "plus", action: .keyboardShortcut(KeyShortcut(keyCode: 17, modifiers: [.command], keyDisplay: "T")))
                    ]
                )
            )
        ]

        try store.save(original)
        let rawJSON = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(rawJSON.contains("\"bottomRight\" :"))
        let loaded = store.load()
        #expect(loaded == original)
    }

    @Test("LayoutResolver picks per-app override and falls back to global")
    func layoutResolver() {
        var config = HoldpadConfig.default
        let spotifyButtons = [
            TopButton(title: "Like", symbol: "heart.fill", action: .media(.playPause))
        ]
        config.appOverrides = [
            AppLayoutOverride(
                bundleIdentifier: "com.spotify.client",
                appName: "Spotify",
                disableHoldpad: false,
                layout: PadLayout(topButtons: spotifyButtons)
            ),
            AppLayoutOverride(
                bundleIdentifier: "com.example.Game",
                appName: "Game",
                disableHoldpad: true
            )
        ]

        let spotify = LayoutResolver.resolve(config: config, bundleIdentifier: "com.spotify.client")
        #expect(!spotify.isDisabledForApp)
        #expect(spotify.activeAppName == "Spotify")
        #expect(spotify.layout.topButtons == spotifyButtons)

        let game = LayoutResolver.resolve(config: config, bundleIdentifier: "com.example.Game")
        #expect(game.isDisabledForApp)

        let other = LayoutResolver.resolve(config: config, bundleIdentifier: "com.apple.Finder")
        #expect(!other.isDisabledForApp)
        #expect(other.activeAppName == nil)
        #expect(other.layout == config.globalLayout)
    }
}
