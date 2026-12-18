import AppKit

final class GridPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct GridSelection {
    private(set) var start: [Int]?
    private(set) var end: [Int]?

    mutating func click(_ cell: [Int]) -> [Int]? {
        if let start { return start + cell }
        start = cell
        end = cell
        return nil
    }

    mutating func hover(_ cell: [Int]) {
        if start != nil { end = cell }
    }
}

final class Grid: NSView {
    var title = ""
    var finish: (([Int]?) -> Void)?
    var began: ((Grid) -> Void)?
    private var selection = GridSelection()
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    func reset() {
        selection = GridSelection()
        needsDisplay = true
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func cell(_ event: NSEvent) -> [Int] {
        let p = convert(event.locationInWindow, from: nil)
        return [min(11, max(0, Int(p.x * 12 / bounds.width))),
                min(7, max(0, Int(p.y * 8 / bounds.height)))]
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        if let cells = selection.click(cell(event)) {
            finish?(cells)
        } else {
            began?(self)
            needsDisplay = true
        }
    }
    override func mouseMoved(with event: NSEvent) {
        guard selection.start != nil else { return }
        let next = cell(event)
        if next != selection.end {
            selection.hover(next)
            needsDisplay = true
        }
    }
    override func rightMouseDown(with event: NSEvent) { finish?(nil) }
    override func cancelOperation(_ sender: Any?) { finish?(nil) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finish?(nil) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.03, green: 0.07, blue: 0.14, alpha: 0.56).setFill()
        bounds.fill()
        let w = bounds.width / 12, h = bounds.height / 8
        for y in 0..<8 {
            for x in 0..<12 {
                let rect = CGRect(x: CGFloat(x)*w, y: CGFloat(y)*h, width: w, height: h)
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7)
                if let a = selection.start, let b = selection.end,
                   (min(a[0],b[0])...max(a[0],b[0])).contains(x),
                   (min(a[1],b[1])...max(a[1],b[1])).contains(y) {
                    NSColor.systemTeal.withAlphaComponent(0.75).setFill()
                    path.fill()
                }
                NSColor.white.withAlphaComponent(0.43).setStroke()
                path.stroke()
            }
        }
        if selection.start == nil {
            let label = NSAttributedString(string: title + "    ·    Click two corners    ·    Esc to cancel",
                attributes: [.font: NSFont.systemFont(ofSize: 16, weight: .semibold), .foregroundColor: NSColor.white])
            let p = CGPoint(x: bounds.midX-label.size().width/2, y: bounds.midY-label.size().height/2)
            NSColor.black.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: CGRect(origin: p, size: label.size()).insetBy(dx: -18, dy: -12),
                         xRadius: 12, yRadius: 12).fill()
            label.draw(at: p)
        }
    }
}
