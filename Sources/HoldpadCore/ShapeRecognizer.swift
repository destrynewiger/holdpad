import Foundation

/// A named shape template and the action it triggers when drawn in the center zone.
public struct ShapeBinding: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var points: [Point2D]
    public var action: HoldpadAction
    public var isBuiltIn: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        symbol: String = "scribble",
        points: [Point2D],
        action: HoldpadAction,
        isBuiltIn: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.points = points
        self.action = action
        self.isBuiltIn = isBuiltIn
        self.isEnabled = isEnabled
    }
}

/// Result of matching a drawn stroke against registered shape bindings.
public struct ShapeMatch: Equatable, Sendable {
    public let binding: ShapeBinding
    public let score: Double

    public init(binding: ShapeBinding, score: Double) {
        self.binding = binding
        self.score = score
    }
}

/// Orientation-preserving $1 unistroke recognizer tuned for trackpad drawing.
///
/// Uses resampling, aspect-preserving scale normalization into a unit square,
/// centroid translation, and bounded golden-section angular search (±30°) so
/// directional gestures like `V` and `^` remain distinct while tolerating natural
/// hand tilt.
public enum ShapeRecognizer {
    public static let sampleCount = 64
    public static let squareSize: Double = 250.0
    public static let maxAngleRange: Double = .pi / 6.0   // ±30 degrees
    public static let anglePrecision: Double = .pi / 90.0 // 2 degrees
    private static let phi: Double = 0.5 * (-1.0 + 5.0.squareRoot())

    /// Recognizes `rawPoints` against enabled `bindings` that have non-`.none` actions.
    public static func recognize(
        points rawPoints: [Point2D],
        against bindings: [ShapeBinding],
        minScore: Double = 0.72
    ) -> ShapeMatch? {
        guard rawPoints.count >= 4, pathLength(rawPoints) >= 0.05 else {
            return nil
        }
        let candidate = normalize(rawPoints)
        let halfDiagonal = 0.5 * (squareSize * squareSize + squareSize * squareSize).squareRoot()

        var bestBinding: ShapeBinding?
        var bestDistance = Double.infinity

        for binding in bindings where binding.isEnabled && !binding.action.isNone {
            guard binding.points.count >= 2 else { continue }
            let template = normalize(binding.points)
            let distance = distanceAtBestAngle(
                points: candidate,
                template: template,
                fromAngle: -maxAngleRange,
                toAngle: maxAngleRange,
                threshold: anglePrecision
            )
            if distance < bestDistance {
                bestDistance = distance
                bestBinding = binding
            }
        }

        guard let matched = bestBinding else { return nil }
        let score = max(0.0, 1.0 - bestDistance / halfDiagonal)
        guard score >= minScore else { return nil }
        return ShapeMatch(binding: matched, score: score)
    }

    /// Computes total Euclidean length of a polyline.
    public static func pathLength(_ points: [Point2D]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for i in 1..<points.count {
            total += points[i - 1].distance(to: points[i])
        }
        return total
    }

    /// Resamples a polyline to `n` evenly spaced points.
    public static func resample(_ input: [Point2D], to n: Int = sampleCount) -> [Point2D] {
        guard !input.isEmpty else { return [] }
        guard input.count >= 2, n >= 2 else { return Array(repeating: input[0], count: max(1, n)) }

        let totalLength = pathLength(input)
        guard totalLength > 1e-6 else {
            return Array(repeating: input[0], count: n)
        }

        let interval = totalLength / Double(n - 1)
        var points = input
        var resampled: [Point2D] = [points[0]]
        var accumulated = 0.0
        var i = 1

        while i < points.count {
            let d = points[i - 1].distance(to: points[i])
            if accumulated + d >= interval, d > 1e-9 {
                let t = (interval - accumulated) / d
                let q = Point2D(
                    x: points[i - 1].x + t * (points[i].x - points[i - 1].x),
                    y: points[i - 1].y + t * (points[i].y - points[i - 1].y)
                )
                resampled.append(q)
                points.insert(q, at: i)
                accumulated = 0.0
            } else {
                accumulated += d
            }
            i += 1
        }

        while resampled.count < n {
            resampled.append(input[input.count - 1])
        }
        if resampled.count > n {
            resampled = Array(resampled.prefix(n))
        }
        return resampled
    }

    /// Normalizes a stroke for matching: resample, translate to centroid, and uniformly scale.
    public static func normalize(_ rawPoints: [Point2D]) -> [Point2D] {
        let resampled = resample(rawPoints, to: sampleCount)
        let centered = translateToOrigin(resampled)
        return scaleUniformly(centered, size: squareSize)
    }

    /// Normalizes a recorded stroke into `0...1` unit coordinates for storage & thumbnail preview.
    public static func normalizeForStorage(_ rawPoints: [Point2D]) -> [Point2D] {
        let resampled = resample(rawPoints, to: sampleCount)
        guard let bounds = boundingBox(resampled) else { return resampled }
        let span = max(bounds.width, bounds.height, 1e-6)
        let offsetX = (span - bounds.width) * 0.5
        let offsetY = (span - bounds.height) * 0.5
        return resampled.map { p in
            Point2D(
                x: (p.x - bounds.minX + offsetX) / span,
                y: (p.y - bounds.minY + offsetY) / span
            )
        }
    }

    // MARK: - Internal Geometry

    private struct Bounds {
        let minX: Double
        let maxX: Double
        let minY: Double
        let maxY: Double
        var width: Double { maxX - minX }
        var height: Double { maxY - minY }
    }

    private static func boundingBox(_ points: [Point2D]) -> Bounds? {
        guard let first = points.first else { return nil }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in points {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        return Bounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    private static func centroid(_ points: [Point2D]) -> Point2D {
        guard !points.isEmpty else { return Point2D(x: 0, y: 0) }
        var sumX = 0.0
        var sumY = 0.0
        for p in points {
            sumX += p.x
            sumY += p.y
        }
        let inv = 1.0 / Double(points.count)
        return Point2D(x: sumX * inv, y: sumY * inv)
    }

    private static func translateToOrigin(_ points: [Point2D]) -> [Point2D] {
        let c = centroid(points)
        return points.map { Point2D(x: $0.x - c.x, y: $0.y - c.y) }
    }

    private static func scaleUniformly(_ points: [Point2D], size: Double) -> [Point2D] {
        guard let bounds = boundingBox(points) else { return points }
        let span = max(bounds.width, bounds.height)
        guard span > 1e-6 else { return points }
        let factor = size / span
        return points.map { Point2D(x: $0.x * factor, y: $0.y * factor) }
    }

    private static func rotate(_ points: [Point2D], by radians: Double) -> [Point2D] {
        let cosA = cos(radians)
        let sinA = sin(radians)
        return points.map { p in
            Point2D(
                x: p.x * cosA - p.y * sinA,
                y: p.x * sinA + p.y * cosA
            )
        }
    }

    private static func pathDistance(_ a: [Point2D], _ b: [Point2D]) -> Double {
        let count = min(a.count, b.count)
        guard count > 0 else { return .infinity }
        var sum = 0.0
        for i in 0..<count {
            sum += a[i].distance(to: b[i])
        }
        return sum / Double(count)
    }

    private static func distanceAtAngle(_ points: [Point2D], _ template: [Point2D], angle: Double) -> Double {
        pathDistance(rotate(points, by: angle), template)
    }

    private static func distanceAtBestAngle(
        points: [Point2D],
        template: [Point2D],
        fromAngle: Double,
        toAngle: Double,
        threshold: Double
    ) -> Double {
        var a = fromAngle
        var b = toAngle
        var x1 = phi * a + (1.0 - phi) * b
        var f1 = distanceAtAngle(points, template, angle: x1)
        var x2 = (1.0 - phi) * a + phi * b
        var f2 = distanceAtAngle(points, template, angle: x2)

        while abs(b - a) > threshold {
            if f1 < f2 {
                b = x2
                x2 = x1
                f2 = f1
                x1 = phi * a + (1.0 - phi) * b
                f1 = distanceAtAngle(points, template, angle: x1)
            } else {
                a = x1
                x1 = x2
                f1 = f2
                x2 = (1.0 - phi) * a + phi * b
                f2 = distanceAtAngle(points, template, angle: x2)
            }
        }
        return min(f1, f2)
    }

    // MARK: - Built-in Templates (normalized y-up trackpad coordinates)

    public static func builtInShapes() -> [ShapeBinding] {
        [
            ShapeBinding(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111101")!,
                name: "Circle",
                symbol: "circle",
                points: circleTemplate(clockwise: true),
                action: .system(.spotlight),
                isBuiltIn: true
            ),
            ShapeBinding(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111102")!,
                name: "Checkmark",
                symbol: "checkmark",
                points: checkmarkTemplate(),
                action: .media(.playPause),
                isBuiltIn: true
            ),
            ShapeBinding(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111103")!,
                name: "Caret (^)",
                symbol: "chevron.up",
                points: caretTemplate(),
                action: .system(.missionControl),
                isBuiltIn: true
            ),
            ShapeBinding(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111104")!,
                name: "V",
                symbol: "chevron.down",
                points: vTemplate(),
                action: .system(.showDesktop),
                isBuiltIn: true
            ),
            ShapeBinding(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111105")!,
                name: "Z",
                symbol: "arrow.uturn.backward",
                points: zTemplate(),
                action: .keyboardShortcut(KeyShortcut(keyCode: 6, modifiers: [.command], keyDisplay: "Z")),
                isBuiltIn: true
            ),
            ShapeBinding(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111106")!,
                name: "L",
                symbol: "lock.fill",
                points: lTemplate(),
                action: .system(.lockScreen),
                isBuiltIn: true
            )
        ]
    }

    public static func circleTemplate(clockwise: Bool = true, steps: Int = 48) -> [Point2D] {
        (0...steps).map { i in
            let progress = Double(i) / Double(steps)
            let angle = (Double.pi / 2.0) + (clockwise ? -1.0 : 1.0) * progress * 2.0 * .pi
            return Point2D(x: 0.5 + 0.42 * cos(angle), y: 0.5 + 0.42 * sin(angle))
        }
    }

    public static func checkmarkTemplate() -> [Point2D] {
        resample([
            Point2D(x: 0.12, y: 0.52),
            Point2D(x: 0.38, y: 0.15),
            Point2D(x: 0.90, y: 0.88)
        ])
    }

    public static func caretTemplate() -> [Point2D] {
        resample([
            Point2D(x: 0.12, y: 0.20),
            Point2D(x: 0.50, y: 0.88),
            Point2D(x: 0.88, y: 0.20)
        ])
    }

    public static func vTemplate() -> [Point2D] {
        resample([
            Point2D(x: 0.12, y: 0.85),
            Point2D(x: 0.50, y: 0.15),
            Point2D(x: 0.88, y: 0.85)
        ])
    }

    public static func zTemplate() -> [Point2D] {
        resample([
            Point2D(x: 0.15, y: 0.85),
            Point2D(x: 0.85, y: 0.85),
            Point2D(x: 0.15, y: 0.15),
            Point2D(x: 0.85, y: 0.15)
        ])
    }

    public static func lTemplate() -> [Point2D] {
        resample([
            Point2D(x: 0.22, y: 0.90),
            Point2D(x: 0.22, y: 0.15),
            Point2D(x: 0.85, y: 0.15)
        ])
    }
}
