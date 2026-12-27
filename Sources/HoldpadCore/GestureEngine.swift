import Foundation

/// Intensity/type of haptic tick emitted by the gesture engine.
public enum HapticTick: Equatable, Sendable {
    case step
    case selection
    case action
}

/// Identifies which zone or control triggered an action.
public enum ActionTriggerSource: Equatable, Sendable {
    case topButton(index: Int, button: TopButton)
    case corner(CornerPosition)
    case bottomEdge(MediaSkipDirection)
    case shape(ShapeBinding)
}

/// Events produced by `GestureEngine` in response to modifier and touch input.
public enum GestureEngineEvent: Equatable, Sendable {
    case activated
    case deactivated
    case passthroughChanged(Bool)
    case topButtonHighlighted(Int?)
    case volumeDelta(Double)
    case brightnessDelta(Double)
    case mediaScrubProgress(Double)
    case strokeUpdated([Point2D])
    case shapeRecognized(ShapeMatch)
    case shapeNotRecognized
    case triggerAction(HoldpadAction, source: ActionTriggerSource)
    case haptic(HapticTick)
}

/// Pure, deterministic state machine that translates modifier state and normalized
/// trackpad touch frames into high-level control surface events.
public final class GestureEngine {
    public enum ActiveMode: Equatable, Sendable {
        case idle
        case pendingCorner(corner: CornerPosition, start: Point2D, startTime: Double)
        case topButtons(highlightedIndex: Int?)
        case rightEdgeVolume(lastY: Double, hapticRemainder: Double)
        case leftEdgeBrightness(lastY: Double, hapticRemainder: Double)
        case bottomEdgeMedia(anchorX: Double, skipCount: Int)
        case centerDrawing(points: [Point2D])
    }

    public var config: HoldpadConfig
    public var activeBundleIdentifier: String?

    public private(set) var isModifierHeld: Bool = false
    public private(set) var isMultiFingerPassthrough: Bool = false
    public private(set) var mode: ActiveMode = .idle

    private var activeTouchID: Int32?
    private var ignoreTouchesUntilAllLifted: Bool = false
    private var lastTouchCount: Int = 0
    private var multiFingerCooldownUntil: Double = -1.0

    public init(config: HoldpadConfig = .default) {
        self.config = config
    }

    public var resolvedLayout: ResolvedLayout {
        LayoutResolver.resolve(config: config, bundleIdentifier: activeBundleIdentifier)
    }

    /// True when Holdpad should suppress 1-finger pointer movement/clicks.
    public var shouldSuppressSingleFingerPointer: Bool {
        guard isModifierHeld, !resolvedLayout.isDisabledForApp else { return false }
        return !isMultiFingerPassthrough && !ignoreTouchesUntilAllLifted
    }

    /// Updates activation modifier key state. Releasing immediately cancels any active gesture.
    @discardableResult
    public func setModifierHeld(_ held: Bool, timestamp: Double = 0) -> [GestureEngineEvent] {
        guard held != isModifierHeld else { return [] }
        isModifierHeld = held

        if held {
            guard !resolvedLayout.isDisabledForApp else { return [] }
            if lastTouchCount > 0 {
                // Do not hijack a drag/gesture that was already underway before the key was pressed.
                ignoreTouchesUntilAllLifted = true
            }
            return [.activated]
        } else {
            var events: [GestureEngineEvent] = []
            if isMultiFingerPassthrough {
                isMultiFingerPassthrough = false
                events.append(.passthroughChanged(false))
            }
            resetGestureState(emitClears: true, into: &events)
            ignoreTouchesUntilAllLifted = false
            events.append(.deactivated)
            return events
        }
    }

    /// Immediately cancels all active gesture state (e.g. on sleep, permission loss, or device disconnect).
    @discardableResult
    public func cancelAll() -> [GestureEngineEvent] {
        var events: [GestureEngineEvent] = []
        let wasActive = isModifierHeld || mode != .idle || isMultiFingerPassthrough
        isModifierHeld = false
        ignoreTouchesUntilAllLifted = false
        lastTouchCount = 0
        multiFingerCooldownUntil = -1.0
        if isMultiFingerPassthrough {
            isMultiFingerPassthrough = false
            events.append(.passthroughChanged(false))
        }
        resetGestureState(emitClears: true, into: &events)
        if wasActive {
            events.append(.deactivated)
        }
        return events
    }

    /// Processes a single normalized touch frame from the trackpad.
    @discardableResult
    public func process(frame: TouchFrame) -> [GestureEngineEvent] {
        let touching = frame.touchingContacts
        let count = touching.count
        defer { lastTouchCount = count }

        // Track lift state even when modifier isn't held so we know whether a finger was already down.
        if count == 0 {
            ignoreTouchesUntilAllLifted = false
        }

        let resolved = resolvedLayout
        guard isModifierHeld, !resolved.isDisabledForApp else {
            return []
        }

        var events: [GestureEngineEvent] = []

        // 1. Two-or-more-finger gestures always pass through immediately.
        if count >= 2 {
            if !isMultiFingerPassthrough {
                isMultiFingerPassthrough = true
                resetGestureState(emitClears: true, into: &events)
                events.append(.passthroughChanged(true))
            }
            return events
        }

        // 2. If currently in multi-finger passthrough, stay in passthrough until ALL fingers lift.
        if isMultiFingerPassthrough {
            if count == 0 {
                isMultiFingerPassthrough = false
                multiFingerCooldownUntil = frame.timestamp + config.zones.multiFingerCooldown
                events.append(.passthroughChanged(false))
            }
            return events
        }

        // 3. Respect pre-existing touch guard (finger was down before activation key was pressed).
        if ignoreTouchesUntilAllLifted {
            return events
        }

        // 4. All fingers lifted -> finalize active gesture if any.
        guard let contact = selectPrimaryContact(from: touching) else {
            finishCurrentGesture(at: frame.timestamp, layout: resolved.layout, into: &events)
            return events
        }

        // 5. Cooldown right after a multi-finger gesture lifted so stray finger touch is ignored.
        if mode == .idle && frame.timestamp < multiFingerCooldownUntil {
            return events
        }

        // 6. Begin or continue 1-finger control surface interaction.
        if mode == .idle {
            beginGesture(contact: contact, timestamp: frame.timestamp, layout: resolved.layout, into: &events)
        } else {
            updateGesture(contact: contact, timestamp: frame.timestamp, layout: resolved.layout, into: &events)
        }

        return events
    }

    /// Classifies a normalized point into its primary non-corner zone.
    public func classifyEdgeOrCenter(at point: Point2D, layout: PadLayout) -> TrackpadZone {
        let z = config.zones

        if z.topEdgeEnabled && !layout.topButtons.isEmpty && point.y >= 1.0 - z.topEdgeHeight {
            return .topEdge
        }
        if z.rightEdgeEnabled && point.x >= 1.0 - z.rightEdgeWidth {
            return .rightEdge
        }
        if z.leftEdgeEnabled && point.x <= z.leftEdgeWidth {
            return .leftEdge
        }
        if z.bottomEdgeEnabled && point.y <= z.bottomEdgeHeight {
            return .bottomEdge
        }
        return .center
    }

    /// Returns the corner containing `point`, if corners are enabled and `point` lies inside corner bounds.
    public func cornerContaining(_ point: Point2D) -> CornerPosition? {
        let z = config.zones
        guard z.cornersEnabled, z.cornerSize > 0 else { return nil }
        let s = z.cornerSize

        if point.x <= s && point.y >= 1.0 - s { return .topLeft }
        if point.x >= 1.0 - s && point.y >= 1.0 - s { return .topRight }
        if point.x <= s && point.y <= s { return .bottomLeft }
        if point.x >= 1.0 - s && point.y <= s { return .bottomRight }
        return nil
    }

    /// Maps an `x` coordinate in `0...1` to a top-edge button index.
    public func topButtonIndex(forX x: Double, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let clamped = min(max(x, 0.0), 0.999999)
        return min(count - 1, max(0, Int(clamped * Double(count))))
    }

    // MARK: - Private State Transitions

    private func selectPrimaryContact(from touching: [TouchContact]) -> TouchContact? {
        guard !touching.isEmpty else { return nil }
        if let activeID = activeTouchID, let match = touching.first(where: { $0.id == activeID }) {
            return match
        }
        return touching.first
    }

    private func beginGesture(
        contact: TouchContact,
        timestamp: Double,
        layout: PadLayout,
        into events: inout [GestureEngineEvent]
    ) {
        activeTouchID = contact.id
        let p = contact.position

        // Check if touch began in a corner that has an assigned action.
        if let corner = cornerContaining(p), !layout.action(for: corner).isNone {
            mode = .pendingCorner(corner: corner, start: p, startTime: timestamp)
            return
        }

        enterNonCornerZone(at: p, layout: layout, into: &events)
    }

    private func enterNonCornerZone(
        at p: Point2D,
        layout: PadLayout,
        into events: inout [GestureEngineEvent]
    ) {
        let zone = classifyEdgeOrCenter(at: p, layout: layout)
        switch zone {
        case .topEdge:
            let idx = topButtonIndex(forX: p.x, count: layout.topButtons.count)
            mode = .topButtons(highlightedIndex: idx)
            events.append(.topButtonHighlighted(idx))
            if idx != nil {
                events.append(.haptic(.selection))
            }

        case .rightEdge:
            mode = .rightEdgeVolume(lastY: p.y, hapticRemainder: 0)

        case .leftEdge:
            mode = .leftEdgeBrightness(lastY: p.y, hapticRemainder: 0)

        case .bottomEdge:
            mode = .bottomEdgeMedia(anchorX: p.x, skipCount: 0)
            events.append(.mediaScrubProgress(0))

        case .center:
            if config.zones.centerShapesEnabled {
                mode = .centerDrawing(points: [p])
                events.append(.strokeUpdated([p]))
            }

        case .corner:
            break
        }
    }

    private func updateGesture(
        contact: TouchContact,
        timestamp: Double,
        layout: PadLayout,
        into events: inout [GestureEngineEvent]
    ) {
        let p = contact.position
        let z = config.zones

        switch mode {
        case .idle:
            break

        case .pendingCorner(let corner, let start, _):
            let dx = p.x - start.x
            let dy = p.y - start.y
            let dist = start.distance(to: p)
            if dist > z.cornerTapMaxDistance {
                promotePendingCorner(corner: corner, start: start, current: p, dx: dx, dy: dy, layout: layout, into: &events)
            }

        case .topButtons(let currentIdx):
            let cancelThreshold = 1.0 - z.topEdgeHeight - z.topCancelMargin
            let newIdx: Int? = p.y < cancelThreshold ? nil : topButtonIndex(forX: p.x, count: layout.topButtons.count)
            if newIdx != currentIdx {
                mode = .topButtons(highlightedIndex: newIdx)
                events.append(.topButtonHighlighted(newIdx))
                if newIdx != nil {
                    events.append(.haptic(.selection))
                }
            }

        case .rightEdgeVolume(let lastY, var remainder):
            let dy = p.y - lastY
            guard abs(dy) > 1e-6 else { return }
            let delta = dy * z.volumeSensitivity
            events.append(.volumeDelta(delta))

            let stepSize = 1.0 / Double(max(1, z.sliderHapticSteps))
            remainder += delta
            while abs(remainder) + 1e-9 >= stepSize {
                events.append(.haptic(.step))
                remainder += remainder > 0 ? -stepSize : stepSize
            }
            mode = .rightEdgeVolume(lastY: p.y, hapticRemainder: remainder)

        case .leftEdgeBrightness(let lastY, var remainder):
            let dy = p.y - lastY
            guard abs(dy) > 1e-6 else { return }
            let delta = dy * z.brightnessSensitivity
            events.append(.brightnessDelta(delta))

            let stepSize = 1.0 / Double(max(1, z.sliderHapticSteps))
            remainder += delta
            while abs(remainder) + 1e-9 >= stepSize {
                events.append(.haptic(.step))
                remainder += remainder > 0 ? -stepSize : stepSize
            }
            mode = .leftEdgeBrightness(lastY: p.y, hapticRemainder: remainder)

        case .bottomEdgeMedia(var anchorX, var skipCount):
            let threshold = max(0.04, z.mediaSkipThreshold)
            let dx = p.x - anchorX
            if dx >= threshold {
                skipCount += 1
                anchorX = p.x
                mode = .bottomEdgeMedia(anchorX: anchorX, skipCount: skipCount)
                events.append(.mediaScrubProgress(1.0))
                events.append(.triggerAction(.media(.nextTrack), source: .bottomEdge(.forward)))
                events.append(.haptic(.action))
            } else if dx <= -threshold {
                skipCount += 1
                anchorX = p.x
                mode = .bottomEdgeMedia(anchorX: anchorX, skipCount: skipCount)
                events.append(.mediaScrubProgress(-1.0))
                events.append(.triggerAction(.media(.previousTrack), source: .bottomEdge(.backward)))
                events.append(.haptic(.action))
            } else {
                let progress = min(max(dx / threshold, -1.0), 1.0)
                events.append(.mediaScrubProgress(progress))
            }

        case .centerDrawing(var points):
            if let last = points.last, last.distance(to: p) >= 0.004 {
                points.append(p)
                mode = .centerDrawing(points: points)
                events.append(.strokeUpdated(points))
            }
        }
    }

    private func promotePendingCorner(
        corner: CornerPosition,
        start: Point2D,
        current: Point2D,
        dx: Double,
        dy: Double,
        layout: PadLayout,
        into events: inout [GestureEngineEvent]
    ) {
        let z = config.zones
        let verticalDominant = abs(dy) >= abs(dx)

        switch corner {
        case .bottomRight:
            if verticalDominant && z.rightEdgeEnabled {
                mode = .rightEdgeVolume(lastY: start.y, hapticRemainder: 0)
                updateGesture(contact: TouchContact(id: activeTouchID ?? 0, x: current.x, y: current.y), timestamp: 0, layout: layout, into: &events)
            } else if z.bottomEdgeEnabled {
                mode = .bottomEdgeMedia(anchorX: start.x, skipCount: 0)
                updateGesture(contact: TouchContact(id: activeTouchID ?? 0, x: current.x, y: current.y), timestamp: 0, layout: layout, into: &events)
            } else {
                enterNonCornerZone(at: current, layout: layout, into: &events)
            }

        case .bottomLeft:
            if verticalDominant && z.leftEdgeEnabled {
                mode = .leftEdgeBrightness(lastY: start.y, hapticRemainder: 0)
                updateGesture(contact: TouchContact(id: activeTouchID ?? 0, x: current.x, y: current.y), timestamp: 0, layout: layout, into: &events)
            } else if z.bottomEdgeEnabled {
                mode = .bottomEdgeMedia(anchorX: start.x, skipCount: 0)
                updateGesture(contact: TouchContact(id: activeTouchID ?? 0, x: current.x, y: current.y), timestamp: 0, layout: layout, into: &events)
            } else {
                enterNonCornerZone(at: current, layout: layout, into: &events)
            }

        case .topLeft:
            if !verticalDominant && z.topEdgeEnabled && !layout.topButtons.isEmpty {
                let idx = topButtonIndex(forX: current.x, count: layout.topButtons.count)
                mode = .topButtons(highlightedIndex: idx)
                events.append(.topButtonHighlighted(idx))
                if idx != nil { events.append(.haptic(.selection)) }
            } else if z.leftEdgeEnabled {
                mode = .leftEdgeBrightness(lastY: start.y, hapticRemainder: 0)
                updateGesture(contact: TouchContact(id: activeTouchID ?? 0, x: current.x, y: current.y), timestamp: 0, layout: layout, into: &events)
            } else {
                enterNonCornerZone(at: current, layout: layout, into: &events)
            }

        case .topRight:
            if !verticalDominant && z.topEdgeEnabled && !layout.topButtons.isEmpty {
                let idx = topButtonIndex(forX: current.x, count: layout.topButtons.count)
                mode = .topButtons(highlightedIndex: idx)
                events.append(.topButtonHighlighted(idx))
                if idx != nil { events.append(.haptic(.selection)) }
            } else if z.rightEdgeEnabled {
                mode = .rightEdgeVolume(lastY: start.y, hapticRemainder: 0)
                updateGesture(contact: TouchContact(id: activeTouchID ?? 0, x: current.x, y: current.y), timestamp: 0, layout: layout, into: &events)
            } else {
                enterNonCornerZone(at: current, layout: layout, into: &events)
            }
        }
    }

    private func finishCurrentGesture(
        at timestamp: Double,
        layout: PadLayout,
        into events: inout [GestureEngineEvent]
    ) {
        let finishedMode = mode
        mode = .idle
        activeTouchID = nil

        switch finishedMode {
        case .idle:
            break

        case .pendingCorner(let corner, _, let startTime):
            let duration = timestamp - startTime
            if duration <= config.zones.cornerTapMaxDuration {
                let action = layout.action(for: corner)
                if !action.isNone {
                    events.append(.triggerAction(action, source: .corner(corner)))
                    events.append(.haptic(.action))
                }
            }

        case .topButtons(let highlightedIndex):
            if let idx = highlightedIndex, idx >= 0, idx < layout.topButtons.count {
                let button = layout.topButtons[idx]
                if !button.action.isNone {
                    events.append(.triggerAction(button.action, source: .topButton(index: idx, button: button)))
                    events.append(.haptic(.action))
                }
            }
            events.append(.topButtonHighlighted(nil))

        case .rightEdgeVolume, .leftEdgeBrightness:
            break

        case .bottomEdgeMedia:
            events.append(.mediaScrubProgress(0))

        case .centerDrawing(let points):
            let length = ShapeRecognizer.pathLength(points)
            if points.count >= 6 && length >= config.zones.minShapeLength {
                if let match = ShapeRecognizer.recognize(
                    points: points,
                    against: layout.shapes,
                    minScore: config.zones.shapeMatchThreshold
                ) {
                    events.append(.shapeRecognized(match))
                    events.append(.triggerAction(match.binding.action, source: .shape(match.binding)))
                    events.append(.haptic(.action))
                } else {
                    events.append(.shapeNotRecognized)
                }
            }
            events.append(.strokeUpdated([]))
        }
    }

    private func resetGestureState(emitClears: Bool, into events: inout [GestureEngineEvent]) {
        let previous = mode
        mode = .idle
        activeTouchID = nil
        guard emitClears else { return }

        switch previous {
        case .topButtons:
            events.append(.topButtonHighlighted(nil))
        case .bottomEdgeMedia:
            events.append(.mediaScrubProgress(0))
        case .centerDrawing:
            events.append(.strokeUpdated([]))
        case .idle, .pendingCorner, .rightEdgeVolume, .leftEdgeBrightness:
            break
        }
    }
}
