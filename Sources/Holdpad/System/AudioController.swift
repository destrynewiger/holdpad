import CoreAudio
import Foundation

/// Reads and writes macOS default output device volume and mute state via CoreAudio.
final class AudioController: @unchecked Sendable {
    static let shared = AudioController()

    /// FourCC for `kAudioHardwareServiceDeviceProperty_VirtualMainVolume` ('vmvc').
    private static let virtualMainVolumeSelector: AudioObjectPropertySelector = 0x766D_7663

    private let lock = NSLock()
    private var cachedDevice = AudioDeviceID(0)
    private var cachedVolume: Double = 0.5
    private var cachedMuted: Bool = false

    private init() {
        refresh()
    }

    var volume: Double {
        lock.withLock { cachedVolume }
    }

    var isMuted: Bool {
        lock.withLock { cachedMuted }
    }

    func refresh() {
        let device = defaultOutputDevice()
        guard device != 0 else { return }
        let readVol = readVolume(device: device)
        let readMut = readMute(device: device)
        lock.withLock {
            cachedDevice = device
            if let readVol { cachedVolume = Double(readVol) }
            if let readMut { cachedMuted = readMut }
        }
    }

    @discardableResult
    func adjustVolume(by delta: Double) -> (level: Double, muted: Bool) {
        refresh()
        let next = min(max(volume + delta, 0.0), 1.0)
        setVolume(next)
        return (volume, isMuted)
    }

    func setVolume(_ level: Double) {
        let clamped = Float(min(max(level, 0.0), 1.0))
        let device = activeOutputDevice()
        guard device != 0 else { return }

        if clamped > 0 && isMuted {
            writeMute(device: device, muted: false)
            lock.withLock { cachedMuted = false }
        }

        if writeVolume(device: device, value: clamped) {
            lock.withLock { cachedVolume = Double(clamped) }
        }
    }

    @discardableResult
    func toggleMute() -> Bool {
        refresh()
        let device = activeOutputDevice()
        guard device != 0 else {
            MediaKeySender.send(.mute)
            return !isMuted
        }
        let target = !isMuted
        if writeMute(device: device, muted: target) {
            lock.withLock { cachedMuted = target }
            return target
        }
        MediaKeySender.send(.mute)
        return target
    }

    // MARK: - CoreAudio Internals

    private func activeOutputDevice() -> AudioDeviceID {
        let cached = lock.withLock { cachedDevice }
        if cached != 0, deviceIsAlive(cached) {
            return cached
        }
        let device = defaultOutputDevice()
        lock.withLock { cachedDevice = device }
        return device
    }

    private func defaultOutputDevice() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &device
        )
        return status == noErr ? device : 0
    }

    private func deviceIsAlive(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsAlive,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var alive: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &alive)
        return status == noErr && alive != 0
    }

    private func volumeAddresses(device: AudioDeviceID) -> [AudioObjectPropertyAddress] {
        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(mSelector: Self.virtualMainVolumeSelector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: Self.virtualMainVolumeSelector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioObjectPropertyScopeOutput, mElement: 1),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioObjectPropertyScopeOutput, mElement: 2)
        ]
        return candidates.filter { addr in
            var copy = addr
            return AudioObjectHasProperty(device, &copy) && isSettable(device, &copy)
        }
    }

    private func readVolume(device: AudioDeviceID) -> Float? {
        for var address in volumeAddresses(device: device) {
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr {
                return value
            }
        }
        return nil
    }

    @discardableResult
    private func writeVolume(device: AudioDeviceID, value: Float) -> Bool {
        var wrote = false
        for var address in volumeAddresses(device: device) {
            var payload = value
            if AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &payload) == noErr {
                wrote = true
            }
        }
        return wrote
    }

    private func muteAddresses(device: AudioDeviceID) -> [AudioObjectPropertyAddress] {
        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput, mElement: 1),
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput, mElement: 2)
        ]
        return candidates.filter { addr in
            var copy = addr
            return AudioObjectHasProperty(device, &copy) && isSettable(device, &copy)
        }
    }

    private func readMute(device: AudioDeviceID) -> Bool? {
        for var address in muteAddresses(device: device) {
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr {
                return value != 0
            }
        }
        return nil
    }

    @discardableResult
    private func writeMute(device: AudioDeviceID, muted: Bool) -> Bool {
        var wrote = false
        for var address in muteAddresses(device: device) {
            var value: UInt32 = muted ? 1 : 0
            if AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
                wrote = true
            }
        }
        return wrote
    }

    private func isSettable(_ device: AudioDeviceID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        var settable = DarwinBoolean(false)
        let status = AudioObjectIsPropertySettable(device, &address, &settable)
        return status == noErr && settable.boolValue
    }
}
