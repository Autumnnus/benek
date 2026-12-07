@preconcurrency import AVFoundation
import SwiftUI
import Observation

/// The "mirror" in the notch: shows the front camera in a small preview.
@Observable
final class MirrorController {
    static let shared = MirrorController()

    private(set) var isRunning = false
    private(set) var unavailableReason: String?

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "mirror.session")
    @ObservationIgnored private var configured = false

    func toggle() {
        isRunning ? stop() : start()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) { run() }
                else { unavailableReason = String(localized: "Camera access wasn’t allowed") }
            }
        default:
            unavailableReason = String(localized: "Camera access wasn’t allowed")
            isRunning = true
        }
    }

    func stop() {
        isRunning = false
        nonisolated(unsafe) let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    private func run() {
        if !configured {
            guard let device = AVCaptureDevice.default(for: .video)
                    ?? AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                                        mediaType: .video, position: .unspecified).devices.first,
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                unavailableReason = String(localized: "No camera found")
                isRunning = true
                return
            }
            session.beginConfiguration()
            session.sessionPreset = .medium
            session.addInput(input)
            session.commitConfiguration()
            configured = true
        }
        unavailableReason = nil
        isRunning = true
        nonisolated(unsafe) let session = self.session
        queue.async { if !session.isRunning { session.startRunning() } }
    }
}

struct MirrorView: View {
    @State private var mirror = MirrorController.shared

    var body: some View {
        ZStack {
            if let reason = mirror.unavailableReason {
                VStack(spacing: 6) {
                    Image(systemName: "video.slash.fill").font(.system(size: 20))
                    Text(reason).font(.system(size: 10.5, weight: .medium)).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.55))
            } else {
                CameraPreview(session: mirror.session)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .onTapGesture { mirror.stop() }
        .onDisappear { mirror.stop() }
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer = layer
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
