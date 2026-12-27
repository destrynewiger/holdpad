import Foundation

/// Modifier flags used by keyboard shortcut actions (portable bitmask matching CGEventFlags subsets).
public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let shift   = KeyModifiers(rawValue: 1 << 1)
    public static let option  = KeyModifiers(rawValue: 1 << 2)
    public static let control = KeyModifiers(rawValue: 1 << 3)

    public var symbols: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option)  { result += "⌥" }
        if contains(.shift)   { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

/// A keyboard shortcut combination using macOS virtual key codes.
public struct KeyShortcut: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers
    public var keyDisplay: String

    public init(keyCode: UInt16, modifiers: KeyModifiers = [], keyDisplay: String = "") {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyDisplay = keyDisplay.isEmpty ? Self.displayName(for: keyCode) : keyDisplay
    }

    public var displayString: String {
        "\(modifiers.symbols)\(keyDisplay)"
    }

    public static func displayName(for keyCode: UInt16) -> String {
        switch keyCode {
        case 0: "A"
        case 1: "S"
        case 2: "D"
        case 3: "F"
        case 4: "H"
        case 5: "G"
        case 6: "Z"
        case 7: "X"
        case 8: "C"
        case 9: "V"
        case 11: "B"
        case 12: "Q"
        case 13: "W"
        case 14: "E"
        case 15: "R"
        case 16: "Y"
        case 17: "T"
        case 18: "1"
        case 19: "2"
        case 20: "3"
        case 21: "4"
        case 22: "6"
        case 23: "5"
        case 24: "="
        case 25: "9"
        case 26: "7"
        case 27: "-"
        case 28: "8"
        case 29: "0"
        case 30: "]"
        case 31: "O"
        case 32: "U"
        case 33: "["
        case 34: "I"
        case 35: "P"
        case 36: "↩"
        case 37: "L"
        case 38: "J"
        case 39: "'"
        case 40: "K"
        case 41: ";"
        case 42: "\\"
        case 43: ","
        case 44: "/"
        case 45: "N"
        case 46: "M"
        case 47: "."
        case 48: "⇥"
        case 49: "Space"
        case 50: "`"
        case 51: "⌫"
        case 53: "⎋"
        case 96: "F5"
        case 97: "F6"
        case 98: "F7"
        case 99: "F3"
        case 100: "F8"
        case 101: "F9"
        case 103: "F11"
        case 109: "F10"
        case 111: "F12"
        case 118: "F4"
        case 120: "F2"
        case 122: "F1"
        case 123: "←"
        case 124: "→"
        case 125: "↓"
        case 126: "↑"
        default: "Key(\(keyCode))"
        }
    }
}

/// Built-in media control actions.
public enum MediaAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case playPause
    case nextTrack
    case previousTrack
    case volumeUp
    case volumeDown
    case mute

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .playPause: "Play / Pause"
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .mute: "Mute"
        }
    }

    public var defaultSymbol: String {
        switch self {
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.fill"
        case .previousTrack: "backward.fill"
        case .volumeUp: "speaker.wave.3.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .mute: "speaker.slash.fill"
        }
    }
}

/// Built-in macOS system actions.
public enum SystemAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case showDesktop
    case missionControl
    case appExpose
    case launchpad
    case screenshotInteractive
    case screenshotFullScreen
    case spotlight
    case lockScreen
    case sleepDisplay
    case brightnessUp
    case brightnessDown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .showDesktop: "Show Desktop"
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .launchpad: "Launchpad"
        case .screenshotInteractive: "Screenshot Selection"
        case .screenshotFullScreen: "Screenshot Full Screen"
        case .spotlight: "Spotlight Search"
        case .lockScreen: "Lock Screen"
        case .sleepDisplay: "Sleep Display"
        case .brightnessUp: "Brightness Up"
        case .brightnessDown: "Brightness Down"
        }
    }

    public var defaultSymbol: String {
        switch self {
        case .showDesktop: "macwindow.on.rectangle"
        case .missionControl: "rectangle.3.group"
        case .appExpose: "squares.leading.rectangle"
        case .launchpad: "square.grid.3x3"
        case .screenshotInteractive: "viewfinder"
        case .screenshotFullScreen: "camera.viewfinder"
        case .spotlight: "magnifyingglass"
        case .lockScreen: "lock.fill"
        case .sleepDisplay: "moon.zzz.fill"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        }
    }
}

/// An executable action bound to a top-edge button, corner tap, or drawn shape.
public enum HoldpadAction: Codable, Equatable, Hashable, Sendable {
    case none
    case keyboardShortcut(KeyShortcut)
    case openApp(String)
    case openFile(String)
    case openURL(String)
    case media(MediaAction)
    case system(SystemAction)
    case runShortcut(String)

    public var isNone: Bool {
        if case .none = self { return true }
        return false
    }

    public var kindName: String {
        switch self {
        case .none: "None"
        case .keyboardShortcut: "Keyboard Shortcut"
        case .openApp: "Open App"
        case .openFile: "Open File"
        case .openURL: "Open URL"
        case .media: "Media Control"
        case .system: "System Action"
        case .runShortcut: "Run Shortcut"
        }
    }

    public var summary: String {
        switch self {
        case .none:
            return "None"
        case .keyboardShortcut(let shortcut):
            return shortcut.displayString
        case .openApp(let path):
            if path.isEmpty { return "Open App" }
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            return name.isEmpty ? path : name
        case .openFile(let path):
            if path.isEmpty { return "Open File" }
            return URL(fileURLWithPath: path).lastPathComponent
        case .openURL(let url):
            return url.isEmpty ? "Open URL" : url
        case .media(let media):
            return media.displayName
        case .system(let system):
            return system.displayName
        case .runShortcut(let name):
            return name.isEmpty ? "Run Shortcut" : "Shortcut: \(name)"
        }
    }

    public var defaultSymbol: String {
        switch self {
        case .none: "circle.dashed"
        case .keyboardShortcut: "keyboard"
        case .openApp: "app.dashed"
        case .openFile: "doc.fill"
        case .openURL: "globe"
        case .media(let media): media.defaultSymbol
        case .system(let system): system.defaultSymbol
        case .runShortcut: "bolt.horizontal.circle.fill"
        }
    }
}
