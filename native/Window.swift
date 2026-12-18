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

func displays() throws -> [String: [CGFloat]] {
    guard let primary = NSScreen.screens.first else { throw Problem("No display available.") }
    var frames: [String: [CGFloat]] = [:]
    for screen in NSScreen.screens {
        guard let id = screen.uuid, frames[id] == nil else { throw Problem("Ambiguous display identity.") }
        let f = screen.visibleFrame
        frames[id] = [f.minX, primary.frame.maxY - f.maxY, f.width, f.height]
    }
    return frames
}

struct Window {
    let app: NSRunningApplication
    let element: AXUIElement

    init() throws {
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            throw Problem("Allow WindowHome in System Settings → Privacy & Security → Accessibility, then retry.")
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
