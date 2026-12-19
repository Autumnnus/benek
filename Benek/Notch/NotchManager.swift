import AppKit
import Observation
import SwiftUI

/// Creates the notch windows per screen and dispatches mouse/keyboard events.
final class NotchManager {
    static let shared = NotchManager()

    private(set) var controllers: [CGDirectDisplayID: NotchWindowController] = [:]
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var fullscreenTimer: Timer?
    private var lyricPlacementTimer: Timer?

    func start() {
        rebuild()
        installMouseMonitors()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        })
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleFullscreenCheck()
                    self?.checkLyricPlacement()
                }
            })
        }
        // Window moves and resizes send no notification without Accessibility, so look once a second.
        // Each look is skipped unless a notch is showing lyrics.
        lyricPlacementTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkLyricPlacement() }
        }
        lyricPlacementTimer?.tolerance = 0.3
        observeSettings()
        observeHidingInputs()
        scheduleFullscreenCheck()
    }

    /// Rearranges the windows when the screen list or related settings change.
    func rebuild() {
        let screens = targetScreens()
        let ids = Set(screens.map(\.displayID))
        for (id, controller) in controllers where !ids.contains(id) {
            controller.close()
            controllers[id] = nil
        }
        for screen in screens {
            if let controller = controllers[screen.displayID] {
                controller.update(screen: screen)
            } else {
                controllers[screen.displayID] = NotchWindowController(screen: screen)
            }
        }
    }

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        switch AppSettings.shared.displayTarget {
        case .all:
            return screens
        case .builtIn:
            if let builtIn = screens.first(where: \.isBuiltIn) { return [builtIn] }
            return Array(screens.prefix(1))
        case .main:
            // The primary screen that carries the menu bar.
            return Array(screens.prefix(1))
        }
    }

    private func observeSettings() {
        withObservationTracking {
            let settings = AppSettings.shared
            _ = settings.displayTarget
            _ = settings.notchStyle
            _ = settings.hideFromScreenRecording
            _ = settings.openWidth
            _ = settings.closedWidthOffset
            _ = settings.closedHeightOffset
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.rebuild()
                self?.observeSettings()
            }
        }
    }

    private func observeHidingInputs() {
        withObservationTracking {
            let settings = AppSettings.shared
            _ = settings.hideInFullscreen
            _ = settings.hideInGameMode
            _ = settings.hiddenApps
            _ = FocusMonitor.shared.active
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.checkFullscreen()
                self?.observeHidingInputs()
            }
        }
    }

    // MARK: - Lock screen

    /// While locked, the main notch closes and stops interacting; if the setting is on, separate windows are shown on the lock screen.
    private(set) var isScreenLocked = false

    func setScreenLocked(_ locked: Bool) {
        isScreenLocked = locked
        let showOnLock = AppSettings.shared.showOnLockScreen
        for controller in controllers.values {
            controller.viewModel.isScreenLocked = locked
            if locked { controller.viewModel.close() }
            controller.viewModel.resetMouseCapture()
        }
        withAnimation(.notchActivity) {
            LiveActivityCenter.shared.lockedActive = locked && showOnLock
        }
        if locked && showOnLock {
            LockScreenController.shared.show()
        } else {
            LockScreenController.shared.hide()
        }
    }

    /// Via shortcut: open the notch on the screen where the mouse is, on the given tab; if it's already there, close it.
    func toggle(tab: NotchTab) {
        let mouse = NSEvent.mouseLocation
        let controller = controllers.values.first { $0.viewModel.geometry.screenFrame.contains(mouse) }
            ?? controllers.values.first
        guard let vm = controller?.viewModel else { return }
        if vm.isOpen && vm.tab == tab {
            vm.close()
        } else {
            vm.open(tab: tab)
        }
    }

    /// Opens the AI pet creation page in the notch on the screen where the mouse is, and gets it ready for typing.
    func showPetCreator() {
        let mouse = NSEvent.mouseLocation
        guard let controller = controllers.values.first(where: { $0.viewModel.geometry.screenFrame.contains(mouse) })
            ?? controllers.values.first else { return }
        let vm = controller.viewModel
        PetCreator.shared.refreshAgents()
        vm.open()
        vm.showsPetCreator = true
        // Don't close when the mouse leaves the notch while typing; it closes with the page's close button.
        vm.pin()
        NSApp.activate(ignoringOtherApps: true)
        controller.panel.makeKey()
    }

    /// Close open notches so an important question (e.g. agent permission) shows in the closed notch.
    func closeForAttention() {
        for controller in controllers.values where controller.viewModel.isOpen {
            controller.viewModel.close()
        }
    }

    // MARK: - Mouse

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.dispatch(event.type)
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.dispatch(event.type)
            return event
        }) { monitors.append(local) }
        if let middle = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown, handler: { [weak self] event in
            self?.controllers.values.forEach { $0.viewModel.handleOtherMouseDown() }
            return event
        }) { monitors.append(middle) }
        if let scroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            self?.controllers.values.forEach { $0.viewModel.handleScroll(event) }
            return event
        }) { monitors.append(scroll) }
    }

    private func dispatch(_ type: NSEvent.EventType) {
        // Don't open the notch while the desktop pet is being dragged; the next mouse move checks again after it's dropped.
        if DesktopPet.shared.isCarried { return }
        let location = NSEvent.mouseLocation
        for controller in controllers.values where !controller.isSuppressed {
            controller.viewModel.handleMouse(type, location: location)
        }
        // A window drag or resize usually ends with a mouse up: react without waiting for the timer.
        if type == .leftMouseUp {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.checkLyricPlacement()
            }
        }
    }

    // MARK: - Lyric placement

    /// Tells each notch that shows lyrics whether a window sits under its lyric row.
    private func checkLyricPlacement() {
        let candidates = controllers.values.map(\.viewModel).filter(\.wantsLyricPlacementCheck)
        guard !candidates.isEmpty else { return }
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]) ?? []
        let ownPID = ProcessInfo.processInfo.processIdentifier
        // CG coordinates have a top-left origin; convert to AppKit's bottom-left one.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let frames: [CGRect] = windows.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? pid_t) != ownPID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 60, bounds.height > 60 else { return nil }
            return CGRect(x: bounds.minX, y: primaryHeight - bounds.maxY, width: bounds.width, height: bounds.height)
        }
        for vm in candidates {
            let row = vm.lyricRowRect
            vm.setLyricsWindowBelow(frames.contains { $0.intersects(row) })
        }
    }

    // MARK: - Full screen

    private func scheduleFullscreenCheck() {
        // Once the Space transition animation finishes, the window list is correct.
        fullscreenTimer?.invalidate()
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFullscreen() }
        }
    }

    private func checkFullscreen() {
        let enabled = AppSettings.shared.hideInFullscreen
        let front = NSWorkspace.shared.frontmostApplication
        let fullscreen = fullscreenDisplays(frontPID: front?.processIdentifier)
        // The pet is always pulled in on full screen, regardless of the notch setting.
        DesktopPet.shared.setFullscreenDisplays(fullscreen)
        let gameMode = AppSettings.shared.hideInGameMode && (isGame(front) || FocusMonitor.shared.active?.isGaming == true)
        controllers.values.forEach { $0.setSuppressed(gameMode) }
        if gameMode { return }
        // Hide on every screen while apps from the list are frontmost.
        if let bundle = front?.bundleIdentifier, AppSettings.shared.hiddenApps.contains(bundle) {
            controllers.values.forEach { $0.viewModel.setFullscreenHidden(true) }
            return
        }
        for screen in NSScreen.screens {
            guard let controller = controllers[screen.displayID] else { continue }
            controller.viewModel.setFullscreenHidden(enabled && fullscreen.contains(screen.displayID))
        }
    }

    /// Screens fully covered by a window of the frontmost app.
    private func fullscreenDisplays(frontPID: pid_t?) -> Set<CGDirectDisplayID> {
        guard let frontPID else { return [] }
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]) ?? []
        // CG coordinates have a top-left origin.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let screens = NSScreen.screens.filter { screen in
            let cgFrame = CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY,
                                 width: screen.frame.width, height: screen.frame.height)
            return windows.contains { info in
                guard (info[kCGWindowOwnerPID as String] as? pid_t) == frontPID,
                      (info[kCGWindowLayer as String] as? Int) == 0,
                      let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return false }
                return bounds.equalTo(cgFrame)
            }
        }
        return Set(screens.map(\.displayID))
    }

    /// Turns on macOS Game Mode based on the app being in the "Games" category; we use the same criterion.
    private func isGame(_ app: NSRunningApplication?) -> Bool {
        guard let url = app?.bundleURL,
              let category = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        else { return false }
        return category == "public.app-category.games" || category.hasSuffix("-games")
    }
}
