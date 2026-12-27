import HoldpadCore
import SwiftUI

/// Renders a normalized (`0...1`, y-up) shape stroke thumbnail with a start indicator dot.
struct ShapeThumbnailView: View {
    let points: [Point2D]
    var strokeColor: Color = .accentColor
    var lineWidth: CGFloat = 2.5

    var body: some View {
        Canvas { context, size in
            let normalized = ShapeRecognizer.normalizeForStorage(points)
            guard normalized.count >= 2 else { return }

            let inset: CGFloat = 6
            let w = max(1, size.width - inset * 2)
            let h = max(1, size.height - inset * 2)

            var path = Path()
            for (index, pt) in normalized.enumerated() {
                let cg = CGPoint(
                    x: inset + pt.x * w,
                    y: inset + (1.0 - pt.y) * h
                )
                if index == 0 {
                    path.move(to: cg)
                } else {
                    path.addLine(to: cg)
                }
            }

            context.stroke(
                path,
                with: .color(strokeColor),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )

            if let first = normalized.first {
                let start = CGPoint(x: inset + first.x * w, y: inset + (1.0 - first.y) * h)
                let dotRect = CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dotRect), with: .color(.orange))
            }
        }
    }
}

/// Interactive sheet that lets users draw, verify, name, and save a custom shape binding.
struct ShapeRecorderSheet: View {
    let existingShapes: [ShapeBinding]
    let onSave: (ShapeBinding) -> Void
    @Environment(\.dismiss) private var dismiss

    @ViewState private var name: String = ""
    @ViewState private var action: HoldpadAction = .media(.playPause)
    @ViewState private var recordedPoints: [Point2D] = []
    @ViewState private var isDrawing = false
    @ViewState private var similarityWarning: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Record Custom Shape")
                .font(.title3.weight(.semibold))

            Text("Draw a single continuous stroke inside the pad below using your mouse or trackpad. The orange dot marks the start of the stroke.")
                .font(.callout)
                .foregroundStyle(.secondary)

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                    )

                if recordedPoints.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "scribble.variable")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text("Click and drag to draw your shape")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ShapeThumbnailView(points: recordedPoints, strokeColor: .accentColor, lineWidth: 3.5)
                        .padding(14)
                }

                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    let nx = min(max(value.location.x / max(1, geo.size.width), 0), 1)
                                    let ny = min(max(1.0 - (value.location.y / max(1, geo.size.height)), 0), 1)
                                    let pt = Point2D(x: nx, y: ny)
                                    if !isDrawing || recordedPoints.isEmpty {
                                        isDrawing = true
                                        recordedPoints = [pt]
                                        similarityWarning = nil
                                    } else if let last = recordedPoints.last, last.distance(to: pt) > 0.008 {
                                        recordedPoints.append(pt)
                                    }
                                }
                                .onEnded { _ in
                                    isDrawing = false
                                    evaluateSimilarity()
                                }
                        )
                }
            }
            .frame(height: 200)

            if let warning = similarityWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack {
                Text("Name")
                    .frame(width: 60, alignment: .leading)
                TextField("e.g. Triangle, Spiral, M", text: $name)
                    .textFieldStyle(.roundedBorder)
                Button("Clear") {
                    recordedPoints = []
                    similarityWarning = nil
                }
                .disabled(recordedPoints.isEmpty)
            }

            HStack(alignment: .top) {
                Text("Action")
                    .frame(width: 60, alignment: .leading)
                    .padding(.top, 4)
                ActionEditorView(action: $action, compact: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("Save Shape") {
                    let normalized = ShapeRecognizer.normalizeForStorage(recordedPoints)
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let binding = ShapeBinding(
                        name: trimmedName.isEmpty ? "Custom Shape" : trimmedName,
                        symbol: action.defaultSymbol,
                        points: normalized,
                        action: action,
                        isBuiltIn: false,
                        isEnabled: true
                    )
                    onSave(binding)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(recordedPoints.count < 6 || ShapeRecognizer.pathLength(recordedPoints) < 0.12)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func evaluateSimilarity() {
        guard recordedPoints.count >= 6 else { return }
        if let match = ShapeRecognizer.recognize(points: recordedPoints, against: existingShapes, minScore: 0.85) {
            let pct = Int((match.score * 100).rounded())
            similarityWarning = "Very similar to existing shape \"\(match.binding.name)\" (\(pct)% match)."
        } else {
            similarityWarning = nil
        }
    }
}
