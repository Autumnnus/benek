import AppKit
import Observation
import OSLog
import ScreenCaptureKit
import SwiftUI
import Vision

/// Reads the QR code / barcode on screen: copies the content to the clipboard and offers to open it if it is a link.
/// The image is processed only on this Mac with Vision and is not stored.
@Observable
final class QRScanner {
    static let shared = QRScanner()

    enum State: Equatable { case scanning, found, notFound, denied }

    private(set) var state: State = .scanning
    private(set) var payload = ""
    private(set) var count = 0
    var url: URL? {
        guard let url = URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), ["http", "https", "mailto", "tel", "sms", "facetime"].contains(scheme) else { return nil }
        return url
    }

    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "qr")

    /// Scan the screen where the pointer is.
    func scan() {
        NotchManager.shared.closeForAttention()
        state = .scanning
        LiveActivityCenter.shared.show(.qr, for: 10)
        Task {
            // Let the notch closing animation finish.
            try? await Task.sleep(for: .milliseconds(350))
            guard let image = await capture() else {
                state = .denied
                LiveActivityCenter.shared.show(.qr, for: 6)
                return
            }
            let codes = await Self.detect(in: image)
            count = codes.count
            if let first = codes.first {
                payload = first
                state = .found
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(first, forType: .string)
                LiveActivityCenter.shared.show(.qr, for: 10)
            } else {
                state = .notFound
                LiveActivityCenter.shared.show(.qr, for: 3)
            }
            logger.notice("scan: \(codes.count, privacy: .public) code(s)")
        }
    }

    func openLink() {
        guard let url else { return }
        NSWorkspace.shared.open(url)
        LiveActivityCenter.shared.dismissTransient()
    }

    func openScreenRecordingSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        LiveActivityCenter.shared.dismissTransient()
    }

    private func capture() async -> CGImage? {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let mouse = NSEvent.mouseLocation
            let screenID = NSScreen.screens.first { $0.frame.contains(mouse) }?
                .deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == screenID }) ?? content.displays.first else { return nil }
            // Keep the notch's own window out of the image.
            let ours = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            let scale = NSScreen.screens.first { $0.frame.contains(mouse) }?.backingScaleFactor ?? 2
            configuration.width = Int(CGFloat(display.width) * scale)
            configuration.height = Int(CGFloat(display.height) * scale)
            configuration.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            logger.error("capture failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private nonisolated static func detect(in image: CGImage) async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                let handler = VNImageRequestHandler(cgImage: image)
                try? handler.perform([request])
                var seen = Set<String>()
                let codes = (request.results ?? []).compactMap(\.payloadStringValue).filter { seen.insert($0).inserted }
                continuation.resume(returning: codes)
            }
        }
    }

    func loadPreview() {
        payload = "https://developer.apple.com/design"
        count = 1
        state = .found
    }
}

struct QRLeading: View {
    @State private var scanner = QRScanner.shared

    var body: some View {
        Image(systemName: scanner.state == .found ? "qrcode" : (scanner.state == .scanning ? "qrcode.viewfinder" : "exclamationmark.triangle.fill"))
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(scanner.state == .notFound || scanner.state == .denied ? Color.orange : .white)
            .symbolEffect(.pulse, isActive: scanner.state == .scanning)
    }
}

struct QRTrailing: View {
    @State private var scanner = QRScanner.shared

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(scanner.state == .found ? Color.green.mix(with: .white, by: 0.3) : .white.opacity(0.8))
            .lineLimit(1)
    }

    private var title: String {
        switch scanner.state {
        case .scanning: String(localized: "Scanning…")
        case .found: String(localized: "Copied")
        case .notFound: String(localized: "No code found")
        case .denied: String(localized: "Needs permission")
        }
    }
}

struct QRBanner: View {
    @State private var scanner = QRScanner.shared

    var body: some View {
        HStack(spacing: 8) {
            switch scanner.state {
            case .found:
                Text(scanner.payload)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if scanner.count > 1 {
                    Text(verbatim: "+\(scanner.count - 1)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.5))
                        .help("There are more codes on screen; the first one was copied")
                }
                Spacer(minLength: 4)
                if scanner.url != nil {
                    PillButton(title: String(localized: "Open"), tint: .white, text: .black, symbol: "arrow.up.forward") { scanner.openLink() }
                }
            case .denied:
                Text("Allow Screen Recording to read the screen")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Open Settings"), tint: .white, text: .black) { scanner.openScreenRecordingSettings() }
            case .notFound:
                Text("Make sure the whole code is visible on screen")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
            case .scanning:
                EmptyView()
            }
        }
        .padding(.bottom, 4)
    }
}
