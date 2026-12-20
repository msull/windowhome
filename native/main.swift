import AppKit
import Carbon

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "WindowHome"

func placement(_ path: String, screens: [String: [CGFloat]], bundle: String, slot: Int,
               selection: [String: Any]?) throws -> [CGFloat] {
    var request: [String: Any] = ["screens": screens, "bundle": bundle, "slot": slot]
    request["selection"] = selection
    let output = try query(path, request)
    guard let frame = output.frame, frame.count == 4 else { throw Problem("Invalid layout.") }
    return frame
}

struct LayoutResponse: Decodable {
    let markers: [Marker]?
    let frame: [CGFloat]?
    let error: String?
}

func query(_ path: String, _ request: [String: Any]) throws -> LayoutResponse {
    let input = try JSONSerialization.data(withJSONObject: request)
    let result = wh_run(path, String(decoding: input, as: UTF8.self))
    defer { wh_free(result) }
    let output = try JSONDecoder().decode(LayoutResponse.self, from: Data(String(cString: result).utf8))
    if let error = output.error { throw Problem(error) }
    return output
}

final class Controller: NSObject, NSApplicationDelegate {
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let path = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WindowHome/layouts.json").path
    var panels: [NSPanel] = []
    var hotkeys: [EventHotKeyRef] = []
    let moveOnce = 30
    let previewTag = 31
    let preview = Preview()
    var restore: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "rectangle.split.2x2", accessibilityDescription: appName)
        status.button?.toolTip = appName
        let menu = NSMenu()
        status.menu = menu
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let data else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x57484F4D
            else { return OSStatus(eventNotHandledErr) }
            let controller = Unmanaged<Controller>.fromOpaque(data).takeUnretainedValue()
            DispatchQueue.main.async { controller.performAction(Int(id.id)) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        func addCommand(_ name: String, tag: Int, key: Int? = nil, label: String = "", shift: Bool = false) {
            var title = name
            if let key {
                let modifiers = controlKey | optionKey | cmdKey | (shift ? shiftKey : 0)
                var ref: EventHotKeyRef?
                let id = EventHotKeyID(signature: 0x57484F4D, id: UInt32(tag))
                if installed == noErr && RegisterEventHotKey(UInt32(key), UInt32(modifiers), id,
                    GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                    hotkeys.append(ref)
                    title += "     ⌃⌥" + (shift ? "⇧" : "") + "⌘" + label
                } else { title += "    (shortcut unavailable)" }
            }
            let item = menu.addItem(withTitle: title, action: #selector(chosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
        }
        addCommand("Move with Grid…", tag: moveOnce, key: kVK_ANSI_G, label: "G")
        addCommand("Preview", tag: previewTag, key: kVK_ANSI_P, label: "P")
        menu.addItem(.separator())
        addCommand("Maximize or Move to Next Display", tag: Arrow.maximize.rawValue, key: kVK_UpArrow, label: "↑")
        addCommand("Full Width", tag: Arrow.fullWidth.rawValue, key: kVK_DownArrow, label: "↓")
        addCommand("Left Half Width", tag: Arrow.left.rawValue, key: kVK_LeftArrow, label: "←")
        addCommand("Right Half Width", tag: Arrow.right.rawValue, key: kVK_RightArrow, label: "→")
        let keys = [kVK_ANSI_H,kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5]
        for mode in 0...2 {
            menu.addItem(.separator())
            menu.addItem(withTitle: ["Move focused window","Select and save","Keep current position"][mode], action: nil, keyEquivalent: "")
            for slot in 0...5 {
                let name = slot == 0 ? "App home" : "Work zone \(slot)"
                let key = mode == 2 ? (slot == 0 ? kVK_ANSI_K : nil) : keys[slot]
                let label = mode == 2 ? "K" : (slot == 0 ? "H" : String(slot))
                addCommand(name, tag: mode*10+slot, key: key, label: label, shift: mode == 1)
            }
        }
        menu.addItem(.separator())
        if CommandLine.arguments.contains("--check-hotkeys") {
            print("Registered \(hotkeys.count) of 19 shortcuts on \(NSScreen.screens.count) screens")
            exit(hotkeys.count == 19 ? 0 : 1)
        }
        menu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        if let button = status.button { LaunchSplash.show(for: button) }
    }

    @objc func chosen(_ item: NSMenuItem) {
        DispatchQueue.main.async { self.performAction(item.tag) }
    }

    func report(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = appName
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    func performAction(_ tag: Int) {
        if !panels.isEmpty { closeGrid(); return }
        if preview.visible {
            preview.hide()
            if tag == previewTag { return }
        }
        do {
            if tag == previewTag {
                let screens = try displays()
                let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
                let response = try query(path, ["screens": screens, "preview": bundle])
                guard let markers = response.markers else { throw Problem("Invalid preview.") }
                preview.show(markers, screens: screens)
                return
            }
            let window = try Window()
            if let arrow = Arrow(rawValue: tag) {
                let target = try arrow.target(window.frame(), on: usableFrames(NSScreen.screens))
                try window.move(target)
                return
            }
            let screens = try displays()
            let slot = tag % 10
            let bundle = window.app.bundleIdentifier ?? ""
            if tag / 10 == 1 || tag == moveOnce {
                let transient = tag == moveOnce
                restore = window.app
                for screen in NSScreen.screens {
                    guard let id = screen.uuid else { continue }
                    let panel = GridPanel(contentRect: screen.visibleFrame, styleMask: [.borderless],
                                          backing: .buffered, defer: false)
                    panel.level = .floating
                    panel.acceptsMouseMovedEvents = true
                    panel.isOpaque = false
                    panel.backgroundColor = .clear
                    panel.hidesOnDeactivate = false
                    let grid = Grid(frame: NSRect(origin: .zero, size: screen.visibleFrame.size))
                    grid.title = slot == 0 ? "Home for " + (window.app.localizedName ?? bundle) : "Work zone \(slot)"
                    if transient { grid.title = "Move once · No changes to saved positions" }
                    grid.began = { [weak self] active in
                        for panel in self?.panels ?? [] {
                            if let other = panel.contentView as? Grid, other !== active { other.reset() }
                        }
                    }
                    grid.finish = { [weak self] cells in
                        guard let self else { return }
                        self.closeGrid()
                        guard let cells else { return }
                        do {
                            guard try displays() == screens else { throw Problem("Displays changed. Try again.") }
                            let frame = try placement(self.path, screens: screens, bundle: bundle, slot: slot,
                                                      selection: [transient ? "move" : "grid": ["display": id, "cells": cells]])
                            try window.move(frame)
                        } catch { self.report(error) }
                    }
                    panel.contentView = grid
                    panels.append(panel)
                    panel.orderFrontRegardless()
                    panel.makeFirstResponder(grid)
                }
                NSApp.activate(ignoringOtherApps: true)
                panels.first?.makeKeyAndOrderFront(nil)
            } else {
                let selection = tag >= 20 ? ["frame": try window.frame()] : nil
                let frame = try placement(path, screens: screens, bundle: bundle, slot: slot, selection: selection)
                if selection == nil { try window.move(frame) }
                else {
                    status.button?.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Position kept")
                    DispatchQueue.main.asyncAfter(deadline: .now()+0.8) {
                        self.status.button?.image = NSImage(systemSymbolName: "rectangle.split.2x2", accessibilityDescription: appName)
                    }
                }
            }
        } catch { report(error) }
    }

    func closeGrid() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        restore?.activate(options: [])
        restore = nil
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        preview.hide()
        if !panels.isEmpty { closeGrid() }
    }
}

if CommandLine.arguments.contains("--self-test") {
    let primary = CGRect(x: 0, y: 25, width: 1440, height: 850)
    let left = CGRect(x: -1201, y: -200, width: 1201, height: 900)
    let screens = [primary, left]
    let spanning: [CGFloat] = [-400, 73, 500, 375]
    let maximized: [CGFloat] = [-1201, -200, 1201, 900]
    let first: [CGFloat] = [0, 25, 1440, 850]
    precondition(Arrow.maximize.target(spanning, on: screens) == maximized)
    precondition(Arrow.maximize.target(maximized, on: screens) == first)
    precondition(Arrow.maximize.target(first, on: screens) == maximized)
    precondition(Arrow.maximize.target(first, on: [primary]) == first)
    precondition(Arrow.fullWidth.target(spanning, on: screens) == [-1201, 73, 1201, 375])
    precondition(Arrow.left.target(spanning, on: screens) == [-1201, 73, 600, 375])
    precondition(Arrow.right.target(spanning, on: screens) == [-601, 73, 601, 375])
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("layouts.json").path
    let displays: [String:[CGFloat]] = ["upper": [-100,-800,1200,800]]
    let save = try placement(file, screens: displays, bundle: "test", slot: 0,
                             selection: ["grid": ["display":"upper", "cells":[0,0,5,7]]])
    let load = try placement(file, screens: displays, bundle: "test", slot: 0, selection: nil)
    precondition(save == load && load == [-100,-800,600,800])
    let before = try Data(contentsOf: URL(fileURLWithPath: file))
    var selection = GridSelection()
    precondition(selection.click([11,7]) == nil)
    selection.hover([7,1])
    precondition(selection.end == [7,1])
    let cells = selection.click([6,0])!
    let once = try placement(file, screens: displays, bundle: "", slot: 0,
                             selection: ["move": ["display":"upper", "cells":cells]])
    let after = try Data(contentsOf: URL(fileURLWithPath: file))
    precondition(once == [500,-800,600,800] && before == after)
    let preview = try query(file, ["screens": displays, "preview": "test"])
    let home = preview.markers!.first!
    precondition(home.slot == 0 && home.display == "upper")
    let rect = home.localRect(on: displays["upper"]!)
    precondition(rect == CGRect(x: 0, y: 0, width: 600, height: 800))
    var badges: [CGRect] = []
    for slot in 0...5 {
        let shared = CGRect(x: 0, y: 0, width: 100, height: 80)
        let badge = PreviewRegion(slot: slot, rect: shared).badge(in: rect, avoiding: badges)
        precondition(!badge.isEmpty && rect.contains(badge))
        precondition(!badges.contains(where: { $0.intersects(badge) }))
        badges.append(badge)
    }
    let unchanged = try Data(contentsOf: URL(fileURLWithPath: file))
    precondition(before == unchanged)
    print("WindowHome arrows, grid, preview and bridge OK")
} else {
    let app = NSApplication.shared
    let controller = Controller()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(controller) { app.run() }
}
