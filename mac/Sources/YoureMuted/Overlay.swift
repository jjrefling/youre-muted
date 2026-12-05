import AppKit

/// Draws the mute signal for one screen. The three levels match the browser extension:
///   1  Low     8pt border, one small flag at the top
///   2  Medium  14pt border, a bigger top flag, a flag on each side
///   3  High    Medium, plus a red tint over the whole screen
final class OverlayView: NSView {
    static let red = NSColor(srgbRed: 234 / 255, green: 67 / 255, blue: 53 / 255, alpha: 1)

    var level = 1 { didSet { needsDisplay = true } }
    /// Height hidden by a camera notch, so the top flag hangs below it.
    var topInset: CGFloat = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let loud = level >= 2
        if level >= 3 {
            Self.red.withAlphaComponent(0.28).setFill()
            bounds.fill(using: .sourceOver)
        }

        let width: CGFloat = loud ? 14 : 8
        Self.red.setStroke()
        let frame = NSBezierPath(rect: bounds.insetBy(dx: width / 2, dy: width / 2))
        frame.lineWidth = width
        frame.stroke()

        drawFlag(.top, fontSize: loud ? 22 : 13, padX: loud ? 30 : 16, padY: loud ? 12 : 7, radius: loud ? 16 : 10)
        if loud {
            drawFlag(.left, fontSize: 20, padX: 20, padY: 14, radius: 14)
            drawFlag(.right, fontSize: 20, padX: 20, padY: 14, radius: 14)
        }
    }

    private enum Edge { case top, left, right }

    private func drawFlag(_ edge: Edge, fontSize: CGFloat, padX: CGFloat, padY: CGFloat, radius: CGFloat) {
        let kern = fontSize * 0.12
        let text = NSAttributedString(string: "MUTED", attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: NSColor.white,
            .kern: kern,
        ])
        let size = text.size()
        let w = size.width - kern + padX * 2
        let h = size.height + padY * 2
        let rect: NSRect
        switch edge {
        case .top: rect = NSRect(x: bounds.midX - w / 2, y: topInset, width: w, height: h)
        case .left: rect = NSRect(x: 0, y: bounds.midY - h / 2, width: w, height: h)
        case .right: rect = NSRect(x: bounds.maxX - w, y: bounds.midY - h / 2, width: w, height: h)
        }
        // Push the shape past the screen edge so only the inner corners are rounded.
        var shape = rect
        switch edge {
        case .top:
            if topInset == 0 {
                shape.origin.y -= radius
                shape.size.height += radius
            }
        case .left:
            shape.origin.x -= radius
            shape.size.width += radius
        case .right:
            shape.size.width += radius
        }
        Self.red.setFill()
        NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
        text.draw(at: NSPoint(x: rect.minX + padX, y: rect.minY + padY))
    }
}

/// One click-through window per screen, above every app, on every Space and over
/// full-screen apps. The windows are left out of screen sharing where macOS allows
/// it, so people you share your screen with don't see the signal.
final class OverlayController {
    private var windows: [NSWindow] = []
    private var shown = false
    private var level = 1

    init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuild() }
        rebuild()
    }

    func update(show: Bool, level: Int) {
        guard show != shown || level != self.level else { return }
        self.shown = show
        self.level = level
        apply()
    }

    private func apply() {
        for window in windows {
            (window.contentView as? OverlayView)?.level = level
            if shown { window.orderFrontRegardless() } else { window.orderOut(nil) }
        }
    }

    private func rebuild() {
        windows.forEach { $0.close() }
        windows = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.sharingType = .none
            let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.level = level
            view.topInset = screen.safeAreaInsets.top
            window.contentView = view
            window.setFrame(screen.frame, display: false)
            return window
        }
        apply()
    }
}
