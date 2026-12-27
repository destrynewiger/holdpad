import AppKit
import CoreFoundation
import Darwin
import Foundation
import HoldpadCore
import IOKit

/// Metadata describing an attached Apple multitouch trackpad.
public struct TrackpadDeviceInfo: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public let isBuiltIn: Bool
    public let widthMM: Double
    public let heightMM: Double

    public var displayName: String {
        isBuiltIn ? "Built-in Trackpad" : "Magic Trackpad"
    }
}

/// Manages raw multitouch frames from built-in MacBook trackpads and external Magic Trackpads
/// via `dlopen` of Apple's `MultitouchSupport.framework`, with IOKit hot-plug notifications,
/// sleep/wake safety, and direct trackpad haptic actuation.
///
/// If no trackpad is present (e.g. a Mac mini without a Magic Trackpad), stays cleanly idle
/// with zero errors and attaches automatically if a trackpad is later connected.
final class MultitouchManager: @unchecked Sendable {
    static let shared = MultitouchManager()

    /// Fired on the main queue for every normalized touch frame.
    var onFrame: (@Sendable (TouchFrame) -> Void)?

    /// Fired synchronously on the multitouch thread when the number of touching fingers changes.
    /// Used by `EventInterceptor` for zero-latency 2+ finger passthrough.
    var onRawTouchingCountChanged: (@Sendable (Int) -> Void)?

    /// Fired on the main queue when the list of connected trackpads changes.
    var onDevicesChanged: (@Sendable ([TrackpadDeviceInfo]) -> Void)?

    // MARK: - Private Framework C Types

    private typealias MTDeviceRef = UnsafeMutableRawPointer

    // Returning Int32 (0) is required so macOS continues processing system multi-finger gestures.
    private typealias MTFrameCallback = @convention(c) (
        MTDeviceRef?,
        UnsafeMutableRawPointer?,
        Int32,
        Double,
        Int32
    ) -> Int32

    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias CreateDefaultFn = @convention(c) () -> MTDeviceRef?
    private typealias RegisterFn = @convention(c) (MTDeviceRef, MTFrameCallback) -> Void
    private typealias UnregisterFn = @convention(c) (MTDeviceRef, MTFrameCallback) -> Void
    private typealias StartFn = @convention(c) (MTDeviceRef, Int32) -> Int32
    private typealias StopFn = @convention(c) (MTDeviceRef) -> Int32
    private typealias BuiltInFn = @convention(c) (MTDeviceRef) -> Bool
    private typealias SurfaceDimFn = @convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    private typealias DeviceIDFn = @convention(c) (MTDeviceRef, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias ActuatorCreateFn = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias ActuatorOpenFn = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuatorActuateFn = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private struct Library {
        let createList: CreateListFn?
        let createDefault: CreateDefaultFn?
        let register: RegisterFn
        let unregister: UnregisterFn?
        let start: StartFn
        let stop: StopFn?
        let isBuiltIn: BuiltInFn?
        let surfaceDimensions: SurfaceDimFn?
        let deviceID: DeviceIDFn?
        let actuatorCreate: ActuatorCreateFn?
        let actuatorOpen: ActuatorOpenFn?
        let actuatorActuate: ActuatorActuateFn?

        init?() {
            let paths = [
                "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                "/System/Library/PrivateFrameworks/MultitouchSupport.framework/Versions/A/MultitouchSupport",
                "/System/Library/PrivateFrameworks/MultitouchSupport.framework/Versions/Current/MultitouchSupport"
            ]
            var opened: UnsafeMutableRawPointer?
            for path in paths {
                if let handle = dlopen(path, RTLD_NOW) {
                    opened = handle
                    break
                }
            }
            guard let handle = opened,
                  let regSym = dlsym(handle, "MTRegisterContactFrameCallback"),
                  let startSym = dlsym(handle, "MTDeviceStart") else {
                return nil
            }

            self.register = unsafeBitCast(regSym, to: RegisterFn.self)
            self.start = unsafeBitCast(startSym, to: StartFn.self)
            self.createList = dlsym(handle, "MTDeviceCreateList").map { unsafeBitCast($0, to: CreateListFn.self) }
            self.createDefault = dlsym(handle, "MTDeviceCreateDefault").map { unsafeBitCast($0, to: CreateDefaultFn.self) }
            self.unregister = dlsym(handle, "MTUnregisterContactFrameCallback").map { unsafeBitCast($0, to: UnregisterFn.self) }
            self.stop = dlsym(handle, "MTDeviceStop").map { unsafeBitCast($0, to: StopFn.self) }
            self.isBuiltIn = dlsym(handle, "MTDeviceIsBuiltIn").map { unsafeBitCast($0, to: BuiltInFn.self) }
            self.surfaceDimensions = dlsym(handle, "MTDeviceGetSensorSurfaceDimensions").map { unsafeBitCast($0, to: SurfaceDimFn.self) }
            self.deviceID = dlsym(handle, "MTDeviceGetDeviceID").map { unsafeBitCast($0, to: DeviceIDFn.self) }
            self.actuatorCreate = dlsym(handle, "MTActuatorCreateFromDeviceID").map { unsafeBitCast($0, to: ActuatorCreateFn.self) }
            self.actuatorOpen = dlsym(handle, "MTActuatorOpen").map { unsafeBitCast($0, to: ActuatorOpenFn.self) }
            self.actuatorActuate = dlsym(handle, "MTActuatorActuate").map { unsafeBitCast($0, to: ActuatorActuateFn.self) }
        }
    }

    // MARK: - State

    private let library = Library()
    private let lock = NSLock()

    private var retainedList: CFArray?
    private var devices: [MTDeviceRef] = []
    private var deviceInfos: [TrackpadDeviceInfo] = []
    private var actuators: [MTDeviceRef: CFTypeRef] = [:]
    private var lastActiveDevice: MTDeviceRef?
    private var activeOwnerDevice: MTDeviceRef?
    private var lastReportedTouchingCount: Int = 0
    private var isAsleep: Bool = false
    private var pendingRescanAfterWake: Bool = false
    private var rescanScheduled: Bool = false

    private var ioNotificationPort: IONotificationPortRef?
    private var ioIterators: [io_iterator_t] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    /// Current connected trackpads (empty on a Mac mini with no Magic Trackpad).
    var connectedDevices: [TrackpadDeviceInfo] {
        lock.withLock { deviceInfos }
    }

    var isFrameworkAvailable: Bool {
        library != nil
    }

    private static let frameCallback: MTFrameCallback = { device, data, count, timestamp, _ in
        if let device {
            MultitouchManager.shared.handleRawFrame(device: device, data: data, count: Int(count), timestamp: timestamp)
        }
        return 0
    }

    private init() {}

    // MARK: - Lifecycle

    func start() {
        installHotplugWatchers()
        installSleepWakeObservers()
        rescanDevices()
    }

    func stop() {
        tearDownDevices()
        removeHotplugWatchers()
        removeSleepWakeObservers()
    }

    func rescanDevices() {
        let sleeping = lock.withLock { isAsleep }
        if sleeping {
            lock.withLock { pendingRescanAfterWake = true }
            return
        }

        tearDownDevices()

        guard let lib = library else {
            notifyDevicesChanged([])
            return
        }

        var foundRefs: [MTDeviceRef] = []
        var foundInfos: [TrackpadDeviceInfo] = []
        var newRetainedList: CFArray?

        if let createList = lib.createList, let cfList = createList()?.takeRetainedValue() {
            newRetainedList = cfList
            let count = CFArrayGetCount(cfList)
            for idx in 0..<count {
                guard let raw = CFArrayGetValueAtIndex(cfList, idx) else { continue }
                let dev = UnsafeMutableRawPointer(mutating: raw)

                var w: Int32 = 0
                var h: Int32 = 0
                _ = lib.surfaceDimensions?(dev, &w, &h)
                let builtIn = lib.isBuiltIn?(dev) ?? false

                // Exclude Touch Bar (short strip) and Magic Mouse (narrower than tall).
                // Keep both built-in MacBook trackpads and external Magic Trackpads.
                let isTrackpadGeometry = (h > 3000 && w > h) || (w == 0 && h == 0 && builtIn)
                guard isTrackpadGeometry else { continue }

                var devID: UInt64 = UInt64(bitPattern: Int64(Int(bitPattern: dev)))
                _ = lib.deviceID?(dev, &devID)

                foundRefs.append(dev)
                foundInfos.append(TrackpadDeviceInfo(
                    id: devID,
                    isBuiltIn: builtIn,
                    widthMM: Double(w) / 100.0,
                    heightMM: Double(h) / 100.0
                ))
            }
        } else if let createDefault = lib.createDefault, let dev = createDefault() {
            var devID: UInt64 = 0
            _ = lib.deviceID?(dev, &devID)
            let builtIn = lib.isBuiltIn?(dev) ?? true
            foundRefs.append(dev)
            foundInfos.append(TrackpadDeviceInfo(id: devID, isBuiltIn: builtIn, widthMM: 130, heightMM: 80))
        }

        var newActuators: [MTDeviceRef: CFTypeRef] = [:]
        for (idx, dev) in foundRefs.enumerated() {
            lib.register(dev, Self.frameCallback)
            _ = lib.start(dev, 0)

            let devID = foundInfos[idx].id
            if let actuator = lib.actuatorCreate?(devID)?.takeRetainedValue(),
               lib.actuatorOpen?(actuator) == 0 {
                newActuators[dev] = actuator
            }
        }

        lock.withLock {
            retainedList = newRetainedList
            devices = foundRefs
            deviceInfos = foundInfos
            actuators = newActuators
            lastActiveDevice = foundRefs.first
            activeOwnerDevice = nil
            lastReportedTouchingCount = 0
        }

        notifyDevicesChanged(foundInfos)
    }

    private func tearDownDevices() {
        let oldDevices: [MTDeviceRef] = lock.withLock {
            let current = devices
            devices = []
            deviceInfos = []
            actuators = [:]
            retainedList = nil
            lastActiveDevice = nil
            activeOwnerDevice = nil
            lastReportedTouchingCount = 0
            return current
        }

        guard let lib = library else { return }
        for dev in oldDevices {
            lib.unregister?(dev, Self.frameCallback)
            _ = lib.stop?(dev)
        }
    }

    // MARK: - Direct Trackpad Haptics

    /// Fires a crisp haptic click directly on the active Force Touch / Magic Trackpad actuator.
    /// Returns `true` if handled via MTActuator, `false` if caller should fall back to AppKit haptics.
    @discardableResult
    func actuateHaptic(actuationID: Int32) -> Bool {
        guard let lib = library, let actuate = lib.actuatorActuate else { return false }
        let actuator: CFTypeRef? = lock.withLock {
            if let active = lastActiveDevice, let act = actuators[active] {
                return act
            }
            return actuators.values.first
        }
        guard let actuator else { return false }
        return actuate(actuator, actuationID, 0, 0, 0) == 0
    }

    // MARK: - Frame Handling

    // Verified 64-bit Apple Silicon / x86_64 layout of MultitouchSupport MTTouch (96 bytes):
    // offset 16: Int32 identifier
    // offset 20: Int32 state (3 = MakeTouch, 4 = Touching)
    // offset 32: Float normalizedPosition.x
    // offset 36: Float normalizedPosition.y
    private static let touchRecordStride = 96
    private static let maxValidContacts = 32

    private func handleRawFrame(
        device: MTDeviceRef,
        data: UnsafeMutableRawPointer?,
        count: Int,
        timestamp: Double
    ) {
        var contacts: [TouchContact] = []
        var touchingCount = 0

        if let data, count > 0 {
            let clampedCount = min(count, Self.maxValidContacts)
            contacts.reserveCapacity(clampedCount)

            for i in 0..<clampedCount {
                let ptr = data + i * Self.touchRecordStride
                let identifier = ptr.load(fromByteOffset: 16, as: Int32.self)
                let state = ptr.load(fromByteOffset: 20, as: Int32.self)
                let x = Double(ptr.load(fromByteOffset: 32, as: Float.self))
                let y = Double(ptr.load(fromByteOffset: 36, as: Float.self))

                guard x.isFinite, y.isFinite, x > -0.25, x < 1.25, y > -0.25, y < 1.25 else {
                    continue
                }

                let isTouching = (state == 3 || state == 4)
                if isTouching {
                    touchingCount += 1
                }
                contacts.append(TouchContact(id: identifier, x: x, y: y, isTouching: isTouching))
            }
        }

        // Arbitrate when multiple trackpads (built-in + Magic Trackpad) are attached simultaneously.
        let (shouldEmit, countChanged, rawCountCb, frameCb): (Bool, Bool, (@Sendable (Int) -> Void)?, (@Sendable (TouchFrame) -> Void)?) = lock.withLock {
            if let owner = activeOwnerDevice, owner != device {
                return (false, false, nil, nil)
            }
            if touchingCount > 0 {
                activeOwnerDevice = device
                lastActiveDevice = device
            } else if activeOwnerDevice == device {
                activeOwnerDevice = nil
            }

            let changed = touchingCount != lastReportedTouchingCount
            lastReportedTouchingCount = touchingCount
            return (true, changed, onRawTouchingCountChanged, onFrame)
        }

        guard shouldEmit else { return }

        if countChanged {
            rawCountCb?(touchingCount)
        }

        if let frameCb {
            let frame = TouchFrame(timestamp: timestamp, contacts: contacts)
            DispatchQueue.main.async {
                frameCb(frame)
            }
        }
    }

    // MARK: - Hot-Plugging & Sleep/Wake

    private func installHotplugWatchers() {
        guard ioNotificationPort == nil,
              let port = IONotificationPortCreate(kIOMainPortDefault) else {
            return
        }
        ioNotificationPort = port
        IONotificationPortSetDispatchQueue(port, .main)

        let callback: IOServiceMatchingCallback = { _, iterator in
            while case let service = IOIteratorNext(iterator), service != 0 {
                IOObjectRelease(service)
            }
            MultitouchManager.shared.scheduleRescan()
        }

        for notificationKind in [kIOMatchedNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port,
                notificationKind,
                IOServiceMatching("AppleMultitouchDevice"),
                callback,
                nil,
                &iterator
            )
            if result == KERN_SUCCESS {
                // Drain initial iterator to arm notifications.
                while case let service = IOIteratorNext(iterator), service != 0 {
                    IOObjectRelease(service)
                }
                ioIterators.append(iterator)
            }
        }
    }

    private func removeHotplugWatchers() {
        for iterator in ioIterators {
            IOObjectRelease(iterator)
        }
        ioIterators = []
        if let port = ioNotificationPort {
            IONotificationPortDestroy(port)
            ioNotificationPort = nil
        }
    }

    private func scheduleRescan() {
        let alreadyScheduled: Bool = lock.withLock {
            if rescanScheduled { return true }
            rescanScheduled = true
            return false
        }
        guard !alreadyScheduled else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.rescanScheduled = false }
            self.rescanDevices()
        }
    }

    private func installSleepWakeObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter

        let sleepObs = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.lock.withLock { self?.isAsleep = true }
        }

        let wakeObs = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.lock.withLock {
                self.isAsleep = false
                self.pendingRescanAfterWake = false
            }
            self.scheduleRescan()
        }

        workspaceObservers = [sleepObs, wakeObs]
    }

    private func removeSleepWakeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            center.removeObserver(obs)
        }
        workspaceObservers = []
    }

    private func notifyDevicesChanged(_ infos: [TrackpadDeviceInfo]) {
        let cb = lock.withLock { onDevicesChanged }
        DispatchQueue.main.async {
            cb?(infos)
        }
    }
}
