import AppKit

enum LaunchSplash {
    static func show(for button: NSStatusBarButton) {
        guard let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        let frame = NSRect(x: area.midX - 48, y: area.midY - 48, width: 96, height: 96)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.animationBehavior = .none
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        panel.contentView = icon
        panel.orderFrontRegardless()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.68) {
            // Wait for macOS to finish positioning the status item before targeting it.
            let target = button.window?.convertToScreen(button.convert(button.bounds, to: nil))
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            NSAnimationContext.runAnimationGroup { animation in
                animation.duration = 0.32
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                if !reduceMotion, let target, !target.isEmpty, screen.frame.contains(NSPoint(x: target.midX, y: target.midY)) {
                    panel.animator().setFrame(NSRect(x: target.midX - 10, y: target.midY - 10,
                                                     width: 20, height: 20), display: true)
                }
                panel.animator().alphaValue = 0
            } completionHandler: {
                panel.orderOut(nil)
                // Leave the button's normal menu tracking and click handling intact.
                let original = button.image
                guard let filled = NSImage(systemSymbolName: "rectangle.split.2x2.fill",
                                           accessibilityDescription: button.toolTip) else { return }
                button.image = filled
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    if button.image === filled { button.image = original }
                }
            }
        }
    }
}
