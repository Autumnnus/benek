import SwiftUI
import QuickLook
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct ShelfPage: View {
    let vm: NotchViewModel
    @State private var store = ShelfStore.shared
    @State private var shelfTargeted = false
    @State private var airDropTargeted = false
    @State private var convertTargeted = false
    @State private var previewURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .foregroundStyle(.white.opacity(shelfTargeted ? 0.6 : (vm.isDraggingFiles ? 0.3 : 0.12)))
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.white.opacity(shelfTargeted ? 0.08 : 0.03))
                    )

                if store.items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 22, weight: .medium))
                            .symbolEffect(.bounce, value: shelfTargeted)
                        Text("Drop files here")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Then drag them out wherever you need them")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .foregroundStyle(.white.opacity(0.75))
                } else {
                    Group {
                                                // Off-screen rendering cannot draw inside a scroll view; in the preview the items are laid out directly.
                        if PreviewRenderer.isRendering {
                            itemRow.frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                itemRow.animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.items)
                            }
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Button {
                            withAnimation { store.clear() }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.35))
                        }
                        .buttonStyle(.plain)
                        .help("Clear Shelf")
                        .padding(7)
                    }
                }
            }
            .if(!PreviewRenderer.isRendering) { view in
                view.onDrop(of: ShelfStore.acceptedTypes, isTargeted: $shelfTargeted) { providers in
                    store.add(providers: providers)
                    vm.endFileDrag()
                    return true
                }
            }

            VStack(spacing: 8) {
                ConvertZone(targeted: $convertTargeted, highlight: vm.isDraggingFiles) { urls in
                    vm.endFileDrag()
                    store.add(urls: urls)
                    store.pendingConversion = urls
                } onTap: {
                    store.pendingConversion = store.items.map(\.url)
                }
                AirDropZone(targeted: $airDropTargeted, highlight: vm.isDraggingFiles) { urls in
                    vm.endFileDrag()
                    store.airDrop(urls)
                } onTap: {
                    store.airDrop(store.items.map(\.url))
                }
            }
            .frame(width: 104)
        }
        .overlay {
            if !store.pendingConversion.isEmpty || store.conversionProgress != nil || store.conversionError != nil
                || store.conversionNotice != nil {
                ConversionOverlay(store: store)
                    .transition(.blurFade)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.pendingConversion)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.conversionProgress == nil)
        .onAppear { store.pruneMissing() }
        .quickLookPreview($previewURL, in: store.items.map(\.url))
        .onChange(of: previewURL) { old, new in
                        // Do not let the notch close while the preview window is open.
            if old == nil, new != nil { vm.interactionLocks += 1 }
            if old != nil, new == nil { vm.interactionLocks = max(0, vm.interactionLocks - 1) }
        }
    }
}

private extension ShelfPage {
    var itemRow: some View {
        HStack(spacing: 6) {
            ForEach(store.items) { item in
                ShelfItemView(item: item, previewURL: $previewURL)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 10)
    }
}

private struct ShelfItemView: View {
    let item: ShelfItem
    @Binding var previewURL: URL?
    @State private var thumbnail: NSImage?
    @State private var hovering = false

        /// The file's own icon if the file is in place; otherwise (deleted or sample file) the icon for its type.
    private static func icon(for url: URL) -> NSImage {
        if FileManager.default.fileExists(atPath: url.path) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: url.pathExtension) ?? .data)
    }

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(nsImage: Self.icon(for: item.url)).resizable()
                }
            }
            .frame(width: 48, height: 48)
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)

            Text(item.url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(width: 70, height: 26, alignment: .top)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0)))
        .onHover { hovering = $0 }
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
        }
        .onTapGesture(count: 2) {
            NSWorkspace.shared.open(item.url)
        }
        .contextMenu {
            Button("Quick Look") { previewURL = item.url }
            Button("Open") { NSWorkspace.shared.open(item.url) }
            Button(String(localized: "shelf.menu.showInFinder", defaultValue: "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Send with AirDrop") { ShelfStore.shared.airDrop([item.url]) }
            let available = FileConverter.availableFormats(for: [item.url])
            let formats = available.filter { !$0.isTool }
            if !formats.isEmpty {
                Menu("Convert") {
                    ForEach(formats) { format in
                        Button(format.title) { ShelfStore.shared.convert([item.url], to: format) }
                    }
                }
            }
            if available.contains(.shrink) {
                Button("Shrink") { ShelfStore.shared.convert([item.url], to: .shrink) }
            }
            if available.contains(.text) {
                Button(String(localized: "shelf.menu.copyText", defaultValue: "Copy Text")) { ShelfStore.shared.convert([item.url], to: .text) }
            }
            Button("Compress to ZIP") { ShelfStore.shared.convert([item.url], to: .zip) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
            Divider()
            Button("Remove from Shelf", role: .destructive) {
                withAnimation { ShelfStore.shared.remove(item) }
            }
        }
        .help(item.url.path)
        .task(id: item.url) {
            guard !PreviewRenderer.isRendering else { return }
            let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 96, height: 96),
                                                       scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                thumbnail = rep.nsImage
            }
        }
    }
}

private struct AirDropZone: View {
    @Binding var targeted: Bool
    var highlight: Bool
    let onDrop: ([URL]) -> Void
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "dot.radiowaves.up.forward")
                .font(.system(size: 16, weight: .medium))
                .symbolEffect(.variableColor.iterative, isActive: targeted)
            Text("AirDrop")
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(targeted ? Color.blue : .white.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(targeted ? Color.blue.opacity(0.18) : .white.opacity(hovering || highlight ? 0.09 : 0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(targeted ? Color.blue.opacity(0.7) : .clear, lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .onHover { hovering = $0 }
        .onTapGesture(perform: onTap)
        .help("Send the files on the Shelf with AirDrop")
        .if(!PreviewRenderer.isRendering) { view in
            view.onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            let group = DispatchGroup()
            let collector = URLCollector()
            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { collector.append(url) }
                    group.leave()
                }
            }
            group.notify(queue: .main) { onDrop(collector.urls) }
            return true
            }
        }
        .animation(.easeOut(duration: 0.15), value: targeted)
    }
}

private nonisolated final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []
    nonisolated func append(_ url: URL) { lock.withLock { storage.append(url) } }
    nonisolated var urls: [URL] { lock.withLock { storage } }
}

/// Dropping files opens the format picker.
private struct ConvertZone: View {
    @Binding var targeted: Bool
    var highlight: Bool
    let onDrop: ([URL]) -> Void
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .symbolEffect(.rotate, isActive: targeted)
            Text("Convert")
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(targeted ? Color.purple.mix(with: .white, by: 0.3) : .white.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(targeted ? Color.purple.opacity(0.22) : .white.opacity(hovering || highlight ? 0.09 : 0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(targeted ? Color.purple.opacity(0.7) : .clear, lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onHover { hovering = $0 }
        .onTapGesture(perform: onTap)
        .help("Convert or compress the files on the Shelf")
        .if(!PreviewRenderer.isRendering) { view in
            view.onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                let group = DispatchGroup()
                let collector = URLCollector()
                for provider in providers {
                    group.enter()
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        if let url { collector.append(url) }
                        group.leave()
                    }
                }
                group.notify(queue: .main) { onDrop(collector.urls) }
                return true
            }
        }
        .animation(.easeOut(duration: 0.15), value: targeted)
    }
}

/// Format picker, progress and error layer.
private struct ConversionOverlay: View {
    let store: ShelfStore

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.black.opacity(0.88))
            if let progress = store.conversionProgress {
                VStack(spacing: 10) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(.purple)
                        .frame(width: 220)
                    HStack(spacing: 8) {
                        Text("Processing… \(Int(progress * 100))%")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .monospacedDigit()
                        Button(String(localized: "shelf.conversion.cancel", defaultValue: "Cancel")) { store.cancelConversion() }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            } else if let notice = store.conversionNotice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.green.mix(with: .white, by: 0.25))
                    .padding(.horizontal, 16)
            } else if let error = store.conversionError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 16)
            } else {
                let available = FileConverter.availableFormats(for: store.pendingConversion)
                let formats = available.filter { !$0.isTool }
                let tools = available.filter(\.isTool)
                VStack(spacing: 8) {
                    Text(store.pendingConversion.count == 1
                         ? String(localized: "Convert “\(store.pendingConversion[0].lastPathComponent)” to…")
                         : String(localized: "Convert \(store.pendingConversion.count) files to…"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 16)
                    if !formats.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(formats) { format in
                                ConversionChip(format: format, tint: .white) { store.convert(store.pendingConversion, to: format) }
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(tools) { format in
                            ConversionChip(format: format, tint: .purple, title: toolTitle(format)) {
                                store.convert(store.pendingConversion, to: format)
                            }
                        }
                    }
                    Button("Cancel") { store.pendingConversion = [] }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }
}

private extension ConversionOverlay {
        /// The tool name should say what will happen with multiple files.
    func toolTitle(_ format: ConversionFormat) -> String {
        let urls = store.pendingConversion
        switch format {
        case .pdf where urls.contains { $0.pathExtension.lowercased() == "pdf" }: return String(localized: "Merge PDFs")
        case .pdf: return urls.count > 1 ? String(localized: "Combine into One PDF") : String(localized: "Make PDF")
        default: return format.title
        }
    }
}

private struct ConversionChip: View {
    let format: ConversionFormat
    let tint: Color
    var title: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title ?? format.title, systemImage: format.symbol)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(tint == .white ? Color.white.opacity(hovering ? 0.2 : 0.12)
                                                          : tint.opacity(hovering ? 0.42 : 0.28)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .onHover { hovering = $0 }
    }
}
