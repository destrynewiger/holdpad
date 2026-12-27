import Foundation
import Testing
@testable import HoldpadCore

@Suite("Gesture Engine Simulated Touches")
struct GestureEngineTests {
    private func frame(_ t: Double, _ contacts: [TouchContact]) -> TouchFrame {
        TouchFrame(timestamp: t, contacts: contacts)
    }

    private func finger(_ x: Double, _ y: Double, id: Int32 = 1) -> TouchContact {
        TouchContact(id: id, x: x, y: y, isTouching: true)
    }

    @Test("Right edge slide up/down adjusts volume and emits haptic step ticks")
    func rightEdgeVolumeSlider() {
        let engine = GestureEngine()
        #expect(engine.setModifierHeld(true, timestamp: 0.0) == [.activated])

        _ = engine.process(frame: frame(0.01, [finger(0.95, 0.30)]))
        let upEvents = engine.process(frame: frame(0.05, [finger(0.95, 0.50)]))

        let deltas = upEvents.compactMap { event -> Double? in
            if case .volumeDelta(let d) = event { return d }
            return nil
        }
        let haptics = upEvents.filter { $0 == .haptic(.step) }

        #expect(deltas.count == 1)
        #expect(abs(deltas[0] - 0.25) < 0.0001) // 0.20 * 1.25 sensitivity
        #expect(haptics.count == 4) // 0.25 / (1/16) = 4 steps

        let downEvents = engine.process(frame: frame(0.10, [finger(0.95, 0.34)]))
        let downDelta = downEvents.compactMap { event -> Double? in
            if case .volumeDelta(let d) = event { return d }
            return nil
        }.first
        #expect((downDelta ?? 0) < 0)
    }

    @Test("Left edge slide up/down adjusts brightness and emits haptic step ticks")
    func leftEdgeBrightnessSlider() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        _ = engine.process(frame: frame(0.01, [finger(0.05, 0.40)]))
        let events = engine.process(frame: frame(0.05, [finger(0.05, 0.60)]))

        let delta = events.compactMap { event -> Double? in
            if case .brightnessDelta(let d) = event { return d }
            return nil
        }.first
        let haptics = events.filter { $0 == .haptic(.step) }

        #expect(abs((delta ?? 0) - 0.25) < 0.0001)
        #expect(haptics.count == 4)
    }

    @Test("Top edge highlights buttons while sliding and triggers on finger lift")
    func topEdgeButtonsSlideAndTrigger() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        // Default has 5 buttons: 0=Notes, 1=Screenshot, 2=Show Desktop, 3=Play/Pause, 4=Mute
        let touchDown = engine.process(frame: frame(0.01, [finger(0.10, 0.92)]))
        #expect(touchDown.contains(.topButtonHighlighted(0)))
        #expect(touchDown.contains(.haptic(.selection)))

        let slideToPlayPause = engine.process(frame: frame(0.04, [finger(0.68, 0.93)]))
        #expect(slideToPlayPause.contains(.topButtonHighlighted(3)))
        #expect(slideToPlayPause.contains(.haptic(.selection)))

        let lift = engine.process(frame: frame(0.08, []))
        let triggered = lift.compactMap { event -> HoldpadAction? in
            if case .triggerAction(let action, source: .topButton(index: 3, _)) = event { return action }
            return nil
        }
        #expect(triggered == [.media(.playPause)])
        #expect(lift.contains(.topButtonHighlighted(nil)))
    }

    @Test("Top edge slide down below cancel margin aborts button without triggering")
    func topEdgeCancelOnPullDown() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        _ = engine.process(frame: frame(0.01, [finger(0.10, 0.92)]))
        let pullDown = engine.process(frame: frame(0.04, [finger(0.10, 0.60)]))
        #expect(pullDown.contains(.topButtonHighlighted(nil)))

        let lift = engine.process(frame: frame(0.06, []))
        let triggered = lift.filter {
            if case .triggerAction = $0 { return true }
            return false
        }
        #expect(triggered.isEmpty)
    }

    @Test("Bottom edge slide right skips forward and slide left skips backward")
    func bottomEdgeMediaSkip() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        _ = engine.process(frame: frame(0.01, [finger(0.40, 0.06)]))
        let forwardEvents = engine.process(frame: frame(0.05, [finger(0.60, 0.06)]))
        #expect(forwardEvents.contains(.triggerAction(.media(.nextTrack), source: .bottomEdge(.forward))))
        #expect(forwardEvents.contains(.haptic(.action)))

        let backwardEvents = engine.process(frame: frame(0.10, [finger(0.40, 0.06)]))
        #expect(backwardEvents.contains(.triggerAction(.media(.previousTrack), source: .bottomEdge(.backward))))
        #expect(backwardEvents.contains(.haptic(.action)))
    }

    @Test("Corner tap triggers assigned action while dragging promotes to adjacent edge")
    func cornerTapVsEdgeSlide() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        // Quick tap in bottom-right corner -> default Mute
        _ = engine.process(frame: frame(0.01, [finger(0.92, 0.06)]))
        let tapLift = engine.process(frame: frame(0.12, []))
        #expect(tapLift.contains(.triggerAction(.media(.mute), source: .corner(.bottomRight))))
        #expect(tapLift.contains(.haptic(.action)))

        // Start in bottom-right corner, drag upward -> promotes to volume slider instead of mute
        _ = engine.process(frame: frame(0.20, [finger(0.92, 0.06)]))
        let dragUp = engine.process(frame: frame(0.25, [finger(0.92, 0.24)]))
        let hasVolumeDelta = dragUp.contains {
            if case .volumeDelta(let d) = $0, d > 0 { return true }
            return false
        }
        #expect(hasVolumeDelta)

        let liftAfterDrag = engine.process(frame: frame(0.30, []))
        let triggeredMute = liftAfterDrag.contains {
            if case .triggerAction = $0 { return true }
            return false
        }
        #expect(!triggeredMute)
    }

    @Test("Center area stroke recognizes shape and triggers assigned action")
    func centerAreaShapeDrawing() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        let vPoints = ShapeRecognizer.vTemplate().map { p in
            Point2D(x: 0.25 + p.x * 0.50, y: 0.25 + p.y * 0.50)
        }
        var t = 0.01
        for point in vPoints {
            _ = engine.process(frame: frame(t, [finger(point.x, point.y)]))
            t += 0.008
        }

        let lift = engine.process(frame: frame(t + 0.02, []))
        let matchedV = lift.contains { event in
            if case .shapeRecognized(let match) = event {
                return match.binding.name == "V"
            }
            return false
        }
        let triggeredShowDesktop = lift.contains { event in
            if case .triggerAction(.system(.showDesktop), source: .shape(let binding)) = event {
                return binding.name == "V"
            }
            return false
        }
        #expect(matchedV)
        #expect(triggeredShowDesktop)
    }

    @Test("Two-or-more-finger gestures pass through cleanly and cancel active 1-finger control")
    func multiFingerPassthrough() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)
        #expect(engine.shouldSuppressSingleFingerPointer)

        // Start highlighting a top button with 1 finger
        _ = engine.process(frame: frame(0.01, [finger(0.10, 0.92, id: 1)]))
        // Second finger touches down -> immediate passthrough, cancel highlight
        let twoDown = engine.process(frame: frame(0.03, [finger(0.10, 0.92, id: 1), finger(0.50, 0.50, id: 2)]))
        #expect(twoDown.contains(.passthroughChanged(true)))
        #expect(twoDown.contains(.topButtonHighlighted(nil)))
        #expect(!engine.shouldSuppressSingleFingerPointer)

        // One finger lifts leaving 1 finger -> MUST stay in passthrough until all fingers lift
        let oneLeft = engine.process(frame: frame(0.06, [finger(0.50, 0.50, id: 2)]))
        #expect(oneLeft.isEmpty)
        #expect(engine.isMultiFingerPassthrough)
        #expect(!engine.shouldSuppressSingleFingerPointer)

        // All fingers lift -> passthrough ends, no unintended action fired
        let allUp = engine.process(frame: frame(0.08, []))
        #expect(allUp == [.passthroughChanged(false)])
        #expect(engine.shouldSuppressSingleFingerPointer)

        // Immediate stray 1-finger touch during cooldown is ignored
        let duringCooldown = engine.process(frame: frame(0.12, [finger(0.92, 0.06, id: 3)]))
        #expect(duringCooldown.isEmpty)

        // After cooldown expires, 1-finger control resumes normally
        _ = engine.process(frame: frame(0.25, []))
        let afterCooldown = engine.process(frame: frame(0.30, [finger(0.10, 0.92, id: 4)]))
        #expect(afterCooldown.contains(.topButtonHighlighted(0)))
    }

    @Test("Releasing activation modifier immediately cancels in-progress gesture without firing")
    func modifierReleaseCancelsImmediately() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)

        _ = engine.process(frame: frame(0.01, [finger(0.10, 0.92)]))
        let releaseEvents = engine.setModifierHeld(false, timestamp: 0.05)

        #expect(releaseEvents.contains(.topButtonHighlighted(nil)))
        #expect(releaseEvents.contains(.deactivated))
        #expect(!engine.shouldSuppressSingleFingerPointer)
        #expect(engine.mode == .idle)

        let triggered = releaseEvents.contains {
            if case .triggerAction = $0 { return true }
            return false
        }
        #expect(!triggered)
    }

    @Test("Pre-existing finger resting on trackpad before key press is not hijacked")
    func preExistingFingerIgnoredUntilLift() {
        let engine = GestureEngine()
        // Finger is already down while modifier is not held
        _ = engine.process(frame: frame(0.01, [finger(0.95, 0.40)]))
        _ = engine.setModifierHeld(true, timestamp: 0.02)
        #expect(!engine.shouldSuppressSingleFingerPointer)

        // Moving that same finger does not trigger volume
        let move = engine.process(frame: frame(0.05, [finger(0.95, 0.60)]))
        #expect(move.isEmpty)

        // Lift finger -> now fresh touches work normally
        _ = engine.process(frame: frame(0.08, []))
        #expect(engine.shouldSuppressSingleFingerPointer)

        _ = engine.process(frame: frame(0.10, [finger(0.95, 0.40)]))
        let freshMove = engine.process(frame: frame(0.14, [finger(0.95, 0.60)]))
        #expect(freshMove.contains { if case .volumeDelta = $0 { return true }; return false })
    }

    @Test("Top edge supports 1 to 8 configurable buttons accurately")
    func topEdgeOneToEightButtons() {
        var config = HoldpadConfig.default
        config.globalLayout.topButtons = (0..<8).map { idx in
            TopButton(title: "B\(idx)", symbol: "circle", action: .openURL("https://example.com/\(idx)"))
        }
        let engine = GestureEngine(config: config)
        engine.setModifierHeld(true, timestamp: 0.0)

        for idx in 0..<8 {
            let x = (Double(idx) + 0.5) / 8.0
            let down = engine.process(frame: frame(Double(idx) * 0.2 + 0.01, [finger(x, 0.92)]))
            #expect(down.contains(.topButtonHighlighted(idx)))
            let up = engine.process(frame: frame(Double(idx) * 0.2 + 0.05, []))
            let expectedAction = HoldpadAction.openURL("https://example.com/\(idx)")
            let fired = up.contains { event in
                if case .triggerAction(expectedAction, source: .topButton(index: idx, _)) = event {
                    return true
                }
                return false
            }
            #expect(fired)
        }
    }

    @Test("Per-app layout disables Holdpad or swaps actions dynamically")
    func perAppLayoutInGestureEngine() {
        var config = HoldpadConfig.default
        config.appOverrides = [
            AppLayoutOverride(
                bundleIdentifier: "com.example.DisabledApp",
                appName: "DisabledApp",
                disableHoldpad: true
            ),
            AppLayoutOverride(
                bundleIdentifier: "com.example.CustomApp",
                appName: "CustomApp",
                disableHoldpad: false,
                layout: PadLayout(
                    topButtons: [TopButton(title: "Custom", symbol: "star", action: .runShortcut("Deploy"))]
                )
            )
        ]

        let engine = GestureEngine(config: config)
        engine.activeBundleIdentifier = "com.example.DisabledApp"
        #expect(engine.setModifierHeld(true, timestamp: 0.0).isEmpty)
        #expect(!engine.shouldSuppressSingleFingerPointer)
        _ = engine.setModifierHeld(false, timestamp: 0.1)

        engine.activeBundleIdentifier = "com.example.CustomApp"
        #expect(engine.setModifierHeld(true, timestamp: 0.2) == [.activated])
        _ = engine.process(frame: frame(0.21, [finger(0.5, 0.92)]))
        let lift = engine.process(frame: frame(0.25, []))
        let ranShortcut = lift.contains { event in
            if case .triggerAction(.runShortcut("Deploy"), source: .topButton(index: 0, _)) = event {
                return true
            }
            return false
        }
        #expect(ranShortcut)
    }

    @Test("cancelAll immediately clears active mode and emits deactivated")
    func failSafeCancelAll() {
        let engine = GestureEngine()
        engine.setModifierHeld(true, timestamp: 0.0)
        _ = engine.process(frame: frame(0.01, [finger(0.50, 0.50)]))
        _ = engine.process(frame: frame(0.02, [finger(0.60, 0.55)]))

        let events = engine.cancelAll()
        #expect(events.contains(.strokeUpdated([])))
        #expect(events.contains(.deactivated))
        #expect(!engine.isModifierHeld)
        #expect(!engine.shouldSuppressSingleFingerPointer)
        #expect(engine.mode == .idle)
    }
}
