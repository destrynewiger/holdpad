import HoldpadCore
import SwiftUI

/// Observable HUD presentation state updated by `AppCoordinator`.
@MainActor
final class HUDViewModel: ObservableObject {
    enum ActiveControl: Equatable {
        case idle
        case volume(level: Double, muted: Bool)
        case brightness(level: Double)
        case mediaScrub(progress: Double, lastDirection: MediaSkipDirection?)
        case drawing(points: [Point2D])
        case feedback(title: String, symbol: String, accent: FeedbackAccent)
    }

    enum FeedbackAccent: Equatable {
        case blue
        case green
        case orange
        case red
    }

    @Published var isVisible: Bool = false
    @Published var isPassthrough: Bool = false
    @Published var topButtons: [TopButton] = []
    @Published var highlightedButtonIndex: Int? = nil
    @Published var activeControl: ActiveControl = .idle
    @Published var activeAppLayoutName: String? = nil
    @Published var modifierHint: String = "R⌘"
}

/// Floating translucent HUD displaying the top button bar and currently active trackpad control.
struct HUDView: View {
    @ObservedObject var viewModel: HUDViewModel

    var body: some View {
        VStack(spacing: 10) {
            if !viewModel.topButtons.isEmpty {
                topButtonBar
            }
            activeControlPanel
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 24, x: 0, y: 10)
        .padding(16)
        .opacity(viewModel.isPassthrough ? 0.45 : 1.0)
        .animation(.easeOut(duration: 0.12), value: viewModel.highlightedButtonIndex)
        .animation(.easeOut(duration: 0.12), value: viewModel.activeControl)
        .animation(.easeOut(duration: 0.12), value: viewModel.isPassthrough)
    }

    private var topButtonBar: some View {
        HStack(spacing: 6) {
            ForEach(Array(viewModel.topButtons.enumerated()), id: \.element.id) { idx, button in
                let isHighlighted = viewModel.highlightedButtonIndex == idx
                VStack(spacing: 5) {
                    Image(systemName: button.symbol)
                        .font(.system(size: 16, weight: .semibold))
                    Text(button.title)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(isHighlighted ? .white : .white.opacity(0.82))
                .frame(minWidth: 74, maxWidth: 96, minHeight: 50)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isHighlighted ? Color.accentColor : Color.white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isHighlighted ? Color.white.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1)
                )
                .scaleEffect(isHighlighted ? 1.03 : 1.0)
            }
        }
    }

    @ViewBuilder
    private var activeControlPanel: some View {
        switch viewModel.activeControl {
        case .idle:
            HStack(spacing: 12) {
                if viewModel.isPassthrough {
                    Label("Multi-finger passthrough", systemImage: "hand.point.up.left.and.text")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                } else {
                    HStack(spacing: 12) {
                        legendItem("sun.max.fill", "Left: Brightness")
                        legendItem("speaker.wave.2.fill", "Right: Volume")
                        legendItem("backward.end.alt.fill", "Bottom: Media")
                        legendItem("scribble", "Center: Draw")
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                }

                if let appName = viewModel.activeAppLayoutName {
                    Text(appName)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)

        case .volume(let level, let muted):
            meterRow(
                icon: muted || level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                title: muted ? "Muted" : "Volume",
                level: muted ? 0 : level,
                tint: muted ? .red : .accentColor
            )

        case .brightness(let level):
            meterRow(
                icon: "sun.max.fill",
                title: "Brightness",
                level: level,
                tint: .orange
            )

        case .mediaScrub(let progress, let lastDirection):
            HStack(spacing: 12) {
                Image(systemName: "backward.fill")
                    .foregroundStyle(progress < -0.25 ? .green : .white.opacity(0.5))
                GeometryReader { geo in
                    ZStack(alignment: .center) {
                        Capsule()
                            .fill(Color.white.opacity(0.14))
                            .frame(height: 6)
                        let half = geo.size.width / 2
                        let barWidth = abs(progress) * half
                        Capsule()
                            .fill(Color.green)
                            .frame(width: max(6, barWidth), height: 6)
                            .offset(x: progress >= 0 ? barWidth / 2 : -barWidth / 2)
                    }
                }
                .frame(height: 12)
                Image(systemName: "forward.fill")
                    .foregroundStyle(progress > 0.25 ? .green : .white.opacity(0.5))

                if let dir = lastDirection {
                    Text(dir.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.green)
                        .frame(minWidth: 58, alignment: .trailing)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .drawing(let points):
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )

                Canvas { context, size in
                    guard points.count >= 2 else { return }
                    var path = Path()
                    for (idx, pt) in points.enumerated() {
                        let cg = CGPoint(x: pt.x * size.width, y: (1.0 - pt.y) * size.height)
                        if idx == 0 {
                            path.move(to: cg)
                        } else {
                            path.addLine(to: cg)
                        }
                    }
                    context.stroke(
                        path,
                        with: .color(.cyan),
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
                    )
                }
                .padding(8)

                VStack {
                    Spacer()
                    Text("Draw shape — lift finger to run")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.bottom, 5)
                }
            }
            .frame(height: 104)

        case .feedback(let title, let symbol, let accent):
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color(for: accent))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(color(for: accent).opacity(0.22), in: Capsule())
            .overlay(Capsule().strokeBorder(color(for: accent).opacity(0.5), lineWidth: 1))
        }
    }

    private func legendItem(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10))
            Text(text)
        }
    }

    private func meterRow(icon: String, title: String, level: Double, tint: Color) -> some View {
        let clamped = min(max(level, 0), 1)
        let percent = Int((clamped * 100).rounded())
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)

            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 68, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.16))
                    Capsule()
                        .fill(tint)
                        .frame(width: max(6, geo.size.width * clamped))
                }
            }
            .frame(height: 7)

            Text("\(percent)%")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func color(for accent: HUDViewModel.FeedbackAccent) -> Color {
        switch accent {
        case .blue: .accentColor
        case .green: .green
        case .orange: .orange
        case .red: .red
        }
    }
}
