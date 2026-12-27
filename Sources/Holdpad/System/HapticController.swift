import AppKit
import Foundation
import HoldpadCore

/// Plays tactile haptic ticks on Force Touch / Magic Trackpads via direct actuator API,
/// falling back gracefully to AppKit's `NSHapticFeedbackManager`.
enum HapticController {
    static func perform(_ tick: HapticTick, enabled: Bool) {
        guard enabled else { return }

        let actuationID: Int32 = switch tick {
        case .step:      3 // Light alignment click
        case .selection: 4 // Crisp selection tick
        case .action:    6 // Firm confirmation click
        }

        if MultitouchManager.shared.actuateHaptic(actuationID: actuationID) {
            return
        }

        guard !MultitouchManager.shared.connectedDevices.isEmpty else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern = switch tick {
        case .step:      .levelChange
        case .selection: .alignment
        case .action:    .generic
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
