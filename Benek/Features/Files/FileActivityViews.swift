import SwiftUI

/// Download progress ring: spins when progress is unknown.
struct DownloadRing: View {
    let size: CGFloat
    @State private var downloads = DownloadMonitor.shared
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: downloads.fraction.map { max(0.04, $0) } ?? 0.28)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(downloads.fraction == nil && spin ? 270 : -90))
                .animation(downloads.fraction == nil
                           ? .linear(duration: 1).repeatForever(autoreverses: false) : .easeOut(duration: 0.3),
                           value: spin)
                .animation(.easeOut(duration: 0.3), value: downloads.fraction)
            Image(systemName: "arrow.down")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .onAppear { spin = true }
    }
}

/// Right wing: percentage or downloaded size.
struct DownloadStatusText: View {
    @State private var downloads = DownloadMonitor.shared

    var body: some View {
        Group {
            if let fraction = downloads.fraction {
                Text("\(Int((fraction * 100).rounded(.down)))%")
                    .contentTransition(.numericText())
            } else {
                Text(ByteCountFormatter.string(fromByteCount: downloads.totalBytes, countStyle: .file))
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(.white.opacity(0.9))
        .lineLimit(1)
        .animation(.easeOut(duration: 0.2), value: downloads.fraction)
    }
}

/// Row under the notch for a finished download or a new screenshot.
struct FileBanner: View {
    enum Kind { case download, screenshot }
    let kind: Kind

    var body: some View {
        HStack(spacing: 7) {
            switch kind {
            case .download:
                let url = DownloadMonitor.shared.finished
                if let url {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 20, height: 20)
                }
                Text(url?.lastPathComponent ?? String(localized: "Download"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .truncationMode(.middle)
            case .screenshot:
                Text(ScreenshotMonitor.shared.addedToShelf ? String(localized: "Added to Shelf — drag it anywhere") : String(localized: "Saved"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }
}

struct ScreenshotThumbnail: View {
    let height: CGFloat

    var body: some View {
        if let image = ScreenshotMonitor.shared.thumbnail {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: height * 1.5, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
        } else {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}
