import Foundation

/// Modifier key that activates Holdpad while held down.
public enum ActivationModifier: String, Codable, CaseIterable, Identifiable, Sendable {
    case rightCommand
    case leftCommand
    case rightOption
    case leftOption
    case rightControl
    case leftControl
    case rightShift
    case leftShift
    case fnGlobe

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rightCommand: "Right Command (⌘)"
        case .leftCommand: "Left Command (⌘)"
        case .rightOption: "Right Option (⌥)"
        case .leftOption: "Left Option (⌥)"
        case .rightControl: "Right Control (⌃)"
        case .leftControl: "Left Control (⌃)"
        case .rightShift: "Right Shift (⇧)"
        case .leftShift: "Left Shift (⇧)"
        case .fnGlobe: "Fn / Globe (🌐)"
        }
    }

    public var shortSymbol: String {
        switch self {
        case .rightCommand: "R⌘"
        case .leftCommand: "L⌘"
        case .rightOption: "R⌥"
        case .leftOption: "L⌥"
        case .rightControl: "R⌃"
        case .leftControl: "L⌃"
        case .rightShift: "R⇧"
        case .leftShift: "L⇧"
        case .fnGlobe: "🌐"
        }
    }

    /// Device-specific IOKit/CGEventFlags bitmask (`NX_DEVICE*KEYMASK`) so left and right keys are distinguished.
    public var deviceFlagMask: UInt64 {
        switch self {
        case .rightCommand: 0x0000_0010 // NX_DEVICERCMDKEYMASK
        case .leftCommand:  0x0000_0008 // NX_DEVICELCMDKEYMASK
        case .rightOption:  0x0000_0040 // NX_DEVICERALTKEYMASK
        case .leftOption:   0x0000_0020 // NX_DEVICELALTKEYMASK
        case .rightControl: 0x0000_2000 // NX_DEVICERCTLKEYMASK
        case .leftControl:  0x0000_0001 // NX_DEVICELCTLKEYMASK
        case .rightShift:   0x0000_0004 // NX_DEVICERSHIFTKEYMASK
        case .leftShift:    0x0000_0002 // NX_DEVICELSHIFTKEYMASK
        case .fnGlobe:      0x0080_0000 // NX_SECONDARYFNMASK
        }
    }

    /// Device-independent modifier bitmask (`.maskCommand`, `.maskAlternate`, etc.).
    public var genericFlagMask: UInt64 {
        switch self {
        case .rightCommand, .leftCommand: 0x0010_0000 // CGEventFlags.maskCommand
        case .rightOption, .leftOption:   0x0008_0000 // CGEventFlags.maskAlternate
        case .rightControl, .leftControl: 0x0004_0000 // CGEventFlags.maskControl
        case .rightShift, .leftShift:     0x0002_0000 // CGEventFlags.maskShift
        case .fnGlobe:                    0x0080_0000 // CGEventFlags.maskSecondaryFn
        }
    }

    /// Hardware key code associated with this modifier key on Apple keyboards.
    public var keyCode: Int64 {
        switch self {
        case .rightCommand: 54
        case .leftCommand:  55
        case .leftShift:    56
        case .leftOption:   58
        case .leftControl:  59
        case .rightShift:   60
        case .rightOption:  61
        case .rightControl: 62
        case .fnGlobe:      63
        }
    }

    /// Evaluates whether this specific activation modifier is currently held given raw `CGEventFlags`.
    public func isHeld(in rawFlags: UInt64) -> Bool {
        if self == .fnGlobe {
            return (rawFlags & deviceFlagMask) != 0
        }
        return (rawFlags & genericFlagMask) != 0 && (rawFlags & deviceFlagMask) != 0
    }
}

/// A configurable button along the top edge (1 to 8 buttons per layout).
public struct TopButton: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var symbol: String
    public var action: HoldpadAction

    public init(
        id: UUID = UUID(),
        title: String,
        symbol: String,
        action: HoldpadAction
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    public static func defaultButtons() -> [TopButton] {
        [
            TopButton(
                id: UUID(uuidString: "22222222-2222-2222-2222-222222222201")!,
                title: "Notes",
                symbol: "note.text",
                action: .openApp("/System/Applications/Notes.app")
            ),
            TopButton(
                id: UUID(uuidString: "22222222-2222-2222-2222-222222222202")!,
                title: "Screenshot",
                symbol: "viewfinder",
                action: .system(.screenshotInteractive)
            ),
            TopButton(
                id: UUID(uuidString: "22222222-2222-2222-2222-222222222203")!,
                title: "Show Desktop",
                symbol: "macwindow.on.rectangle",
                action: .system(.showDesktop)
            ),
            TopButton(
                id: UUID(uuidString: "22222222-2222-2222-2222-222222222204")!,
                title: "Play/Pause",
                symbol: "playpause.fill",
                action: .media(.playPause)
            ),
            TopButton(
                id: UUID(uuidString: "22222222-2222-2222-2222-222222222205")!,
                title: "Mute",
                symbol: "speaker.slash.fill",
                action: .media(.mute)
            )
        ]
    }
}

/// Geometry and sensitivity settings for trackpad zones.
public struct ZoneConfig: Codable, Equatable, Sendable {
    public var leftEdgeEnabled: Bool
    public var rightEdgeEnabled: Bool
    public var topEdgeEnabled: Bool
    public var bottomEdgeEnabled: Bool
    public var cornersEnabled: Bool
    public var centerShapesEnabled: Bool

    /// Normalized widths/heights in `0...0.4`.
    public var leftEdgeWidth: Double
    public var rightEdgeWidth: Double
    public var topEdgeHeight: Double
    public var bottomEdgeHeight: Double
    public var cornerSize: Double

    /// Slider responsiveness: normalized trackpad travel mapped to 0...1 output range.
    public var volumeSensitivity: Double
    public var brightnessSensitivity: Double
    public var sliderHapticSteps: Int

    /// Horizontal travel on bottom edge required to trigger a media skip.
    public var mediaSkipThreshold: Double

    /// Distance downward below top edge before a hovered top button cancels.
    public var topCancelMargin: Double

    /// Corner tap limits.
    public var cornerTapMaxDistance: Double
    public var cornerTapMaxDuration: Double

    /// Shape drawing thresholds.
    public var minShapeLength: Double
    public var shapeMatchThreshold: Double

    /// Cooldown in seconds after a multi-finger gesture ends before 1-finger gestures resume.
    public var multiFingerCooldown: Double

    public init(
        leftEdgeEnabled: Bool = true,
        rightEdgeEnabled: Bool = true,
        topEdgeEnabled: Bool = true,
        bottomEdgeEnabled: Bool = true,
        cornersEnabled: Bool = true,
        centerShapesEnabled: Bool = true,
        leftEdgeWidth: Double = 0.14,
        rightEdgeWidth: Double = 0.14,
        topEdgeHeight: Double = 0.18,
        bottomEdgeHeight: Double = 0.15,
        cornerSize: Double = 0.16,
        volumeSensitivity: Double = 1.25,
        brightnessSensitivity: Double = 1.25,
        sliderHapticSteps: Int = 16,
        mediaSkipThreshold: Double = 0.16,
        topCancelMargin: Double = 0.10,
        cornerTapMaxDistance: Double = 0.055,
        cornerTapMaxDuration: Double = 0.40,
        minShapeLength: Double = 0.15,
        shapeMatchThreshold: Double = 0.72,
        multiFingerCooldown: Double = 0.15
    ) {
        self.leftEdgeEnabled = leftEdgeEnabled
        self.rightEdgeEnabled = rightEdgeEnabled
        self.topEdgeEnabled = topEdgeEnabled
        self.bottomEdgeEnabled = bottomEdgeEnabled
        self.cornersEnabled = cornersEnabled
        self.centerShapesEnabled = centerShapesEnabled
        self.leftEdgeWidth = leftEdgeWidth
        self.rightEdgeWidth = rightEdgeWidth
        self.topEdgeHeight = topEdgeHeight
        self.bottomEdgeHeight = bottomEdgeHeight
        self.cornerSize = cornerSize
        self.volumeSensitivity = volumeSensitivity
        self.brightnessSensitivity = brightnessSensitivity
        self.sliderHapticSteps = sliderHapticSteps
        self.mediaSkipThreshold = mediaSkipThreshold
        self.topCancelMargin = topCancelMargin
        self.cornerTapMaxDistance = cornerTapMaxDistance
        self.cornerTapMaxDuration = cornerTapMaxDuration
        self.minShapeLength = minShapeLength
        self.shapeMatchThreshold = shapeMatchThreshold
        self.multiFingerCooldown = multiFingerCooldown
    }
}

/// Bindings for top buttons, corner taps, and center shapes within a layout.
public struct PadLayout: Codable, Equatable, Sendable {
    public static let minTopButtons = 1
    public static let maxTopButtons = 8

    public var topButtons: [TopButton]
    public var corners: [CornerPosition: HoldpadAction]
    public var shapes: [ShapeBinding]

    public init(
        topButtons: [TopButton] = TopButton.defaultButtons(),
        corners: [CornerPosition: HoldpadAction] = PadLayout.defaultCorners(),
        shapes: [ShapeBinding] = ShapeRecognizer.builtInShapes()
    ) {
        self.topButtons = Array(topButtons.prefix(Self.maxTopButtons))
        self.corners = corners
        self.shapes = shapes
    }

    public static func defaultCorners() -> [CornerPosition: HoldpadAction] {
        [
            .topLeft: .none,
            .topRight: .none,
            .bottomLeft: .media(.playPause),
            .bottomRight: .media(.mute)
        ]
    }

    public func action(for corner: CornerPosition) -> HoldpadAction {
        corners[corner] ?? .none
    }
}

/// Optional per-application layout override matched by bundle identifier.
public struct AppLayoutOverride: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var bundleIdentifier: String
    public var appName: String
    public var disableHoldpad: Bool
    public var layout: PadLayout

    public init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        appName: String,
        disableHoldpad: Bool = false,
        layout: PadLayout = PadLayout()
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.disableHoldpad = disableHoldpad
        self.layout = layout
    }
}

/// Complete persisted Holdpad configuration stored as JSON.
public struct HoldpadConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var isEnabled: Bool
    public var activationModifier: ActivationModifier
    public var showOverlay: Bool
    public var hapticsEnabled: Bool
    public var launchAtLogin: Bool
    public var zones: ZoneConfig
    public var globalLayout: PadLayout
    public var appOverrides: [AppLayoutOverride]

    public init(
        schemaVersion: Int = HoldpadConfig.currentSchemaVersion,
        isEnabled: Bool = true,
        activationModifier: ActivationModifier = .rightCommand,
        showOverlay: Bool = true,
        hapticsEnabled: Bool = true,
        launchAtLogin: Bool = false,
        zones: ZoneConfig = ZoneConfig(),
        globalLayout: PadLayout = PadLayout(),
        appOverrides: [AppLayoutOverride] = []
    ) {
        self.schemaVersion = schemaVersion
        self.isEnabled = isEnabled
        self.activationModifier = activationModifier
        self.showOverlay = showOverlay
        self.hapticsEnabled = hapticsEnabled
        self.launchAtLogin = launchAtLogin
        self.zones = zones
        self.globalLayout = globalLayout
        self.appOverrides = appOverrides
    }

    public static let `default` = HoldpadConfig()
}

/// Result of resolving which layout applies for the currently active application.
public struct ResolvedLayout: Equatable, Sendable {
    public let layout: PadLayout
    public let isDisabledForApp: Bool
    public let activeAppName: String?

    public init(layout: PadLayout, isDisabledForApp: Bool, activeAppName: String?) {
        self.layout = layout
        self.isDisabledForApp = isDisabledForApp
        self.activeAppName = activeAppName
    }
}

/// Resolves the effective layout for a frontmost app bundle identifier.
public enum LayoutResolver {
    public static func resolve(config: HoldpadConfig, bundleIdentifier: String?) -> ResolvedLayout {
        guard config.isEnabled else {
            return ResolvedLayout(layout: config.globalLayout, isDisabledForApp: true, activeAppName: nil)
        }
        if let bundleID = bundleIdentifier,
           let override = config.appOverrides.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            return ResolvedLayout(
                layout: override.layout,
                isDisabledForApp: override.disableHoldpad,
                activeAppName: override.appName
            )
        }
        return ResolvedLayout(layout: config.globalLayout, isDisabledForApp: false, activeAppName: nil)
    }
}
