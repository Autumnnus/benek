import AppKit
import UniformTypeIdentifiers
import Observation

struct ShelfItem: Identifiable, Codable, Equatable {
    let id: UUID
    var url: URL
    var addedAt: Date
    /// Temporary file created when text/an image is dropped on the shelf.
    var isGenerated: Bool
}

/// Temporary shelf that holds files dropped on the notch. Preserved when the app is reopened.
@Observable
final class ShelfStore {
    static let shared = ShelfStore()
    static let acceptedTypes: [UTType] = [.fileURL, .url, .image, .plainText]

    private(set) var items: [ShelfItem] = []
    /// Files waiting to be converted (when dropped on the Convert area, a format is chosen).
    var pendingConversion: [URL] = []
    /// Ongoing conversion: 0...1.
    private(set) var conversionProgress: Double?
    private(set) var conversionError: String?
    /// Short success message (e.g. "Text copied to clipboard").
    private(set) var conversionNotice: String?
    @ObservationIgnored private var conversionTask: Task<Void, Never>?
    /// While sample data is loaded, the real shelf file is not touched.
    @ObservationIgnored private var isPreview = false

    @ObservationIgnored private let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(AppIdentity.name, isDirectory: true)
    }()
    private var storageURL: URL { directory.appendingPathComponent("shelf.json") }
    private var filesDirectory: URL { directory.appendingPathComponent("Shelf", isDirectory: true) }

    private init() {
        try? FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Adding

    func add(providers: [NSItemProvider]) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in ShelfStore.shared.add(urls: [url]) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in ShelfStore.shared.addGenerated(data: data, ext: "png", name: String(localized: "shelf.file.image", defaultValue: "Image")) }
                }
            } else if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        if url.isFileURL { ShelfStore.shared.add(urls: [url]) }
                        else { ShelfStore.shared.addWebLink(url) }
                    }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else { return }
                    Task { @MainActor in
                        ShelfStore.shared.addGenerated(data: Data(text.utf8), ext: "txt", name: String(localized: "shelf.file.text", defaultValue: "Text"))
                    }
                }
            }
        }
    }

    /// `announce`: if false, the shelf's own activity is not shown (the caller shows its own activity).
    func add(urls: [URL], announce: Bool = true) {
        let existing = Set(items.map(\.url))
        let copy = AppSettings.shared.shelfCopiesFiles
        let new = urls.filter { !existing.contains($0) }.compactMap { url -> ShelfItem? in
            var target = url
            var generated = false
            if copy, let copied = copyIntoShelf(url) { target = copied; generated = true }
            return ShelfItem(id: UUID(), url: target, addedAt: .now, isGenerated: generated)
        }
        guard !new.isEmpty else { return }
        items.append(contentsOf: new)
        save()
        guard announce else { return }
        Haptics.tap()
        LiveActivityCenter.shared.show(.shelf(count: items.count), for: 1.6)
    }

    private func addWebLink(_ url: URL) {
        let content = "[InternetShortcut]\nURL=\(url.absoluteString)\n"
        addGenerated(data: Data(content.utf8), ext: "url", name: url.host() ?? String(localized: "shelf.file.link", defaultValue: "Link"))
    }

    private func addGenerated(data: Data, ext: String, name: String) {
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: ".")
        let url = filesDirectory.appendingPathComponent("\(name) \(stamp).\(ext)")
        do {
            try data.write(to: url)
            items.append(ShelfItem(id: UUID(), url: url, addedAt: .now, isGenerated: true))
            save()
            Haptics.tap()
            LiveActivityCenter.shared.show(.shelf(count: items.count), for: 1.6)
        } catch {
            NSLog("Shelf write failed: \(error)")
        }
    }

    private func copyIntoShelf(_ url: URL) -> URL? {
        let folder = filesDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: target)
            return target
        } catch {
            return nil
        }
    }

    // MARK: - Removing

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        if item.isGenerated { deleteGenerated(item.url) }
        save()
    }

    func clear() {
        for item in items where item.isGenerated { deleteGenerated(item.url) }
        items.removeAll()
        save()
    }

    private func deleteGenerated(_ url: URL) {
        guard url.path.hasPrefix(filesDirectory.path) else { return }
        try? FileManager.default.removeItem(at: url)
        let parent = url.deletingLastPathComponent()
        if parent != filesDirectory { try? FileManager.default.removeItem(at: parent) }
    }

    /// Drop deleted or moved files from the shelf.
    func pruneMissing() {
        guard !isPreview else { return }
        let before = items.count
        items.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
        if items.count != before { save() }
    }

    // MARK: - Converting

    /// Outputs are written to the original file's folder (Downloads if it is not writable) and added to the shelf.
    func convert(_ urls: [URL], to format: ConversionFormat) {
        guard !urls.isEmpty, conversionProgress == nil else { return }
        pendingConversion = []
        conversionError = nil
        conversionNotice = nil
        conversionProgress = 0
        if format == .text {
            extractText(urls)
            return
        }
        let source = urls[0].deletingLastPathComponent()
        let output = FileManager.default.isWritableFile(atPath: source.path) && !source.path.hasPrefix(directory.path)
            ? source
            : FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        conversionTask = Task { [weak self] in
            do {
                let results = try await FileConverter.convert(urls, to: format, outputDirectory: output) { value in
                    self?.conversionProgress = value
                }
                self?.conversionProgress = nil
                self?.add(urls: results)
                NSSound(named: "Glass")?.play()
            } catch is CancellationError {
                self?.conversionProgress = nil
            } catch {
                self?.conversionProgress = nil
                self?.fail(error)
            }
        }
    }

    /// Copies the text to the clipboard; does not create a file.
    private func extractText(_ urls: [URL]) {
        conversionTask = Task { [weak self] in
            do {
                let text = try await FileConverter.extractText(from: urls) { value in self?.conversionProgress = value }
                self?.conversionProgress = nil
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                let lines = text.split(separator: "\n").count
                self?.notice(String(localized: "Text copied to clipboard · \(lines) lines"))
                NSSound(named: "Glass")?.play()
            } catch is CancellationError {
                self?.conversionProgress = nil
            } catch {
                self?.conversionProgress = nil
                self?.fail(error)
            }
        }
    }

    private func fail(_ error: Error) {
        conversionError = error.localizedDescription
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.conversionError = nil
        }
    }

    private func notice(_ text: String) {
        conversionNotice = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            if self?.conversionNotice == text { self?.conversionNotice = nil }
        }
    }

    func cancelConversion() {
        conversionTask?.cancel()
        conversionProgress = nil
        pendingConversion = []
    }

    // MARK: - Sharing

    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([ShelfItem].self, from: data) else { return }
        items = decoded
        pruneMissing()
    }

    /// Sample files for preview: replace the real shelf and nothing is written to disk.
    func loadPreview() {
        isPreview = true
        let folder = URL(fileURLWithPath: "/Users/Shared/Samples", isDirectory: true)
        items = ["Slides.key", "Report.pdf", "Photo.jpg"].enumerated().map { index, name in
            ShelfItem(id: UUID(), url: folder.appendingPathComponent(name),
                      addedAt: .now.addingTimeInterval(Double(-60 * index)), isGenerated: false)
        }
    }

    private func save() {
        guard !isPreview else { return }
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }
}
