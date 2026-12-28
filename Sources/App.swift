// Starts the app, places the island and opens it when the pointer arrives.

import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class IslandPanel: NSPanel {
    // Only takes the keyboard when a text field is clicked. The app you are in stays active.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && isTextField(at: event.locationInWindow) { makeKey() }
        super.sendEvent(event)
    }

    private func isTextField(at point: NSPoint) -> Bool {
        var view = contentView?.hitTest(point)
        while let current = view {
            if current is NSTextField || current is NSText { return true }
            view = current.superview
        }
        return false
    }

    // Let the window sit on top of the menu bar instead of being pushed below it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class IslandHostingView: NSHostingView<IslandView> {
    // Buttons react to the first click even though another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Sits behind the island and takes files dropped on it.
final class DropView: NSView {
    var onHover: (Bool) -> Void = { _ in }
    var onMove: (CGFloat) -> Void = { _ in }    // across from the middle: below 0 is left
    var onDrop: ([URL]) -> Void = { _ in }

    private func files(_ sender: NSDraggingInfo) -> [URL] {
        // Ignore files dragged out of the shelf itself.
        guard sender.draggingSource == nil else { return [] }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let found = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)
        return found as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files(sender).isEmpty else { return [] }
        onHover(true)
        onMove(convert(sender.draggingLocation, from: nil).x - bounds.midX)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files(sender).isEmpty else { return [] }
        onMove(convert(sender.draggingLocation, from: nil).x - bounds.midX)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onHover(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let dropped = files(sender)
        if !dropped.isEmpty { onDrop(dropped) }
        onHover(false)
        return !dropped.isEmpty
    }
}

// The objects the whole app shares.
@MainActor
final class Core {
    let store: SettingsStore
    let hub: FeatureHub
    let state: IslandState

    init() {
        let newStore = SettingsStore()
        let newHub = FeatureHub(store: newStore)
        store = newStore
        hub = newHub
        state = IslandState(store: newStore, hub: newHub)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let core = Core()
    private var store: SettingsStore { core.store }
    private var hub: FeatureHub { core.hub }
    private var state: IslandState { core.state }

    private var panel: IslandPanel?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var loginItem: NSMenuItem?
    private var mouseMonitor: Any?
    private var closeWatcher: Timer?
    private var screenFrame = NSRect.zero
    private var openPending = false
    private var dragCount = 0
    private var localMonitor: Any?
    private var dataWatcher: AnyCancellable?
    private var display = DisplayChoice.notch
    private var waitForLeave = false
    private var swipe: CGFloat = 0
    private var swiped = false
    private var pointerWatcher: Timer?
    private var showUntil = Date.distantPast
    private var shownOverFullScreen = true
    private var shownPage = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        turnOffSmartTyping()
        store.showIsland = { [weak self] in self?.replayOpening() }
        store.testClosed = { [weak self] in self?.testClosed() }
        SoundFeature.chooseStyle = { [weak self] style in self?.store.data.look.volumeStyle = style }
        LightsFeature.chooseStyle = { [weak self] style in self?.store.data.look.lightStyle = style }
        state.openSettings = { [weak self] in self?.showSettings() }
        makeMainMenu()
        makeStatusMenu()
        makePanel()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.placePanel() }
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged]
        ) { [weak self] event in
            let type = event.type
            Task { @MainActor in self?.pointerEvent(type) }
        }
        watchKeysAndSwipes()
        shownOverFullScreen = store.data.overFullScreen
        shownPage = store.data.selectedPage
        dataWatcher = store.$data.dropFirst().sink { [weak self] data in
            self?.settingsChanged(data)
        }
        if store.data.seenVersion < 4 {
            showSettings()
        }
        if store.data.seenVersion < 5 {
            store.updateCorners()
        }
        if store.data.seenVersion < 7 {
            let themes = Theme.all + store.data.themes
            if let match = themes.first(where: { $0.look.matches(store.data.look) }) {
                store.data.baseTheme = match.id
            }
            store.data.openDelay = store.data.openDelay > 0.2 ? 0.3 : (store.data.openDelay < 0.05 ? 0 : 0.06)
            store.data.seenVersion = 7
        }
    }

    // macOS only reports pointer moves over other apps. While Tweetlight itself is
    // in front, for example with Settings open, it has to look for itself.
    func applicationDidBecomeActive(_ notification: Notification) {
        pointerWatcher?.invalidate()
        pointerWatcher = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkPointer() }
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        pointerWatcher?.invalidate()
        pointerWatcher = nil
    }

    private func checkPointer() {
        let isPressed = NSEvent.pressedMouseButtons & 1 == 1
        if store.data.openMode == .click && isPressed {
            pointerEvent(.leftMouseDown)
        } else if !isPressed {
            pointerEvent(.mouseMoved)
        }
    }

    // Curly quotes and long dashes would break shell commands typed in Settings.
    private func turnOffSmartTyping() {
        for key in ["NSAutomaticQuoteSubstitutionEnabled", "NSAutomaticDashSubstitutionEnabled",
                    "NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticTextReplacementEnabled"] {
            UserDefaults.standard.set(false, forKey: key)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.save()
    }

    // Opening the app again while it runs shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    // MARK: Island window

    private func settingsChanged(_ data: SettingsData) {
        if data.overFullScreen != shownOverFullScreen {
            shownOverFullScreen = data.overFullScreen
            panel?.collectionBehavior = spaces(data)
        }
        if data.selectedPage != shownPage {
            shownPage = data.selectedPage
            Task { hub.updateVisible() }
        }
        if data.display != display {
            display = data.display
            placePanel()
        }
    }

    // Shows a sample activity beside the notch on the real screen, to check it can be seen.
    private func testClosed() {
        if state.isOpen { closeIsland() }
        hub.showSample()
    }

    // Opens the island on the notch for a moment.
    private func showBriefly() {
        showUntil = Date().addingTimeInterval(2.5)
        openIsland()
    }

    // Closes the island if it is open, then opens it again.
    private func replayOpening() {
        let wasOpen = state.isOpen
        if wasOpen { closeIsland() }
        Task {
            if wasOpen { try? await Task.sleep(nanoseconds: 450_000_000) }
            showBriefly()
        }
    }

    private func spaces(_ data: SettingsData) -> NSWindow.CollectionBehavior {
        var result: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle,
                                                   .canJoinAllApplications]
        if data.overFullScreen { result.insert(.fullScreenAuxiliary) }
        return result
    }

    private func makePanel() {
        display = store.data.display
        let newPanel = IslandPanel(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.hidesOnDeactivate = false
        newPanel.isReleasedWhenClosed = false
        newPanel.ignoresMouseEvents = true
        // Above the menu bar and full-screen apps. Newer macOS versions can draw the menu bar
        // over lower levels, which hid everything shown beside the notch while closed.
        newPanel.level = .screenSaver
        newPanel.becomesKeyOnlyIfNeeded = true
        newPanel.collectionBehavior = spaces(store.data)
        let host = IslandHostingView(rootView: IslandView(state: state, store: store, hub: hub))
        host.sizingOptions = []
        let drop = DropView(frame: NSRect(x: 0, y: 0, width: 700, height: 220))
        host.frame = drop.bounds
        host.autoresizingMask = [.width, .height]
        drop.addSubview(host)
        drop.registerForDraggedTypes([.fileURL])
        drop.onHover = { [weak self] inside in self?.fileDragMoved(inside: inside) }
        drop.onMove = { [weak self] across in self?.fileDragAt(across) }
        drop.onDrop = { [weak self] files in self?.filesDropped(files) }
        newPanel.contentView = drop
        panel = newPanel
        placePanel()
        newPanel.orderFrontRegardless()
    }

    private func placePanel() {
        // The first screen is the one with the menu bar.
        let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
        let chosen = display == .notch ? notched ?? NSScreen.screens.first : NSScreen.screens.first
        guard let panel, let screen = chosen else { return }
        screenFrame = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            state.notch = CGSize(width: screen.frame.width - left.width - right.width,
                                 height: screen.safeAreaInsets.top)
            state.hasNotch = true
        } else {
            state.notch = IslandLayout.pillSize
            state.hasNotch = false
        }
        // Room around the island for the shadow and the bounce.
        let width = IslandLayout.maxOpenWidth + 120
        let height = state.notch.height + state.topGap + IslandLayout.pageHeight + 60
        panel.setFrame(NSRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height,
                              width: width, height: height), display: true)
    }

    // MARK: Opening and closing

    private func pointerIsOnIsland(margin: CGFloat) -> Bool {
        let size = state.size
        let rect = NSRect(x: screenFrame.midX - size.width / 2 - margin,
                          y: screenFrame.maxY - size.height - state.topGap - margin,
                          width: size.width + margin * 2,
                          height: size.height + state.topGap + margin * 2)
        return rect.contains(NSEvent.mouseLocation)
    }

    private func pointerEvent(_ type: NSEvent.EventType) {
        switch type {
        case .leftMouseDown:
            dragCount = NSPasteboard(name: .drag).changeCount
            if store.data.openMode == .click && !state.isOpen && pointerIsOnIsland(margin: 1) {
                openIsland()
            }
        case .leftMouseDragged:
            openForFileDrag()
        default:
            if state.isOpen {
                closeIfPointerLeft()
            } else if waitForLeave {
                if !pointerIsOnIsland(margin: 4) { waitForLeave = false }
            } else if store.data.openMode == .hover {
                openAfterPause()
            }
        }
    }

    // Escape closes the island. Swiping sideways with two fingers changes the tab.
    private func watchKeysAndSwipes() {
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            let window = event.windowNumber
            if event.type == .keyDown {
                let code = event.keyCode
                let handled = MainActor.assumeIsolated { self?.keyPressed(code, window: window) ?? false }
                return handled ? nil : event
            }
            let x = event.scrollingDeltaX
            let y = event.scrollingDeltaY
            let began = event.phase.contains(.began)
            let moving = event.phase.contains(.changed)
            // Fingers or wheel moving up, whichever way "natural scrolling" is set.
            let up = (event.isDirectionInvertedFromDevice ? -y : y) * (event.hasPreciseScrollingDeltas ? 1 : 8)
            if event.momentumPhase.isEmpty && abs(y) > abs(x) {
                MainActor.assumeIsolated { self?.scrolledUp(up, window: window) }
            }
            MainActor.assumeIsolated { self?.scrolled(x: x, y: y, began: began, moving: moving, window: window) }
            return event
        }
    }

    private func keyPressed(_ code: UInt16, window: Int) -> Bool {
        guard code == 53, state.isOpen, window == panel?.windowNumber else { return false }
        waitForLeave = true
        showUntil = .distantPast
        closeIsland()
        return true
    }

    private func scrolledUp(_ amount: CGFloat, window: Int) {
        guard state.isOpen, window == panel?.windowNumber else { return }
        hub.currentPage?.scrolled(up: Double(amount), onLeft: NSEvent.mouseLocation.x < screenFrame.midX - 70)
    }

    private func scrolled(x: CGFloat, y: CGFloat, began: Bool, moving: Bool, window: Int) {
        guard state.isOpen, store.data.swipeTabs, window == panel?.windowNumber,
              hub.currentPage?.scrollsSideways != true else { return }
        if began {
            swipe = 0
            swiped = false
        }
        guard moving, !swiped, abs(x) > abs(y) else { return }
        swipe += x
        if abs(swipe) > 40 {
            swiped = true
            hub.movePage(by: swipe < 0 ? 1 : -1)
        }
    }

    private var isTyping: Bool {
        guard let panel, panel.isKeyWindow else { return false }
        return panel.firstResponder is NSText
    }

    // A file dragged towards the notch opens the shelf.
    private func openForFileDrag() {
        guard !state.isOpen, pointerIsOnIsland(margin: 30),
              let feature = hub.filesFeature ?? hub.airDrop else { return }
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != dragCount, board.types?.contains(.fileURL) == true else { return }
        openIsland()
        store.data.selectedPage = feature.id
    }

    private func fileDragMoved(inside: Bool) {
        let target = hub.filesFeature ?? hub.airDrop
        state.isDropTarget = inside && target != nil
        state.canAirDrop = inside && hub.airDrop != nil
        if !inside { state.dropOnAirDrop = false }
        if inside, let target { store.data.selectedPage = target.id }
    }

    // With AirDrop on, the right half of the island sends and the left half keeps on the shelf.
    private func fileDragAt(_ across: CGFloat) {
        let send = hub.airDrop != nil && (across > 0 || hub.filesFeature == nil)
        if state.dropOnAirDrop != send { state.dropOnAirDrop = send }
    }

    private func filesDropped(_ files: [URL]) {
        if state.dropOnAirDrop, let airDrop = hub.airDrop {
            airDrop.send(files)
        } else {
            hub.filesFeature?.receive(files: files)
        }
        state.dropOnAirDrop = false
    }

    private func openAfterPause() {
        guard !openPending, pointerIsOnIsland(margin: 1) else { return }
        openPending = true
        state.isHinting = true
        let pause = UInt64(store.data.openDelay * 1_000_000_000)
        Task {
            try? await Task.sleep(nanoseconds: pause)
            openPending = false
            state.isHinting = false
            if pointerIsOnIsland(margin: 1) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                openIsland()
            }
        }
    }

    private func openIsland() {
        guard !state.isOpen else { return }
        if store.data.openOnActive { hub.selectActivePage() }
        state.isOpen = true
        panel?.ignoresMouseEvents = false
        // Let the opening animation start before the tab loads its data.
        Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            if state.isOpen { hub.setIslandOpen(true) }
        }
        closeWatcher?.invalidate()
        closeWatcher = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.closeIfPointerLeft() }
        }
    }

    private func closeIfPointerLeft() {
        // Stay open while the button is down, so files can be dragged in and out.
        // Stay open while typing too. Clicking elsewhere ends that.
        guard state.isOpen, Date() > showUntil, !pointerIsOnIsland(margin: 10), !isTyping,
              NSEvent.pressedMouseButtons == 0 else { return }
        closeIsland()
    }

    private func closeIsland() {
        closeWatcher?.invalidate()
        closeWatcher = nil
        state.isOpen = false
        state.isDropTarget = false
        state.canAirDrop = false
        state.dropOnAirDrop = false
        panel?.ignoresMouseEvents = true
        hub.setIslandOpen(false)
        // Hand the keyboard back to the app you were using.
        if let panel, panel.isKeyWindow {
            panel.makeFirstResponder(nil)
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    // MARK: Settings

    @objc private func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(store: store, hub: hub, island: state))
            // The window can't be made smaller than what its contents need, so nothing gets cut off.
            host.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: host)
            window.title = "Tweetlight Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 860, height: 800))
            window.contentMinSize = NSSize(width: 560, height: 540)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // Lets go of the window, so its preview uses no power while Settings is closed.
    func windowWillClose(_ notification: Notification) {
        hub.previewFeature = nil
        Task { settingsWindow = nil }
    }

    // MARK: Menus

    private func makeStatusMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Tweetlight")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(menuItem("Settings…", #selector(showSettings), ","))
        let login = menuItem("Open at Login", #selector(toggleLogin), "")
        menu.addItem(login)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Quit Tweetlight", #selector(quitApp), "q"))
        item.menu = menu
        loginItem = login
        statusItem = item
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // Without an Edit menu, copy and paste would not work in the Settings window.
    private func makeMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(menuItem("Settings…", #selector(showSettings), ","))
        appMenu.addItem(menuItem("Quit Tweetlight", #selector(quitApp), "q"))
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(NSMenuItem.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApplication.shared.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem?.state = LoginItem.isOn ? .on : .off
    }

    @objc private func toggleLogin() {
        LoginItem.set(!LoginItem.isOn)
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t change the login setting"
            alert.informativeText = "Add Tweetlight yourself in System Settings > General > Login Items."
            alert.runModal()
        }
    }
}

@main
@MainActor
enum Launcher {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
