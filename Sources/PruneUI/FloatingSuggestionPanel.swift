#if os(macOS)
import AppKit
import PruneAccessibility
import PruneCore
import SwiftUI

/// Borderless, non-activating floating `NSPanel` anchored near the active caret.
/// Never steals key or main focus so the user's cursor stays active in the host app.
@MainActor
public final class FloatingSuggestionPanel: NSPanel {
    public static let shared = FloatingSuggestionPanel()

    private var hostingController: NSHostingController<SuggestionPillView>?
    public private(set) var isPresenting = false

    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 112),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .utilityWindow
    }

    // Load-bearing: never steal key focus from the user's active AI app or IDE.
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func present(
        suggestion: CompressionSuggestion,
        caretRectCG: CGRect?,
        fallbackElementFrameCG: CGRect?,
        onAccept: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        let view = SuggestionPillView(
            suggestion: suggestion,
            onAccept: onAccept,
            onDismiss: onDismiss
        )

        if let hostingController {
            hostingController.rootView = view
        } else {
            let controller = NSHostingController(rootView: view)
            controller.view.wantsLayer = true
            controller.view.layer?.backgroundColor = NSColor.clear.cgColor
            self.hostingController = controller
            self.contentViewController = controller
        }

        contentViewController?.view.layoutSubtreeIfNeeded()
        let fitting = contentViewController?.view.fittingSize ?? NSSize(width: 440, height: 112)
        let clampedSize = NSSize(
            width: min(max(fitting.width, 300), 500),
            height: min(max(fitting.height, 74), 220)
        )

        position(size: clampedSize, caretRectCG: caretRectCG, fallbackElementFrameCG: fallbackElementFrameCG)
        orderFrontRegardless()
        isPresenting = true
    }

    public func dismiss() {
        guard isPresenting else { return }
        orderOut(nil)
        isPresenting = false
    }

    // MARK: - Caret-Anchored Multi-Monitor Positioning

    private func position(
        size: NSSize,
        caretRectCG: CGRect?,
        fallbackElementFrameCG: CGRect?
    ) {
        if let caretRectCG, caretRectCG != .zero {
            let appKitCaret = FocusedElementReader.toAppKitRect(caretRectCG)
            placeNear(anchor: appKitCaret, size: size)
            return
        }

        if let fallbackElementFrameCG, fallbackElementFrameCG != .zero {
            let appKitFrame = FocusedElementReader.toAppKitRect(fallbackElementFrameCG)
            // Anchor near the bottom-left edge of the input field.
            let anchor = CGRect(x: appKitFrame.minX, y: appKitFrame.minY, width: 2, height: 20)
            placeNear(anchor: anchor, size: size)
            return
        }

        placeAtMouse(size: size)
    }

    private func placeNear(anchor: CGRect, size: NSSize) {
        let margin: CGFloat = 10
        var origin = CGPoint(x: anchor.minX, y: anchor.minY - size.height - margin)

        let screen = NSScreen.screens.first { $0.frame.contains(anchor.origin) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            // Flip above the caret if placing below would clip off the bottom of the display.
            if origin.y < visible.minY + margin {
                origin.y = anchor.maxY + margin
            }
            origin.y = min(max(origin.y, visible.minY + margin), visible.maxY - size.height - margin)
            origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - size.width - margin)
        }

        setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func placeAtMouse(size: NSSize) {
        let margin: CGFloat = 12
        let mouse = NSEvent.mouseLocation
        var origin = CGPoint(x: mouse.x + 8, y: mouse.y - size.height - 18)

        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - size.width - margin)
            origin.y = min(max(origin.y, visible.minY + margin), visible.maxY - size.height - margin)
        }
        setFrame(NSRect(origin: origin, size: size), display: true)
    }
}
#endif
