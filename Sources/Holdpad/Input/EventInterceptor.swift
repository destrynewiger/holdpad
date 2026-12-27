import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import HoldpadCore

/// Fail-safe `CGEventTap` that observes ONLY the activation modifier key (never keystrokes)
/// and suppresses 1-finger pointer moves/clicks while active, passing 2+ finger gestures through.
///
/// Fail-safe guarantees:
/// - Never calls `CGAssociateMouseAndMouseCursorPosition(false)` or hides the cursor permanently,
///   so a crash immediately restores normal input as the kernel destroys the Mach port.
/// - While active, a watchdog verifies both Accessibility permission and live modifier key state
///   every 150ms, automatically releasing suppression if permission is revoked or a release event
///   was missed (e.g. secure input, sleep, fast user switch).
final class EventInterceptor: @unchecked Sendable {
    /// Synthetic event tag so Holdpad never intercepts its own posted events.
    static let syntheticEventTag: Int64 = 0x484F_4C44 // "HOLD"

    /// Called on the main queue whenever activation modifier state changes.
    var onModifierStateChanged: (@Sendable (Bool) -> Void)?

    /// Called on the main queue whenever Accessibility / tap readiness changes.
    var onAccessibilityChanged: (@Sendable (Bool) -> Void)?

    private let lock = NSLock()
    private var activationModifier: ActivationModifier = .rightCommand
    private var isEnabled: Bool = true
    private var isDisabledForApp: Bool = false
    private var isModifierHeld: Bool = false
    private var isMultiFingerPassthrough: Bool = false
    private var isTapActive: Bool = false
    private var anchorPoint: CGPoint?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var activeWatchdogTimer: DispatchSourceTimer?
    private var permissionPollTimer: DispatchSourceTimer?
    private var workspaceObservers: [NSObjectProtocol] = []

    var hasActiveTap: Bool {
        lock.withLock { isTapActive }
    }

    init() {}

    // MARK: - Configuration

    func updateConfiguration(
        modifier: ActivationModifier,
        isEnabled: Bool,
        isDisabledForApp: Bool
    ) {
        let shouldDeactivate: Bool = lock.withLock {
            let changedModifier = activationModifier != modifier
            activationModifier = modifier
            self.isEnabled = isEnabled
            self.isDisabledForApp = isDisabledForApp
            if (!isEnabled || isDisabledForApp || changedModifier) && isModifierHeld {
                isModifierHeld = false
                anchorPoint = nil
                return true
            }
            return false
        }

        if shouldDeactivate {
            stopActiveWatchdog()
            notifyModifierChanged(false)
        }
    }

    /// Updated synchronously from `MultitouchManager` on the touch thread for zero-latency passthrough.
    func updateRawTouchingCount(_ count: Int) {
        lock.withLock {
            if count >= 2 {
                isMultiFingerPassthrough = true
                anchorPoint = nil
            } else if count == 0 {
                isMultiFingerPassthrough = false
            }
        }
    }

    // MARK: - Lifecycle

    func start() {
        stop()
        installSystemSafetyObservers()

        if installEventTap() {
            notifyAccessibilityChanged(true)
        } else {
            notifyAccessibilityChanged(false)
            startPermissionPollTimer()
        }
    }

    func stop() {
        emergencyDeactivate()
        stopPermissionPollTimer()
        removeSystemSafetyObservers()
        tearDownEventTap()
    }

    /// Immediately cancels all active capture and restores normal input.
    func emergencyDeactivate() {
        let wasHeld: Bool = lock.withLock {
            let previous = isModifierHeld
            isModifierHeld = false
            isMultiFingerPassthrough = false
            anchorPoint = nil
            return previous
        }
        stopActiveWatchdog()
        if wasHeld {
            notifyModifierChanged(false)
        }
    }

    // MARK: - Event Tap Setup

    @discardableResult
    private func installEventTap() -> Bool {
        guard AXIsProcessTrusted() else {
            lock.withLock { isTapActive = false }
            return false
        }

        // Observe ONLY flagsChanged + 1-finger left-button / move events.
        // Intentionally omit keyDown/keyUp (no keystroke logging) and omit scrollWheel/rightMouse
        // so 2-finger scroll, secondary click, and trackpad gestures always pass straight through.
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let interceptor = Unmanaged<EventInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
            return interceptor.handleEvent(type: type, event: event)
        }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            lock.withLock { isTapActive = false }
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        lock.withLock {
            eventTap = tap
            runLoopSource = source
            isTapActive = true
        }
        return true
    }

    private func tearDownEventTap() {
        let (tap, source): (CFMachPort?, CFRunLoopSource?) = lock.withLock {
            let t = eventTap
            let s = runLoopSource
            eventTap = nil
            runLoopSource = nil
            isTapActive = false
            return (t, s)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
    }

    // MARK: - Event Callback

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Handle macOS tap disable notifications fail-safely.
        if type == .tapDisabledByUserInput {
            emergencyDeactivate()
            return Unmanaged.passUnretained(event)
        }
        if type == .tapDisabledByTimeout {
            emergencyDeactivate()
            if let tap = lock.withLock({ eventTap }), AXIsProcessTrusted() {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Never intercept synthetic events posted by Holdpad itself.
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        if type == .flagsChanged {
            let rawFlags = event.flags.rawValue
            let transition: Bool? = lock.withLock {
                guard isEnabled, !isDisabledForApp else {
                    if isModifierHeld {
                        isModifierHeld = false
                        anchorPoint = nil
                        return false
                    }
                    return nil
                }

                let nowHeld = activationModifier.isHeld(in: rawFlags)
                guard nowHeld != isModifierHeld else { return nil }
                isModifierHeld = nowHeld
                if nowHeld {
                    anchorPoint = event.location
                } else {
                    anchorPoint = nil
                    isMultiFingerPassthrough = false
                }
                return nowHeld
            }

            if let newHeld = transition {
                if newHeld {
                    startActiveWatchdog()
                } else {
                    stopActiveWatchdog()
                }
                notifyModifierChanged(newHeld)
            }
            return Unmanaged.passUnretained(event)
        }

        // Pointer suppression while active and not in 2+ finger passthrough.
        let (shouldSuppress, anchor): (Bool, CGPoint?) = lock.withLock {
            guard isEnabled, !isDisabledForApp, isModifierHeld, !isMultiFingerPassthrough else {
                return (false, nil)
            }
            if anchorPoint == nil {
                anchorPoint = event.location
            }
            return (true, anchorPoint)
        }

        guard shouldSuppress else {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .mouseMoved, .leftMouseDragged:
            if let anchor {
                CGWarpMouseCursorPosition(anchor)
            }
            return nil
        case .leftMouseDown, .leftMouseUp:
            if let anchor {
                CGWarpMouseCursorPosition(anchor)
            }
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Fail-Safe Watchdogs

    private func startActiveWatchdog() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.activeWatchdogTimer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + .milliseconds(150), repeating: .milliseconds(150))
            timer.setEventHandler { [weak self] in
                self?.checkSafetyInvariant()
            }
            self.activeWatchdogTimer = timer
            timer.resume()
        }
    }

    private func stopActiveWatchdog() {
        DispatchQueue.main.async { [weak self] in
            self?.activeWatchdogTimer?.cancel()
            self?.activeWatchdogTimer = nil
        }
    }

    private func checkSafetyInvariant() {
        if !AXIsProcessTrusted() {
            emergencyDeactivate()
            tearDownEventTap()
            notifyAccessibilityChanged(false)
            startPermissionPollTimer()
            return
        }

        let (modifier, held): (ActivationModifier, Bool) = lock.withLock {
            (activationModifier, isModifierHeld)
        }
        guard held else {
            stopActiveWatchdog()
            return
        }

        let currentFlags = CGEventSource.flagsState(.combinedSessionState).rawValue
        if !modifier.isHeld(in: currentFlags) {
            emergencyDeactivate()
        }
    }

    private func startPermissionPollTimer() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.permissionPollTimer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2))
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                if AXIsProcessTrusted(), self.installEventTap() {
                    self.stopPermissionPollTimer()
                    self.notifyAccessibilityChanged(true)
                }
            }
            self.permissionPollTimer = timer
            timer.resume()
        }
    }

    private func stopPermissionPollTimer() {
        DispatchQueue.main.async { [weak self] in
            self?.permissionPollTimer?.cancel()
            self?.permissionPollTimer = nil
        }
    }

    private func installSystemSafetyObservers() {
        guard workspaceObservers.isEmpty else { return }
        let wsCenter = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification
        ]
        workspaceObservers = names.map { name in
            wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.emergencyDeactivate()
            }
        }
    }

    private func removeSystemSafetyObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsCenter.removeObserver(obs)
        }
        workspaceObservers = []
    }

    private func notifyModifierChanged(_ held: Bool) {
        let cb = lock.withLock { onModifierStateChanged }
        DispatchQueue.main.async {
            cb?(held)
        }
    }

    private func notifyAccessibilityChanged(_ granted: Bool) {
        let cb = lock.withLock { onAccessibilityChanged }
        DispatchQueue.main.async {
            cb?(granted)
        }
    }
}
