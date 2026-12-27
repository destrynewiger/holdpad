import Foundation

/// A 2D point in normalized trackpad coordinates (`x` in `0...1` left-to-right, `y` in `0...1` bottom-to-top).
public struct Point2D: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: Point2D) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// A single finger contact reported by the trackpad.
public struct TouchContact: Equatable, Sendable {
    public let id: Int32
    public let position: Point2D
    public let isTouching: Bool

    public init(id: Int32, x: Double, y: Double, isTouching: Bool = true) {
        self.id = id
        self.position = Point2D(
            x: min(max(x, 0.0), 1.0),
            y: min(max(y, 0.0), 1.0)
        )
        self.isTouching = isTouching
    }
}

/// A timestamped snapshot of all contacts on the trackpad surface.
public struct TouchFrame: Equatable, Sendable {
    public let timestamp: Double
    public let contacts: [TouchContact]

    public init(timestamp: Double, contacts: [TouchContact]) {
        self.timestamp = timestamp
        self.contacts = contacts
    }

    public var touchingContacts: [TouchContact] {
        contacts.filter(\.isTouching)
    }
}

/// The four corners of the trackpad.
public enum CornerPosition: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Sendable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topLeft: "Top Left"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomRight: "Bottom Right"
        }
    }
}

/// Logical control surface zones on the trackpad.
public enum TrackpadZone: Equatable, Sendable {
    case topEdge
    case bottomEdge
    case leftEdge
    case rightEdge
    case center
    case corner(CornerPosition)
}

/// Media skip direction on the bottom edge.
public enum MediaSkipDirection: String, Equatable, Sendable {
    case backward
    case forward

    public var displayName: String {
        switch self {
        case .backward: "Previous"
        case .forward: "Next"
        }
    }
}
