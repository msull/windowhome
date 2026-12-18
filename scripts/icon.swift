// Draw at each icon resolution so the pane edges stay crisp at small sizes.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let k = CGFloat(pixels) / 1024
        context.cgContext.scaleBy(x: k, y: k)
        func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                         xRadius: radius, yRadius: radius)
        }
        let navy = NSColor(srgbRed: 0.05, green: 0.1, blue: 0.24, alpha: 1)
        let blue = NSColor(srgbRed: 0.12, green: 0.32, blue: 0.61, alpha: 1)
        NSGradient(starting: navy, ending: blue)!.draw(in: tile(100,100,824,824,185), angle: 65)
        NSColor.white.withAlphaComponent(0.84).setFill()
        tile(226,218,176,588,42).fill()
        tile(448,218,350,148,42).fill()
        NSColor(srgbRed: 0.32, green: 0.95, blue: 0.83, alpha: 1).setFill()
        tile(448,412,350,394,42).fill()
        let home = NSBezierPath()
        home.move(to: NSPoint(x: 505,y: 624))
        for (x,y) in [(623,727),(741,624),(714,624),(714,508),(646,508),(646,578),
                      (600,578),(600,508),(532,508),(532,624)] {
            home.line(to: NSPoint(x: x,y: y))
        }
        home.close()
        navy.setFill()
        home.fill()
        NSGraphicsContext.current = nil
        let suffix = scale == 2 ? "@2x" : ""
        let file = root.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
