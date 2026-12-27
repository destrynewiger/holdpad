import HoldpadCore
import SwiftUI

/// Live proportional trackpad diagram reflecting configured edge widths, corners, and buttons.
struct ZonePreviewView: View {
    let zones: ZoneConfig
    let layout: PadLayout

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let leftW = zones.leftEdgeEnabled ? w * zones.leftEdgeWidth : 0
            let rightW = zones.rightEdgeEnabled ? w * zones.rightEdgeWidth : 0
            let topH = zones.topEdgeEnabled ? h * zones.topEdgeHeight : 0
            let bottomH = zones.bottomEdgeEnabled ? h * zones.bottomEdgeHeight : 0
            let cornerW = zones.cornersEnabled ? w * zones.cornerSize : 0
            let cornerH = zones.cornersEnabled ? h * zones.cornerSize : 0

            ZStack(alignment: .topLeading) {
                // Trackpad base surface
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                    )

                // Center drawing area
                if zones.centerShapesEnabled {
                    Rectangle()
                        .fill(Color.purple.opacity(0.10))
                        .frame(width: max(0, w - leftW - rightW), height: max(0, h - topH - bottomH))
                        .offset(x: leftW, y: topH)
                        .overlay(
                            VStack(spacing: 4) {
                                Image(systemName: "scribble.variable")
                                    .font(.title3)
                                Text("Draw Shapes")
                                    .font(.caption.weight(.medium))
                            }
                            .foregroundStyle(.purple.opacity(0.9))
                            .offset(x: leftW + (w - leftW - rightW) / 2 - w / 2, y: topH + (h - topH - bottomH) / 2 - h / 2)
                        )
                }

                // Left Edge (Brightness)
                if zones.leftEdgeEnabled {
                    Rectangle()
                        .fill(Color.orange.opacity(0.22))
                        .frame(width: leftW, height: max(0, h - topH - bottomH))
                        .offset(x: 0, y: topH)
                        .overlay(
                            VStack(spacing: 2) {
                                Image(systemName: "sun.max.fill")
                                Text("Bright")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(.orange)
                            .frame(width: leftW, height: max(0, h - topH - bottomH))
                            .offset(x: 0, y: topH)
                        )
                }

                // Right Edge (Volume)
                if zones.rightEdgeEnabled {
                    Rectangle()
                        .fill(Color.blue.opacity(0.22))
                        .frame(width: rightW, height: max(0, h - topH - bottomH))
                        .offset(x: w - rightW, y: topH)
                        .overlay(
                            VStack(spacing: 2) {
                                Image(systemName: "speaker.wave.2.fill")
                                Text("Vol")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(.blue)
                            .frame(width: rightW, height: max(0, h - topH - bottomH))
                            .offset(x: w - rightW, y: topH)
                        )
                }

                // Top Edge (Configurable Buttons)
                if zones.topEdgeEnabled && !layout.topButtons.isEmpty {
                    HStack(spacing: 2) {
                        ForEach(layout.topButtons) { button in
                            VStack(spacing: 2) {
                                Image(systemName: button.symbol)
                                    .font(.system(size: 10))
                                Text(button.title)
                                    .font(.system(size: 8.5, weight: .medium))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.teal.opacity(0.24))
                            .foregroundStyle(.teal)
                        }
                    }
                    .frame(width: w, height: topH)
                }

                // Bottom Edge (Media Skip)
                if zones.bottomEdgeEnabled {
                    Rectangle()
                        .fill(Color.green.opacity(0.22))
                        .frame(width: w, height: bottomH)
                        .offset(x: 0, y: h - bottomH)
                        .overlay(
                            HStack(spacing: 6) {
                                Image(systemName: "backward.fill")
                                Text("Slide for Media Skip")
                                    .font(.system(size: 10, weight: .semibold))
                                Image(systemName: "forward.fill")
                            }
                            .foregroundStyle(.green)
                            .frame(width: w, height: bottomH)
                            .offset(x: 0, y: h - bottomH)
                        )
                }

                // Corner Tap Badges (only highlighted when assigned an action)
                if zones.cornersEnabled {
                    cornerBadge(.topLeft, x: 0, y: 0, width: cornerW, height: cornerH)
                    cornerBadge(.topRight, x: w - cornerW, y: 0, width: cornerW, height: cornerH)
                    cornerBadge(.bottomLeft, x: 0, y: h - cornerH, width: cornerW, height: cornerH)
                    cornerBadge(.bottomRight, x: w - cornerW, y: h - cornerH, width: cornerW, height: cornerH)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .aspectRatio(1.55, contentMode: .fit)
    }

    @ViewBuilder
    private func cornerBadge(_ corner: CornerPosition, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let action = layout.action(for: corner)
        if !action.isNone {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.pink.opacity(0.32))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.pink.opacity(0.8), lineWidth: 1)
                )
                .overlay(
                    Image(systemName: action.defaultSymbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.pink)
                )
                .frame(width: max(18, width), height: max(18, height))
                .offset(x: x, y: y)
        }
    }
}
