import AppKit
import ApplicationServices

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension NSScreen {
    var uuid: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, id) as String
    }
}

func usableFrames(_ screens: [NSScreen]) throws -> [CGRect] {
    guard let primary = screens.first else { throw Problem("No display available.") }
    return screens.map {
        let f = $0.visibleFrame
        return CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
    }
}

func displays() throws -> [String: [CGFloat]] {
    let screens = NSScreen.screens
    var frames: [String: [CGFloat]] = [:]
    for (screen, f) in zip(screens, try usableFrames(screens)) {
        guard let id = screen.uuid, frames[id] == nil else { throw Problem("Ambiguous display identity.") }
        frames[id] = [f.minX, f.minY, f.width, f.height]
    }
    return frames
}

enum Arrow: Int {
    case maximize = 40, fullWidth, left, right

    func target(_ frame: [CGFloat], on screens: [CGRect]) -> [CGFloat] {
        let window = CGRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3])
        func overlap(_ index: Int) -> CGFloat {
            let rect = screens[index].intersection(window)
            return rect.isNull ? 0 : rect.width * rect.height
        }
        // usableFrames guarantees a nonempty list in macOS display order.
        let index = screens.indices.max { overlap($0) < overlap($1) }!
        let screen = screens[index]
        let split = screen.minX + floor(screen.width / 2)
        switch self {
        case .maximize:
            // Allow a point of rounding when reading back Accessibility bounds.
            let filled = abs(window.minX - screen.minX) <= 1 && abs(window.maxX - screen.maxX) <= 1
                && abs(window.minY - screen.minY) <= 1 && abs(window.maxY - screen.maxY) <= 1
            let dest = filled ? screens[(index + 1) % screens.count] : screen
            return [dest.minX, dest.minY, dest.width, dest.height]
        case .fullWidth:
            return [screen.minX, window.minY, screen.width, window.height]
        case .left:
            return [screen.minX, window.minY, split - screen.minX, window.height]
        case .right:
            return [split, window.minY, screen.maxX - split, window.height]
        }
    }
}

struct Window {
    let app: NSRunningApplication
    let element: AXUIElement

    init() throws {
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            throw Problem("Allow \(appName) in System Settings → Privacy & Security → Accessibility, then retry.")
        }
        guard let active = NSWorkspace.shared.frontmostApplication, active != .current else {
            throw Problem("Focus a window in another app first.")
        }
        app = active
        var value: CFTypeRef?
        let ax = AXUIElementCreateApplication(active.processIdentifier)
        guard AXUIElementCopyAttributeValue(ax, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw Problem("No focused window in this app.")
        }
        element = value as! AXUIElement
        var full: CFTypeRef?
        AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &full)
        if full as? Bool == true { throw Problem("Exit full screen first.") }
    }

    func frame() throws -> [CGFloat] {
        var point = CGPoint.zero, size = CGSize.zero
        func read(_ key: String) throws -> AXValue {
            var obj: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &obj) == .success,
                  let obj, CFGetTypeID(obj) == AXValueGetTypeID() else { throw Problem("Cannot read window bounds.") }
            return obj as! AXValue
        }
        guard AXValueGetValue(try read(kAXPositionAttribute), .cgPoint, &point),
              AXValueGetValue(try read(kAXSizeAttribute), .cgSize, &size) else { throw Problem("Invalid window bounds.") }
        return [point.x, point.y, size.width, size.height]
    }

    func move(_ rect: [CGFloat]) throws {
        var point = CGPoint(x: rect[0], y: rect[1])
        var size = CGSize(width: rect[2], height: rect[3])
        let position = AXValueCreate(.cgPoint, &point)!
        let dimensions = AXValueCreate(.cgSize, &size)!
        let resize = { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions) }
        // Shrink before crossing screens, then resize again on the destination.
        _ = resize()
        guard AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position) == .success
        else { throw Problem("This window refused to move.") }
        guard resize() == .success else { throw Problem("This window refused to resize.") }
    }
}
