import AppKit

final class AreaSelectorController {
    static let shared = AreaSelectorController()
    private var window: NSWindow?
    private var completion: ((CGRect?) -> Void)?

    func beginSelection(completion: @escaping (CGRect?) -> Void) {
        self.completion = completion
        guard let screen = NSScreen.main else {
            completion(nil)
            return
        }
        let view = AreaOverlayView(frame: screen.frame) { [weak self] rect in
            self?.finish(with: rect, on: screen)
        }
        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.level = .screenSaver
        win.isOpaque = false
        win.backgroundColor = NSColor.black.withAlphaComponent(0.25)
        win.contentView = view
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(view)
        self.window = win
    }

    private func finish(with rect: CGRect?, on screen: NSScreen) {
        window?.orderOut(nil)
        window = nil
        guard let rect = rect, rect.width >= 16, rect.height >= 16 else {
            completion?(nil)
            completion = nil
            return
        }
        // Convert AppKit bottom-left origin to ScreenCaptureKit top-left origin.
        let flippedY = screen.frame.height - rect.origin.y - rect.height
        let normalized = CGRect(x: rect.origin.x, y: flippedY, width: rect.width, height: rect.height)
        completion?(normalized)
        completion = nil
    }
}

private final class AreaOverlayView: NSView {
    private let onDone: (CGRect?) -> Void
    private var startPoint: CGPoint?
    private var currentRect: CGRect = .zero

    init(frame: NSRect, onDone: @escaping (CGRect?) -> Void) {
        self.onDone = onDone
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onDone(nil)
        }
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentRect = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let cur = convert(event.locationInWindow, from: nil)
        currentRect = CGRect(
            x: min(start.x, cur.x),
            y: min(start.y, cur.y),
            width: abs(cur.x - start.x),
            height: abs(cur.y - start.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        onDone(currentRect)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if !currentRect.isEmpty {
            NSColor.clear.setFill()
            currentRect.fill(using: .copy)
            NSColor.white.setStroke()
            let path = NSBezierPath(rect: currentRect)
            path.lineWidth = 2
            path.stroke()
        }
    }
}
