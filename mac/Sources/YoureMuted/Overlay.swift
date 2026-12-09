import AppKit

/// Draws the mute signal for one screen. The three levels match the browser extension:
///   1  Low     8pt border, one small flag at the top
///   2  Medium  14pt border, a bigger top flag, a flag on each side
///   3  High    Medium, plus a red tint over the whole screen
///
/// Separately, an amber flag at the top left says when you might not hear the call:
/// "SOUND OFF", "VOLUME LOW", or for a few seconds the device sound just moved to.
/// SOUND OFF and VOLUME LOW also get an amber border all the way around, inside the
/// red one when the mic is muted too.
final class OverlayView: NSView {
    static let red = NSColor(srgbRed: 234 / 255, green: 67 / 255, blue: 53 / 255, alpha: 1)
    static let amber = NSColor(srgbRed: 249 / 255, green: 171 / 255, blue: 0, alpha: 1)
    static let ink = NSColor(srgbRed: 32 / 255, green: 33 / 255, blue: 36 / 255, alpha: 1)

    var level = 1 { didSet { needsDisplay = true } }
    /// Draw the red mic signal (border, flags, tint).
    var showMuted = true { didSet { needsDisplay = true } }
    /// The amber flag's text, or nil for no flag.
    var sound: String? { didSet { needsDisplay = true } }
    /// An amber border for SOUND OFF and VOLUME LOW (not for the device notice).
    var soundBorder = false { didSet { needsDisplay = true } }
    /// The amber flag hangs below the menu bar.
    var soundTop: CGFloat = 0 { didSet { needsDisplay = true } }
    /// Height hidden by a camera notch, so the top flag hangs below it.
    var topInset: CGFloat = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let loud = level >= 2
        let width: CGFloat = loud ? 14 : 8
        if sound != nil && soundBorder {
            // Inside the red border when both show, so neither hides the other. Drawn
            // first, so the MUTED flags sit on top of it.
            let inset = (showMuted ? width : 0) + width / 2
            Self.amber.setStroke()
            let frame = NSBezierPath(rect: bounds.insetBy(dx: inset, dy: inset))
            frame.lineWidth = width
            frame.stroke()
        }
        if showMuted { drawMuted(loud: loud) }
        if let sound { drawSoundFlag(sound, fontSize: loud ? 18 : 13) }
    }

    private func drawSoundFlag(_ title: String, fontSize: CGFloat) {
        let kern = fontSize * 0.1
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: Self.ink,
            .kern: kern,
        ])
        let padX = fontSize * 1.1, padY = fontSize * 0.5, radius = fontSize * 0.75
        let size = text.size()
        let rect = NSRect(x: 0, y: soundTop, width: size.width - kern + padX * 2, height: size.height + padY * 2)
        var shape = rect
        shape.origin.x -= radius
        shape.size.width += radius
        Self.amber.setFill()
        NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
        text.draw(at: NSPoint(x: rect.minX + padX, y: rect.minY + padY))
    }

    private func drawMuted(loud: Bool) {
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
    private var muted = false
    private var sound: String?
    private var soundBorder = false
    private var level = 1

    init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuild() }
        rebuild()
    }

    func update(muted: Bool, sound: String?, soundBorder: Bool, level: Int) {
        guard muted != self.muted || sound != self.sound || soundBorder != self.soundBorder || level != self.level else { return }
        self.muted = muted
        self.sound = sound
        self.soundBorder = soundBorder
        self.level = level
        apply()
    }

    private func apply() {
        let shown = muted || sound != nil
        for window in windows {
            if let view = window.contentView as? OverlayView {
                view.level = level
                view.showMuted = muted
                view.sound = sound
                view.soundBorder = soundBorder
            }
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
            // The menu bar's height on this screen (0 if it hides itself).
            view.soundTop = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
            window.contentView = view
            window.setFrame(screen.frame, display: false)
            return window
        }
        apply()
    }
}
