import CoreGraphics
import Darwin
import Foundation

/// Adjusts built-in display brightness via `dlopen` of `DisplayServices.framework`,
/// falling back to system brightness media key events when unavailable (e.g. external displays).
final class BrightnessController: @unchecked Sendable {
    static let shared = BrightnessController()

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let lock = NSLock()
    private let getBrightness: GetBrightnessFn?
    private let setBrightness: SetBrightnessFn?
    private var cachedLevel: Double = 0.5
    private var fallbackStepAccumulator: Double = 0.0

    private init() {
        var getter: GetBrightnessFn?
        var setter: SetBrightnessFn?

        if let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
            RTLD_NOW
        ) {
            if let sym = dlsym(handle, "DisplayServicesGetBrightness") {
                getter = unsafeBitCast(sym, to: GetBrightnessFn.self)
            }
            if let sym = dlsym(handle, "DisplayServicesSetBrightness") {
                setter = unsafeBitCast(sym, to: SetBrightnessFn.self)
            }
        }

        self.getBrightness = getter
        self.setBrightness = setter
        refresh()
    }

    var level: Double {
        lock.withLock { cachedLevel }
    }

    func refresh() {
        let display = Self.targetDisplayID()
        guard let getBrightness else { return }
        var value: Float = 0
        if getBrightness(display, &value) == 0 {
            lock.withLock {
                cachedLevel = Double(min(max(value, 0.0), 1.0))
            }
        }
    }

    @discardableResult
    func adjustBrightness(by delta: Double) -> Double {
        let display = Self.targetDisplayID()
        if let getBrightness, let setBrightness {
            var current: Float = Float(level)
            if getBrightness(display, &current) == 0 {
                let next = min(max(Double(current) + delta, 0.0), 1.0)
                if setBrightness(display, Float(next)) == 0 {
                    lock.withLock { cachedLevel = next }
                    return next
                }
            }
        }

        // Fallback: emit discrete brightness key events on external displays or Macs without DisplayServices.
        let (steps, newLevel): (Int, Double) = lock.withLock {
            let next = min(max(cachedLevel + delta, 0.0), 1.0)
            cachedLevel = next
            fallbackStepAccumulator += delta
            let stepSize = 1.0 / 16.0
            let count = Int(fallbackStepAccumulator / stepSize)
            if count != 0 {
                fallbackStepAccumulator -= Double(count) * stepSize
            }
            return (count, next)
        }

        if steps != 0 {
            let key: MediaKeySender.KeyType = steps > 0 ? .brightnessUp : .brightnessDown
            for _ in 0..<min(abs(steps), 4) {
                MediaKeySender.send(key)
            }
        }
        return newLevel
    }

    private static func targetDisplayID() -> CGDirectDisplayID {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return CGMainDisplayID()
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return CGMainDisplayID()
        }
        return displays.first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? CGMainDisplayID()
    }
}
