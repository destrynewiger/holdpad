import AppKit
import CoreGraphics
import Foundation

/// Posts macOS HID media/system key events (`NX_KEYTYPE_*`).
enum MediaKeySender {
    enum KeyType: Int32 {
        case soundUp        = 0
        case soundDown      = 1
        case brightnessUp   = 2
        case brightnessDown = 3
        case mute           = 7
        case playPause      = 16
        case nextTrack      = 17
        case previousTrack  = 18
    }

    static func send(_ key: KeyType) {
        post(key: key, down: true)
        post(key: key, down: false)
    }

    private static func post(key: KeyType, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = Int((key.rawValue << 16) | (down ? 0xA00 : 0xB00))

        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ), let cgEvent = event.cgEvent else {
            return
        }

        cgEvent.setIntegerValueField(.eventSourceUserData, value: EventInterceptor.syntheticEventTag)
        cgEvent.post(tap: .cghidEventTap)
    }
}
