import AppKit
import SwiftUI

/// Controls the non-activating floating HUD `NSPanel` shown while Holdpad is active.
@MainActor
final class HUDWindowController {
    let viewModel = HUDViewModel()

    private var panel: NSPanel?
    private var hostingView: NSHostingView<HUDView>?
    private var hideWorkItem: DispatchWorkItem?

    func show() {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        let panel = ensurePanel()
        viewModel.isVisible = true
        resizeAndPosition(panel: panel)

        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
        }
    }

    func updateLayout() {
        guard let panel, panel.isVisible else { return }
        resizeAndPosition(panel: panel)
    }

    func hide(afterDelay delay: TimeInterval = 0) {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        guard delay > 0 else {
            hideImmediately()
            return
        }

        let item = DispatchWorkItem { [weak self] in
            self?.hideImmediately()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func hideImmediately() {
        viewModel.isVisible = false
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.viewModel.isVisible else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let hosting = NSHostingView(rootView: HUDView(viewModel: viewModel))
        self.hostingView = hosting

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        self.panel = panel
        return panel
    }

    private func resizeAndPosition(panel: NSPanel) {
        guard let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let size = NSSize(
            width: max(360, fitting.width),
            height: max(88, fitting.height)
        )

        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = targetScreen else { return }
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY + 42
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}
