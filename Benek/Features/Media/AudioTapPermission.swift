import Foundation

/// Permission state of "System Audio Recording" (kTCCServiceAudioCapture). There is no public API for it, so
/// TCC's preflight function is looked up at runtime; if it is not found the state counts as "unknown" and the tap is still attempted.
nonisolated enum AudioTapPermission {
    enum Status { case granted, denied, undetermined }

    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int

    private static let preflight: Preflight? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let symbol = dlsym(handle, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(symbol, to: Preflight.self)
    }()

    static func status() -> Status {
        guard let preflight else { return .undetermined }
        switch preflight("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .undetermined
        }
    }
}
