import Foundation
import Testing
@testable import HoldpadCore

@Suite("Shape Recognizer")
struct ShapeRecognizerTests {
    private let builtIns = ShapeRecognizer.builtInShapes()

    private func jittered(_ points: [Point2D], scale: Double = 0.45, offset: Point2D = Point2D(x: 0.25, y: 0.25)) -> [Point2D] {
        points.enumerated().map { idx, p in
            let wobbleX = sin(Double(idx) * 0.7) * 0.008
            let wobbleY = cos(Double(idx) * 0.9) * 0.008
            return Point2D(
                x: offset.x + p.x * scale + wobbleX,
                y: offset.y + p.y * scale + wobbleY
            )
        }
    }

    @Test("Recognizes all built-in shapes under scale and translation")
    func recognizesBuiltIns() {
        let samples: [(String, [Point2D])] = [
            ("Circle", ShapeRecognizer.circleTemplate(clockwise: true)),
            ("Checkmark", ShapeRecognizer.checkmarkTemplate()),
            ("Caret (^)", ShapeRecognizer.caretTemplate()),
            ("V", ShapeRecognizer.vTemplate()),
            ("Z", ShapeRecognizer.zTemplate()),
            ("L", ShapeRecognizer.lTemplate())
        ]

        for (expectedName, template) in samples {
            let stroke = jittered(template, scale: 0.42, offset: Point2D(x: 0.28, y: 0.24))
            let match = ShapeRecognizer.recognize(points: stroke, against: builtIns, minScore: 0.72)
            #expect(match != nil, "Expected \(expectedName) to match")
            #expect(match?.binding.name == expectedName)
            #expect((match?.score ?? 0) >= 0.80)
        }
    }

    @Test("Preserves orientation so V and Caret (^) do not confuse each other")
    func distinguishesVAndCaret() {
        let vStroke = jittered(ShapeRecognizer.vTemplate())
        let caretStroke = jittered(ShapeRecognizer.caretTemplate())

        let vMatch = ShapeRecognizer.recognize(points: vStroke, against: builtIns)
        let caretMatch = ShapeRecognizer.recognize(points: caretStroke, against: builtIns)

        #expect(vMatch?.binding.name == "V")
        #expect(caretMatch?.binding.name == "Caret (^)")
    }

    @Test("Supports user-recorded custom shape templates")
    func customRecordedShape() {
        let triangleStroke = ShapeRecognizer.resample([
            Point2D(x: 0.20, y: 0.20),
            Point2D(x: 0.50, y: 0.85),
            Point2D(x: 0.80, y: 0.20),
            Point2D(x: 0.20, y: 0.20)
        ])
        let customBinding = ShapeBinding(
            name: "Triangle",
            symbol: "triangle",
            points: ShapeRecognizer.normalizeForStorage(triangleStroke),
            action: .openURL("https://example.com")
        )

        let drawn = jittered(triangleStroke, scale: 0.35, offset: Point2D(x: 0.30, y: 0.30))
        let match = ShapeRecognizer.recognize(points: drawn, against: builtIns + [customBinding], minScore: 0.72)
        #expect(match?.binding.id == customBinding.id)
        #expect(match?.binding.action == .openURL("https://example.com"))
    }

    @Test("Ignores disabled shapes and rejects tiny strokes")
    func ignoresDisabledAndShortStrokes() {
        var shapes = builtIns
        for i in shapes.indices {
            shapes[i].isEnabled = false
        }
        let matchDisabled = ShapeRecognizer.recognize(points: ShapeRecognizer.vTemplate(), against: shapes)
        #expect(matchDisabled == nil)

        let tiny = [Point2D(x: 0.5, y: 0.5), Point2D(x: 0.501, y: 0.501), Point2D(x: 0.502, y: 0.5), Point2D(x: 0.503, y: 0.5)]
        let matchTiny = ShapeRecognizer.recognize(points: tiny, against: builtIns)
        #expect(matchTiny == nil)
    }
}
