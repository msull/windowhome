import AppKit

struct Marker: Decodable {
    let display: String
    let slot: Int
    let frame: [CGFloat]

    // Both the Rust geometry and our flipped view use top-left coordinates.
    func localRect(on screen: [CGFloat]) -> CGRect {
        CGRect(x: frame[0] - screen[0], y: frame[1] - screen[1], width: frame[2], height: frame[3])
    }
}

struct PreviewRegion {
    let slot: Int
    let rect: CGRect

    var home: Bool { slot == 0 }
    var color: NSColor {
        let palette = [0xffce56, 0x48e1fa, 0x84f3af, 0xd4a6ff, 0xff96b2, 0x9aaeff]
        let rgb = palette[slot]
        return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    func sharesEdge(with other: PreviewRegion) -> Bool {
        let r = other.rect
        guard rect.intersects(r) else { return false }
        return abs(rect.minX - r.minX) < 4 || abs(rect.maxX - r.maxX) < 4 ||
               abs(rect.minY - r.minY) < 4 || abs(rect.maxY - r.maxY) < 4
    }

    // Prefer opposite corners for Home and zones. Pack badges into free rows
    // before falling back to a nearby callout for very small shared regions.
    func badge(in bounds: CGRect, avoiding used: [CGRect]) -> CGRect {
        let width: CGFloat = home ? 108 : 90
        let height: CGFloat = 34
        var best = CGRect.zero
        var bestScore = CGFloat.infinity
        let originX = home ? rect.minX + 14 : rect.maxX - width - 14
        let originY = home ? rect.minY + 14 : rect.maxY - height - 14
        for row in -6...6 {
            for column in -2...2 {
                let x = min(max(6, originX + CGFloat(column) * (width + 6)), bounds.width - width - 6)
                let y = min(max(6, originY + CGFloat(row) * (height + 6)), bounds.height - height - 6)
                let box = CGRect(x: x, y: y, width: width, height: height)
                if used.contains(where: { $0.insetBy(dx: -3, dy: -3).intersects(box) }) { continue }
                let score = hypot(x - originX, y - originY) + (rect.contains(box) ? 0 : 500)
                if score < bestScore { best = box; bestScore = score }
            }
        }
        return best
    }
}

final class PreviewView: NSView {
    var regions: [PreviewRegion] = []
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let ink = NSColor(srgbRed: 0.035, green: 0.065, blue: 0.13, alpha: 0.96)
        if regions.isEmpty {
            let text = NSAttributedString(string: "No saved home or work zones for this setup",
                attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white])
            let box = CGRect(x: bounds.midX - text.size().width/2, y: bounds.midY - 10,
                             width: text.size().width, height: text.size().height)
            ink.setFill()
            NSBezierPath(roundedRect: box.insetBy(dx: -18, dy: -12), xRadius: 12, yRadius: 12).fill()
            text.draw(in: box)
            return
        }

        // Paint the fills first so none can obscure a neighboring outline.
        for region in regions {
            region.color.withAlphaComponent(0.09).setFill()
            region.rect.fill()
        }
        // Zones get separate tracks when they share an edge. Home stays on top.
        var tracks: [[PreviewRegion]] = []
        for region in regions.sorted(by: { $0.slot < $1.slot }) {
            let index = tracks.firstIndex { track in
                !track.contains { region.sharesEdge(with: $0) }
            } ?? tracks.count
            if index == tracks.count { tracks.append([]) }
            tracks[index].append(region)
        }
        for (index, track) in tracks.enumerated().reversed() {
            for region in track {
                let inset = min(CGFloat(3 + 4 * index), min(region.rect.width, region.rect.height) / 4)
                let path = NSBezierPath(roundedRect: region.rect.insetBy(dx: inset, dy: inset),
                                        xRadius: 8, yRadius: 8)
                if region.home { path.setLineDash([12, 6], count: 2, phase: 0) }
                ink.setStroke()
                path.lineWidth = 5
                path.stroke()
                region.color.setStroke()
                path.lineWidth = 3
                path.stroke()
            }
        }

        var used: [CGRect] = []
        let badges = regions.map { region -> CGRect in
            let box = region.badge(in: bounds, avoiding: used)
            used.append(box)
            return box
        }
        for (region, box) in zip(regions, badges) where !region.rect.contains(box) {
            let line = NSBezierPath()
            line.move(to: CGPoint(x: box.midX, y: box.midY))
            line.line(to: CGPoint(x: region.rect.midX, y: region.rect.midY))
            region.color.setStroke()
            line.lineWidth = 2
            line.stroke()
        }
        for (region, box) in zip(regions, badges) {
            let badge = NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9)
            ink.setFill()
            badge.fill()
            region.color.setStroke()
            badge.lineWidth = 1.5
            badge.stroke()
            let text = NSAttributedString(string: region.home ? "H   Home" : "Zone  \(region.slot)",
                attributes: [.font: NSFont.systemFont(ofSize: 16, weight: .bold), .foregroundColor: region.color])
            text.draw(at: CGPoint(x: box.midX - text.size().width/2, y: box.midY - text.size().height/2))
        }
    }
}

final class Preview {
    private var panels: [NSPanel] = []
    private var timer: Timer?
    var visible: Bool { !panels.isEmpty }

    func hide() {
        timer?.invalidate()
        timer = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    func show(_ markers: [Marker], screens: [String: [CGFloat]]) {
        hide()
        for screen in NSScreen.screens {
            guard let id = screen.uuid, let frame = screens[id] else { continue }
            let regions = markers.filter { $0.display == id }.map {
                PreviewRegion(slot: $0.slot, rect: $0.localRect(on: frame))
            }
            guard !regions.isEmpty || (markers.isEmpty && screen == NSScreen.main) else { continue }
            let panel = NSPanel(contentRect: screen.visibleFrame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let view = PreviewView(frame: CGRect(origin: .zero, size: screen.visibleFrame.size))
            view.regions = regions
            panel.contentView = view
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.hide() }
    }
}
