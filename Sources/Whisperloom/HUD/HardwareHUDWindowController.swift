import AppKit
import WhisperloomCore
import SwiftUI

/// Controls the non-activating hardware HUD panel.
/// Supports MacBook Notch Fusion (pure `#000000` OLED extension flush with `safeAreaInsets.top`),
/// Caret-Anchored Double-Bezel Capsule (tracking `AXContextHarvester` caret coordinates),
/// and Floating Dock Pill.
@MainActor
final class HardwareHUDWindowController {
    private var panel: NonActivatingHUDPanel?
    private var hostingView: NSHostingView<HardwareHUDContainerView>?
    private let coordinator: WhisperloomSessionCoordinator
    private(set) var isUsingNotchGeometry: Bool = false
    private(set) var hardwareNotchWidth: CGFloat = 188
    private(set) var hardwareNotchHeight: CGFloat = 32

    init(coordinator: WhisperloomSessionCoordinator) {
        self.coordinator = coordinator
        // Pre-create NSPanel at launch (Spec Section 8) so hotkey-to-pill reveal stays well under 100ms
        _ = ensurePanel(size: NSSize(width: 416, height: 68))
    }

    func updateVisibility(_ visible: Bool, context: ActiveAppContext?) {
        if visible {
            present(context: context)
        } else {
            dismiss()
        }
    }

    private func present(context: ActiveAppContext?) {
        let screen = targetScreen(for: context)
        let hasPhysicalNotch = (screen?.safeAreaInsets.top ?? 0) > 0
        let style = coordinator.store.preferences.hudStyle
        let useNotch = (style == .notchFusion) && hasPhysicalNotch

        self.isUsingNotchGeometry = useNotch
        if let screen, hasPhysicalNotch {
            self.hardwareNotchHeight = max(28, screen.safeAreaInsets.top)
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
                self.hardwareNotchWidth = max(160, right.minX - left.maxX)
            } else {
                self.hardwareNotchWidth = 188
            }
        }

        let panelSize = useNotch
            ? NSSize(width: max(360, hardwareNotchWidth + 176), height: hardwareNotchHeight + 48)
            : NSSize(width: 416, height: 68)

        let panel = ensurePanel(size: panelSize)
        hostingView?.rootView = HardwareHUDContainerView(
            coordinator: coordinator,
            isNotchMode: useNotch,
            notchWidth: hardwareNotchWidth,
            notchHeight: hardwareNotchHeight
        )
        panel.setContentSize(panelSize)

        if let screen {
            let origin = computeOrigin(
                panelSize: panelSize,
                screen: screen,
                useNotch: useNotch,
                style: style,
                caretRect: context?.caretScreenRect
            )
            panel.setFrameOrigin(origin)
        }

        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().alphaValue = 1
        }
    }

    private func dismiss() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak panel] in
            Task { @MainActor in
                panel?.orderOut(nil)
            }
        })
    }

    private func ensurePanel(size: NSSize) -> NonActivatingHUDPanel {
        if let panel {
            return panel
        }
        let root = HardwareHUDContainerView(
            coordinator: coordinator,
            isNotchMode: isUsingNotchGeometry,
            notchWidth: hardwareNotchWidth,
            notchHeight: hardwareNotchHeight
        )
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)

        let created = NonActivatingHUDPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.contentView = host
        created.isFloatingPanel = true
        // Above menu bar when fusing with physical MacBook notch
        created.level = .statusBar + 2
        created.backgroundColor = .clear
        created.isOpaque = false
        created.hasShadow = false
        created.hidesOnDeactivate = false
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        created.isMovableByWindowBackground = false

        self.hostingView = host
        self.panel = created
        return created
    }

    private func targetScreen(for context: ActiveAppContext?) -> NSScreen? {
        if let caret = context?.caretScreenRect {
            if let matched = NSScreen.screens.first(where: { $0.frame.contains(caret.origin) }) {
                return matched
            }
        }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func computeOrigin(
        panelSize: NSSize,
        screen: NSScreen,
        useNotch: Bool,
        style: HUDSurfaceStyle,
        caretRect: CGRect?
    ) -> NSPoint {
        if useNotch {
            let x = screen.frame.midX - panelSize.width * 0.5
            let y = screen.frame.maxY - panelSize.height
            return NSPoint(x: round(x), y: round(y))
        }

        let visible = screen.visibleFrame
        if style == .caretCapsule, let caret = caretRect {
            var x = caret.midX - panelSize.width * 0.5
            var y = caret.maxY + 12
            if y + panelSize.height > visible.maxY - 8 {
                y = caret.minY - panelSize.height - 12
            }
            x = min(max(x, visible.minX + 12), visible.maxX - panelSize.width - 12)
            y = min(max(y, visible.minY + 16), visible.maxY - panelSize.height - 12)
            return NSPoint(x: round(x), y: round(y))
        }

        let x = visible.midX - panelSize.width * 0.5
        let y = visible.minY + 28
        return NSPoint(x: round(x), y: round(y))
    }
}

private final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
