import AppKit

/// A temporary click-through dimmer. Never apply it to a different screen on disconnect.
@MainActor final class Shade {
    private let window: NSWindow = {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.isOpaque = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = .statusBar
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return w
    }()

    func clear() { window.orderOut(nil) }

    func set(_ percent: Int, on id: String) -> Bool {
        guard let screen = NSScreen.screens.first(where: { Monitor.externalID($0) == id }) else {
            clear()
            return false
        }
        if percent >= 100 { clear(); return true }
        window.setFrame(screen.frame, display: true)
        window.alphaValue = 0.8 * (1 - CGFloat(max(0, percent)) / 100)
        window.orderFrontRegardless()
        return window.isVisible && window.screen == screen
    }
}
