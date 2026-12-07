import AppKit
import OSLog

/// The lock screen is drawn in loginwindow's own layer; normal window levels (including CGShieldingWindowLevel)
/// stay below it. If you open a separate SkyLight "space" with a very high absolute level and move windows there,
/// they appear above the lock screen. Private API; loaded with dlopen, silently disabled if not found.
enum LockScreenSpace {
    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindowsAndRemoveFromSpaces = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private static let log = Logger(subsystem: AppIdentity.subsystem, category: "lockscreen")

    private struct API {
        let connection: Int32
        let space: UInt64
        let addWindows: AddWindowsAndRemoveFromSpaces
    }

    /// The space is opened once and stays for the app's lifetime; it shows nothing while it has no windows.
    private static let api: API? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let mainID = dlsym(handle, "SLSMainConnectionID"),
              let create = dlsym(handle, "SLSSpaceCreate"),
              let setLevel = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(handle, "SLSShowSpaces"),
              let add = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces") else {
            log.error("SkyLight functions not found")
            return nil
        }
        let connection = unsafeBitCast(mainID, to: MainConnectionID.self)()
        let space = unsafeBitCast(create, to: SpaceCreate.self)(connection, 1, 0)
        guard space != 0 else {
            log.error("Could not open the lock screen space")
            return nil
        }
        _ = unsafeBitCast(setLevel, to: SpaceSetAbsoluteLevel.self)(connection, space, 400)
        _ = unsafeBitCast(show, to: ShowSpaces.self)(connection, [NSNumber(value: space)] as CFArray)
        log.info("Lock screen space ready: \(space)")
        return API(connection: connection, space: space,
                   addWindows: unsafeBitCast(add, to: AddWindowsAndRemoveFromSpaces.self))
    }()

    static var isAvailable: Bool { api != nil }

    /// Moves the window to the lock screen space. The window must already be on screen (windowNumber > 0).
    /// SLSShowSpaces and this function don't return a meaningful value (the same value comes back every time); it is only recorded.
    @discardableResult
    static func adopt(_ window: NSWindow) -> Bool {
        guard let api, window.windowNumber > 0 else { return false }
        let result = api.addWindows(api.connection, api.space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
        log.info("Window \(window.windowNumber) moved to the lock screen space (\(result))")
        return true
    }
}
