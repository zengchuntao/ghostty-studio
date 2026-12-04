import AppKit
import SwiftUI

/// NSHostingView subclass that accepts first mouse click immediately so controls
/// inside a non-activating NSPanel never require an extra click and never steal focus.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@main
@MainActor
enum GhosttyStudioMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = GhosttyStudioAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class GhosttyStudioAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: NonActivatingPanel!
    private var controller: StudioController!
    private var keyboardBridge: PanelKeyboardBridge!
    private var hotKeyManager: GlobalHotKeyManager!

    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var hasPositionedOnce = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        controller = StudioController()
        keyboardBridge = PanelKeyboardBridge()

        setupStatusItem()
        setupPanel()

        hotKeyManager = GlobalHotKeyManager { [weak self] in
            self?.togglePanel()
        }
        hotKeyManager.register()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopEventMonitors()
        hotKeyManager?.unregister()
    }

    // MARK: - Status Bar Setup

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }

        if let image = NSImage(
            systemSymbolName: "paintpalette.fill",
            accessibilityDescription: "Ghostty Studio"
        ) {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = "GS"
        }

        button.toolTip = "Ghostty Studio (⌥⇧G)"
        button.setAccessibilityTitle("Ghostty Studio")
        button.setAccessibilityIdentifier("studio.menubar.button")
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.target = self
        button.action = #selector(statusItemClicked(_:))
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showStatusContextMenu()
            return
        }
        togglePanel()
    }

    private func showStatusContextMenu() {
        guard let button = statusItem.button else { return }
        let menu = NSMenu()

        let toggleTitle = panel.isVisible ? "Hide Ghostty Studio" : "Open Ghostty Studio"
        let toggleItem = NSMenuItem(
            title: toggleTitle,
            action: #selector(menuTogglePanel),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let refreshItem = NSMenuItem(
            title: "Refresh Ghostty Windows",
            action: #selector(menuRefreshGhostty),
            keyEquivalent: ""
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Ghostty Studio",
            action: #selector(menuQuitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuTogglePanel() {
        togglePanel()
    }

    @objc private func menuRefreshGhostty() {
        controller.refreshGhosttyState()
    }

    @objc private func menuQuitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Non-Activating Panel Setup

    private func setupPanel() {
        let rect = NSRect(x: 0, y: 0, width: StudioStyle.panelWidth, height: StudioStyle.panelHeight)
        panel = NonActivatingPanel(contentRect: rect)
        panel.onEscapePressed = { [weak self] in
            self?.handleEscapeKey()
        }

        let rootView = StudioRootView(
            controller: controller,
            keyboardBridge: keyboardBridge,
            onClose: { [weak self] in
                self?.hidePanel()
            }
        )

        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = NSRect(origin: .zero, size: rect.size)
        panel.contentView = hostingView
    }

    // MARK: - Show / Hide (Zero Focus Steal, Never Reverts Committed Choices)

    func togglePanel() {
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        controller.beginSession()

        if !controller.isPinned || !hasPositionedOnce {
            if let anchorRect = statusButtonScreenRect() {
                panel.positionBelow(anchorRect: anchorRect)
            } else if let screen = NSScreen.main ?? NSScreen.screens.first {
                let vf = screen.visibleFrame
                let fallbackAnchor = NSRect(x: vf.maxX - 80, y: vf.maxY, width: 24, height: 24)
                panel.positionBelow(anchorRect: fallbackAnchor)
            }
            hasPositionedOnce = true
        }

        // CRITICAL: NEVER call NSApp.activate(ignoringOtherApps: true)!
        panel.orderFront(nil)
        startEventMonitors()
    }

    func hidePanel() {
        panel.orderOut(nil)
        stopEventMonitors()
    }

    private func handleEscapeKey() {
        hidePanel()
    }

    private func statusButtonScreenRect() -> NSRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        let rectInWindow = button.convert(button.bounds, to: nil)
        return window.convertToScreen(rectInWindow)
    }

    // MARK: - Event Monitors

    private func startEventMonitors() {
        stopEventMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.panel.isVisible, !self.controller.isPinned else { return }
                let clickPoint = NSEvent.mouseLocation
                if self.panel.frame.contains(clickPoint) {
                    return
                }
                if let buttonRect = self.statusButtonScreenRect(),
                   buttonRect.insetBy(dx: -3, dy: -3).contains(clickPoint) {
                    return
                }
                self.hidePanel()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }
            switch event.keyCode {
            case 53: // Escape closes panel without reverting committed selections
                self.handleEscapeKey()
                return nil
            case 125: // Down arrow moves visual highlight only
                if self.keyboardBridge.activeTab == .themes {
                    self.keyboardBridge.moveSelection(delta: 1)
                    return nil
                }
                return event
            case 126: // Up arrow moves visual highlight only
                if self.keyboardBridge.activeTab == .themes {
                    self.keyboardBridge.moveSelection(delta: -1)
                    return nil
                }
                return event
            case 36, 76: // Return / Keypad Enter commits highlighted row
                if let editor = self.panel.firstResponder as? NSTextView, editor.hasMarkedText() {
                    return event
                }
                if self.keyboardBridge.activeTab == .themes {
                    self.keyboardBridge.commitSelection()
                    return nil
                }
                return event
            default:
                return event
            }
        }
    }

    private func stopEventMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
