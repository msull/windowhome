import AppKit
import Carbon

func placement(_ path: String, screens: [String: [CGFloat]], bundle: String, slot: Int,
               selection: [String: Any]?) throws -> [CGFloat] {
    var request: [String: Any] = ["screens": screens, "bundle": bundle, "slot": slot]
    request["selection"] = selection
    let input = try JSONSerialization.data(withJSONObject: request)
    let result = wh_run(path, String(decoding: input, as: UTF8.self))
    defer { wh_free(result) }
    let output = try JSONSerialization.jsonObject(with: Data(String(cString: result).utf8)) as? [String: Any]
    if let error = output?["error"] as? String { throw Problem(error) }
    guard let frame = output?["frame"] as? [NSNumber], frame.count == 4 else { throw Problem("Invalid layout.") }
    return frame.map { CGFloat($0.doubleValue) }
}

final class Controller: NSObject, NSApplicationDelegate {
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let path = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WindowHome/layouts.json").path
    var panels: [NSPanel] = []
    var hotkeys: [EventHotKeyRef] = []
    var restore: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "rectangle.split.2x2", accessibilityDescription: "WindowHome")
        status.button?.toolTip = "WindowHome"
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
        let keys = [kVK_ANSI_H,kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5]
        for mode in 0...2 {
            if mode > 0 { menu.addItem(.separator()) }
            menu.addItem(withTitle: ["Move focused window","Draw and save","Keep current position"][mode], action: nil, keyEquivalent: "")
            for slot in 0...5 {
                let tag = mode*10+slot
                var name = slot == 0 ? "App home" : "Work zone \(slot)"
                if mode < 2 || slot == 0 {
                    let modifiers = controlKey | optionKey | cmdKey | (mode == 1 ? shiftKey : 0)
                    let key = mode == 2 ? kVK_ANSI_K : keys[slot]
                    let label = mode == 2 ? "K" : (slot == 0 ? "H" : String(slot))
                    var ref: EventHotKeyRef?
                    let id = EventHotKeyID(signature: 0x57484F4D, id: UInt32(tag))
                    if installed == noErr && RegisterEventHotKey(UInt32(key), UInt32(modifiers), id,
                        GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                        hotkeys.append(ref)
                        name += "     ⌃⌥" + (mode == 1 ? "⇧" : "") + "⌘" + label
                    } else { name += "    (shortcut unavailable)" }
                }
                let item = menu.addItem(withTitle: name, action: #selector(chosen(_:)), keyEquivalent: "")
                item.target = self
                item.tag = tag
            }
        }
        menu.addItem(.separator())
        if CommandLine.arguments.contains("--check-hotkeys") {
            print("Registered \(hotkeys.count) of 13 shortcuts on \(NSScreen.screens.count) screens")
            exit(hotkeys.count == 13 ? 0 : 1)
        }
        menu.addItem(withTitle: "Quit WindowHome", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func chosen(_ item: NSMenuItem) {
        DispatchQueue.main.async { self.performAction(item.tag) }
    }

    func report(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "WindowHome"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    func performAction(_ tag: Int) {
        if !panels.isEmpty { closeGrid(); return }
        do {
            let window = try Window()
            let screens = try displays()
            let slot = tag % 10
            let bundle = window.app.bundleIdentifier ?? ""
            if tag / 10 == 1 {
                restore = window.app
                for screen in NSScreen.screens {
                    guard let id = screen.uuid else { continue }
                    let panel = GridPanel(contentRect: screen.visibleFrame, styleMask: [.borderless],
                                          backing: .buffered, defer: false)
                    panel.level = .floating
                    panel.isOpaque = false
                    panel.backgroundColor = .clear
                    panel.hidesOnDeactivate = false
                    let grid = Grid(frame: NSRect(origin: .zero, size: screen.visibleFrame.size))
                    grid.title = slot == 0 ? "Home for " + (window.app.localizedName ?? bundle) : "Work zone \(slot)"
                    grid.finish = { [weak self] cells in
                        guard let self else { return }
                        self.closeGrid()
                        guard let cells else { return }
                        do {
                            guard try displays() == screens else { throw Problem("Displays changed. Try again.") }
                            let frame = try placement(self.path, screens: screens, bundle: bundle, slot: slot,
                                                      selection: ["grid": ["display": id, "cells": cells]])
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
                        self.status.button?.image = NSImage(systemSymbolName: "rectangle.split.2x2", accessibilityDescription: "WindowHome")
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
        if !panels.isEmpty { closeGrid() }
    }
}

if CommandLine.arguments.contains("--self-test") {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("layouts.json").path
    let displays: [String:[CGFloat]] = ["upper": [-100,-800,1200,800]]
    let save = try placement(file, screens: displays, bundle: "test", slot: 0,
                             selection: ["grid": ["display":"upper", "cells":[0,0,5,7]]])
    let load = try placement(file, screens: displays, bundle: "test", slot: 0, selection: nil)
    precondition(save == load && load == [-100,-800,600,800])
    print("WindowHome bridge OK")
} else {
    let app = NSApplication.shared
    let controller = Controller()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(controller) { app.run() }
}
