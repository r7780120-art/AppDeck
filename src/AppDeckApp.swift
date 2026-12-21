import AppKit
import SwiftUI

extension Notification.Name {
    static let appDeckWillShow = Notification.Name("appDeckWillShow")
    static let appDeckWillHide = Notification.Name("appDeckWillHide")
    static let appDeckRequestDismiss = Notification.Name("appDeckRequestDismiss")
    static let appDeckHoldQuitChanged = Notification.Name("appDeckHoldQuitChanged")
    static let appDeckCmdKeyChanged = Notification.Name("appDeckCmdKeyChanged")
    static let appDeckSwipeTab = Notification.Name("appDeckSwipeTab")
}

final class NativeAppsWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NativeAppsWindow?
    let store = AppStore()

    private var isPanelVisible = false
    private var isAnimating = false
    private var lastShowTime = Date.distantPast
    private var holdQuitTimer: Timer?
    private var isHoldingCmdQ = false
    private var eventMonitor: Any?
    private let holdQuitDuration: TimeInterval = 0.85
    private var swipeAccumX: CGFloat = 0
    private var swipeAccumY: CGFloat = 0
    private var swipeTriggered = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        ThreeFingerTapManager.shared.startTrackballPadBridge()
        setupMainMenu()
        setupHoldQuitMonitor()

        let contentView = ContentView(store: store)
        let hostingController = NSHostingController(rootView: contentView)

        let win = NativeAppsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1160, height: 800),
            styleMask: [.borderless, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.backgroundColor = .clear
        win.isOpaque = false
        win.hasShadow = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.fullScreenPrimary, .managed]
        win.minSize = NSSize(width: 860, height: 600)
        win.contentViewController = hostingController
        positionWindowAboveDock(win)

        self.window = win

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRequestDismiss),
            name: .appDeckRequestDismiss,
            object: nil
        )

        showPanel()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if isPanelVisible {
            // Avoid double-triggering right after becoming active from hidden state
            if Date().timeIntervalSince(lastShowTime) > 0.3 {
                hidePanel()
            }
        } else {
            showPanel()
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if !isPanelVisible && !isAnimating {
            showPanel()
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        cancelHoldQuit()
        if isPanelVisible && NSApp.keyWindow?.attachedSheet == nil {
            hidePanel()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ThreeFingerTapManager.shared.stop()
        holdQuitTimer?.invalidate()
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    @objc func application(_ application: NSApplication, open urls: [URL]) {
        showPanel()
        _ = store.importDroppedURLs(urls)
    }

    @objc private func handleRequestDismiss() {
        hidePanel()
    }

    @objc private func handleMenuQuit() {
        NSApp.terminate(nil)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu(title: "AppDeck")
        let quitItem = NSMenuItem(
            title: L("menu.quit"),
            action: #selector(handleMenuQuit),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    private func setupHoldQuitMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .scrollWheel, .swipe]) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .keyDown:
                let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
                let isQ = event.keyCode == 12 || event.charactersIgnoringModifiers?.lowercased() == "q"
                if mods == .command && isQ {
                    if !event.isARepeat {
                        self.startHoldQuit()
                    }
                    return nil
                }
            case .keyUp:
                let isQ = event.keyCode == 12 || event.charactersIgnoringModifiers?.lowercased() == "q"
                if self.isHoldingCmdQ && isQ {
                    self.cancelHoldQuit()
                    return nil
                }
            case .flagsChanged:
                if self.isHoldingCmdQ && !event.modifierFlags.contains(.command) {
                    self.cancelHoldQuit()
                }
                NotificationCenter.default.post(
                    name: .appDeckCmdKeyChanged,
                    object: nil,
                    userInfo: ["pressed": event.modifierFlags.contains(.command)]
                )
            case .swipe:
                guard event.window === self.window else { break }
                if event.deltaX < -0.5 {
                    NotificationCenter.default.post(name: .appDeckSwipeTab, object: nil, userInfo: ["delta": 1])
                } else if event.deltaX > 0.5 {
                    NotificationCenter.default.post(name: .appDeckSwipeTab, object: nil, userInfo: ["delta": -1])
                }
            case .scrollWheel:
                guard event.window === self.window, event.hasPreciseScrollingDeltas, event.momentumPhase == [] else {
                    break
                }
                switch event.phase {
                case .began:
                    self.swipeAccumX = 0
                    self.swipeAccumY = 0
                    self.swipeTriggered = false
                case .changed:
                    if self.swipeTriggered { break }
                    let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
                    self.swipeAccumX += dx
                    self.swipeAccumY += abs(event.scrollingDeltaY)
                    if abs(self.swipeAccumX) > 48 && abs(self.swipeAccumX) > self.swipeAccumY * 1.4 {
                        self.swipeTriggered = true
                        let delta = self.swipeAccumX < 0 ? 1 : -1
                        NotificationCenter.default.post(name: .appDeckSwipeTab, object: nil, userInfo: ["delta": delta])
                    }
                case .ended, .cancelled:
                    self.swipeAccumX = 0
                    self.swipeAccumY = 0
                    self.swipeTriggered = false
                default:
                    break
                }
            default:
                break
            }
            return event
        }
    }

    private func startHoldQuit() {
        guard !isHoldingCmdQ else { return }
        isHoldingCmdQ = true
        holdQuitTimer?.invalidate()
        NotificationCenter.default.post(
            name: .appDeckHoldQuitChanged,
            object: nil,
            userInfo: ["holding": true, "duration": holdQuitDuration]
        )
        holdQuitTimer = Timer.scheduledTimer(withTimeInterval: holdQuitDuration, repeats: false) { [weak self] _ in
            guard let self, self.isHoldingCmdQ else { return }
            self.isHoldingCmdQ = false
            NSApp.terminate(nil)
        }
    }

    private func cancelHoldQuit() {
        guard isHoldingCmdQ else { return }
        isHoldingCmdQ = false
        holdQuitTimer?.invalidate()
        holdQuitTimer = nil
        NotificationCenter.default.post(
            name: .appDeckHoldQuitChanged,
            object: nil,
            userInfo: ["holding": false]
        )
    }

    func showPanel() {
        guard let win = window, !isPanelVisible else { return }
        isPanelVisible = true
        isAnimating = true
        lastShowTime = Date()

        if win.isMiniaturized {
            win.deminiaturize(nil)
        }

        win.alphaValue = 1.0
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .appDeckWillShow, object: nil)
            ThreeFingerTapManager.shared.start()
            self.isAnimating = false
        }
    }

    func hidePanel() {
        guard let win = window, isPanelVisible else { return }
        isPanelVisible = false
        isAnimating = true
        ThreeFingerTapManager.shared.stop()

        NotificationCenter.default.post(name: .appDeckWillHide, object: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            if !self.isPanelVisible {
                win.orderOut(nil)
                NSApp.hide(nil)
            }
            self.isAnimating = false
        }
    }

    private func positionWindowAboveDock(_ win: NSWindow) {
        let screen = win.screen ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            win.center()
            return
        }
        let x = visibleFrame.midX - win.frame.width / 2
        let y = visibleFrame.minY + 24
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

@main
struct AppDeckLauncher {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}
