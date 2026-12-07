import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Offline conversion targets for the files on the shelf.
nonisolated enum ConversionFormat: String, CaseIterable, Identifiable, Sendable {
    case png, jpeg, heic, tiff, pdf      // images (pdf = merges the images into a single PDF)
    case mp4, mov                         // video
    case m4a, wav, aiff                   // audio (including extracting audio from video)
    case zip                              // any kind of file/folder
    case shrink                           // shrink the image/video in the same format
    case text                             // copy the text in the image/PDF to the clipboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        case .pdf: String(localized: "PDF (Single File)")
        case .mp4: "MP4"
        case .mov: "MOV"
        case .m4a: String(localized: "Audio (M4A)")
        case .wav: "WAV"
        case .aiff: "AIFF"
        case .zip: String(localized: "ZIP Archive")
        case .shrink: String(localized: "Shrink")
        case .text: String(localized: "Copy Text")
        }
    }

    /// An operation applied to the file, not a format (shown on a separate row).
    var isTool: Bool { self == .shrink || self == .text || self == .zip || self == .pdf }

    var symbol: String {
        switch self {
        case .png: "photo"
        case .jpeg: "photo.fill"
        case .heic: "photo.stack"
        case .tiff: "photo.artframe"
        case .pdf: "doc.richtext"
        case .mp4: "film"
        case .mov: "film.stack"
        case .m4a: "waveform"
        case .wav: "waveform.path"
        case .aiff: "music.note"
        case .zip: "doc.zipper"
        case .shrink: "arrow.down.right.and.arrow.up.left"
        case .text: "text.viewfinder"
        }
    }

    /// The output file's extension.
    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .text: "txt"
        case .shrink: ""
        default: rawValue
        }
    }

    var contentType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        case .pdf: .pdf
        case .mp4: .mpeg4Movie
        case .mov: .quickTimeMovie
        case .m4a: .mpeg4Audio
        case .wav: .wav
        case .aiff: .aiff
        case .zip: .zip
        case .shrink: .data
        case .text: .plainText
        }
    }
}

nonisolated enum FileConversionError: LocalizedError {
    case noInput
    case unsupported(ConversionFormat)
    case unreadable(String)
    case noAudio(String)
    case failed(String, reason: String?)
    case archiveFailed(String?)
    case noText

    var errorDescription: String? {
        switch self {
        case .noInput:
            String(localized: "There are no files to convert.")
        case .unsupported(let format):
            String(localized: "The selected files can’t be converted to \(format.title).")
        case .unreadable(let name):
            String(localized: "“\(name)” couldn’t be read or is in an unsupported format.")
        case .noAudio(let name):
            String(localized: "“\(name)” doesn’t contain any audio.")
        case .failed(let name, let reason):
            if let reason {
                String(localized: "“\(name)” couldn’t be converted: \(reason)")
            } else {
                String(localized: "“\(name)” couldn’t be converted.")
            }
        case .archiveFailed(let reason):
            if let reason {
                String(localized: "The ZIP archive couldn’t be created: \(reason)")
            } else {
                String(localized: "The ZIP archive couldn’t be created.")
            }
        case .noText:
            String(localized: "No readable text was found in the files.")
        }
    }
}

enum FileConverter {
    /// Formats that make sense for ALL of the given files (image → png/jpeg/heic/tiff/pdf/zip,
    /// video → mp4/mov/m4a/zip, audio → m4a/wav/aiff/zip, mixed → intersection, at least zip).
    /// If all inputs are already in the target format, that format is not offered.
    nonisolated static func availableFormats(for urls: [URL]) -> [ConversionFormat] {
        guard !urls.isEmpty else { return [] }
        let types = urls.map(ConversionEngine.contentType(of:))
        var allowed = Set(ConversionFormat.allCases)
        for index in urls.indices {
            allowed.formIntersection(ConversionEngine.kind(of: urls[index], type: types[index]).formats)
        }
        let allPDF = types.allSatisfy { $0?.conforms(to: .pdf) == true }
        return ConversionFormat.allCases.filter { format in
            guard allowed.contains(format) else { return false }
            // Converting a single PDF to PDF makes no sense; if there are several, they are merged.
            if format == .pdf { return !allPDF || urls.count > 1 }
            if format == .zip || format == .shrink || format == .text { return true }
            return !types.allSatisfy { $0?.conforms(to: format.contentType) == true }
        }
    }

    /// Converts and returns the output files. Outputs are written into `outputDirectory` with the original name and new extension;
    /// an existing file is not overwritten (" 2", " 3"… is appended). `progress` reports 0...1 on the main actor.
    /// On error or cancellation, all outputs produced by this call are deleted.
    static func convert(_ urls: [URL], to format: ConversionFormat, outputDirectory: URL,
                        progress: @escaping @MainActor (Double) -> Void) async throws -> [URL] {
        guard !urls.isEmpty else { throw FileConversionError.noInput }
        guard availableFormats(for: urls).contains(format) else { throw FileConversionError.unsupported(format) }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let tracker = ProgressTracker(handler: progress)
        tracker.report(0)
        var outputs: [URL] = []
        do {
            switch format {
            case .pdf:
                let baseName = urls.count > 1 && urls.contains(where: { ConversionEngine.contentType(of: $0)?.conforms(to: .pdf) == true })
                    ? String(localized: "shelf.file.merged", defaultValue: "Merged") : urls[0].deletingPathExtension().lastPathComponent
                let target = ConversionEngine.uniqueURL(in: outputDirectory, baseName: baseName, extension: format.fileExtension)
                outputs.append(target)
                try await ConversionEngine.makePDF(from: urls, destination: target, progress: tracker.step(0, of: 1))
            case .zip:
                let target = urls.count == 1
                    ? ConversionEngine.uniqueURL(in: outputDirectory, baseName: urls[0].lastPathComponent, extension: "zip")
                    : ConversionEngine.uniqueURL(in: outputDirectory, baseName: String(localized: "shelf.file.archive", defaultValue: "Archive"), extension: "zip")
                outputs.append(target)
                try await ConversionEngine.makeArchive(of: urls, destination: target)
            case .text:
                throw FileConversionError.unsupported(format)
            case .shrink:
                for (index, url) in urls.enumerated() {
                    try Task.checkCancellation()
                    let isVideo = ConversionEngine.kind(of: url, type: ConversionEngine.contentType(of: url)) == .video
                    let target = ConversionEngine.uniqueURL(in: outputDirectory,
                                                            baseName: String(localized: "\(url.deletingPathExtension().lastPathComponent) (small)"),
                                                            extension: isVideo ? "mp4" : ConversionEngine.shrunkExtension(for: url))
                    outputs.append(target)
                    if isVideo {
                        try await ConversionEngine.shrinkVideo(url, destination: target, progress: tracker.step(index, of: urls.count))
                    } else {
                        try await ConversionEngine.shrinkImage(url, destination: target)
                    }
                    tracker.report(Double(index + 1) / Double(urls.count))
                }
            default:
                for (index, url) in urls.enumerated() {
                    try Task.checkCancellation()
                    let target = ConversionEngine.uniqueURL(in: outputDirectory,
                                                            baseName: url.deletingPathExtension().lastPathComponent,
                                                            extension: format.fileExtension)
                    outputs.append(target)
                    try await ConversionEngine.convertFile(url, to: format, destination: target,
                                                           progress: tracker.step(index, of: urls.count))
                    tracker.report(Double(index + 1) / Double(urls.count))
                }
            }
        } catch {
            for url in outputs { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        tracker.report(1)
        return outputs
    }

    /// Text in images and PDFs (Turkish and English, recognized on this Mac). One section per file.
    static func extractText(from urls: [URL], progress: @escaping @MainActor (Double) -> Void) async throws -> String {
        var parts: [String] = []
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            let text = try await ConversionEngine.recognizeText(in: url)
            if !text.isEmpty { parts.append(urls.count > 1 ? "— \(url.lastPathComponent) —\n\(text)" : text) }
            progress(Double(index + 1) / Double(urls.count))
        }
        guard !parts.isEmpty else { throw FileConversionError.noText }
        return parts.joined(separator: "\n\n")
    }
}

/// Keeps progress monotonic (non-decreasing) and converts per-file progress into overall progress.
private final class ProgressTracker {
    private let handler: @MainActor (Double) -> Void
    private var last = 0.0
    private var started = false

    init(handler: @escaping @MainActor (Double) -> Void) {
        self.handler = handler
    }

    func report(_ value: Double) {
        let clamped = min(max(value, last), 1)
        guard !started || clamped > last else { return }
        started = true
        last = clamped
        handler(clamped)
    }

    func step(_ index: Int, of count: Int) -> @MainActor (Double) -> Void {
        { [self] fraction in
            report((Double(index) + min(max(fraction, 0), 1)) / Double(max(count, 1)))
        }
    }
}

// MARK: - Engine (runs off the main actor)

private nonisolated enum ConversionEngine {
    typealias ProgressHandler = @MainActor (Double) -> Void

    enum Kind {
        case image, pdf, video, audio, other

        var formats: Set<ConversionFormat> {
            switch self {
            case .image:
                var formats: Set<ConversionFormat> = [.png, .jpeg, .tiff, .pdf, .zip, .shrink, .text]
                if ConversionEngine.canEncodeHEIC { formats.insert(.heic) }
                return formats
            case .pdf: return [.pdf, .text, .zip]
            case .video: return [.mp4, .mov, .m4a, .zip, .shrink]
            case .audio: return [.m4a, .wav, .aiff, .zip]
            case .other: return [.zip]
            }
        }
    }

    private static let readableImageTypes = Set((CGImageSourceCopyTypeIdentifiers() as? [String]) ?? [])
    private static let canEncodeHEIC = ((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        .contains(UTType.heic.identifier)
    private static let audiovisualTypes = Set(AVURLAsset.audiovisualTypes().map(\.rawValue))

    // MARK: Type detection

    static func contentType(of url: URL) -> UTType? {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        if values?.isDirectory == true { return .folder }
        return values?.contentType ?? UTType(filenameExtension: url.pathExtension)
    }

    static func kind(of url: URL, type: UTType?) -> Kind {
        guard let type, !type.conforms(to: .directory) else { return .other }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) {
            return readableImageTypes.contains(type.identifier) ? .image : .other
        }
        guard audiovisualTypes.contains(type.identifier) else { return .other }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .audiovisualContent) {
            return .video
        }
        return .other
    }

    // MARK: Naming

    /// `name.ext`, if taken `name 2.ext`, `name 3.ext`…
    static func uniqueURL(in directory: URL, baseName: String, extension ext: String) -> URL {
        func candidate(_ name: String) -> URL {
            directory.appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)")
        }
        var url = candidate(baseName)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = candidate("\(baseName) \(counter)")
            counter += 1
        }
        return url
    }

    // MARK: Single file

    static func convertFile(_ url: URL, to format: ConversionFormat, destination: URL,
                            progress: @escaping ProgressHandler) async throws {
        do {
            switch format {
            case .png, .jpeg, .heic, .tiff:
                try await convertImage(url, to: format, destination: destination)
            case .mp4, .mov, .m4a:
                try await exportMedia(url, to: format, destination: destination, progress: progress)
            case .wav, .aiff:
                try await convertToPCM(url, to: format, destination: destination, progress: progress)
            case .pdf, .zip, .shrink, .text:
                throw FileConversionError.unsupported(format)
            }
        } catch let error as FileConversionError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw FileConversionError.failed(url.lastPathComponent, reason: error.localizedDescription)
        }
    }

    // MARK: Image

    @concurrent
    static func convertImage(_ url: URL, to format: ConversionFormat, destination: URL) async throws {
        let name = url.lastPathComponent
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw FileConversionError.unreadable(name)
        }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let output = CGImageDestinationCreateWithURL(destination as CFURL,
                                                           format.contentType.identifier as CFString, 1, nil) else {
            throw FileConversionError.failed(name, reason: String(localized: "The \(format.title) encoder isn’t available."))
        }
        var options: [CFString: Any] = [:]
        if format == .jpeg || format == .heic { options[kCGImageDestinationLossyCompressionQuality] = 0.9 }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        if format == .jpeg, properties[kCGImagePropertyHasAlpha] as? Bool == true {
            // JPEG has no transparency; transparent areas should be white instead of black. Orientation and metadata are preserved.
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
                  let flat = flattened(image) else { throw FileConversionError.unreadable(name) }
            let metadataKeys = [kCGImagePropertyOrientation, kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary,
                                kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary,
                                kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight]
            for key in metadataKeys { if let value = properties[key] { options[key] = value } }
            CGImageDestinationAddImage(output, flat, options as CFDictionary)
        } else {
            // Adding directly from the source carries the orientation tag and metadata over as they are.
            CGImageDestinationAddImageFromSource(output, source, index, options as CFDictionary)
        }
        guard CGImageDestinationFinalize(output) else {
            try? FileManager.default.removeItem(at: destination)
            throw FileConversionError.failed(name, reason: String(localized: "The \(format.title) file couldn’t be written."))
        }
    }

    private static func flattened(_ image: CGImage) -> CGImage? {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }

    /// Full-resolution image with orientation (EXIF orientation) applied.
    private static func orientedImage(_ source: CGImageSource, index: Int, properties: [CFString: Any]) -> CGImage? {
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        guard width > 0, height > 0 else { return CGImageSourceCreateImageAtIndex(source, index, nil) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    // MARK: Images → single PDF

    @concurrent
    static func makePDF(from urls: [URL], destination: URL, progress: @escaping ProgressHandler) async throws {
        let document = PDFDocument()
        for (offset, url) in urls.enumerated() {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            if contentType(of: url)?.conforms(to: .pdf) == true {
                // The PDF's pages are added as they are.
                guard let pdf = PDFDocument(url: url), !pdf.isLocked else { throw FileConversionError.unreadable(name) }
                for pageIndex in 0..<pdf.pageCount {
                    if let page = pdf.page(at: pageIndex)?.copy() as? PDFPage { document.insert(page, at: document.pageCount) }
                }
                await progress(Double(offset + 1) / Double(urls.count + 1))
                continue
            }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
                throw FileConversionError.unreadable(name)
            }
            let index = CGImageSourceGetPrimaryImageIndex(source)
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            guard let image = orientedImage(source, index: index, properties: properties) else {
                throw FileConversionError.unreadable(name)
            }
            // Page size follows the image's DPI (if unknown, 72 DPI = 1 point per pixel).
            let dpi = (properties[kCGImagePropertyDPIWidth] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 72
            let size = CGSize(width: Double(image.width) * 72 / dpi, height: Double(image.height) * 72 / dpi)
            guard let page = PDFPage(image: NSImage(cgImage: image, size: size),
                                     options: [.compressionQuality: 0.9]) else {
                throw FileConversionError.failed(name, reason: String(localized: "A PDF page couldn’t be created."))
            }
            document.insert(page, at: document.pageCount)
            await progress(Double(offset + 1) / Double(urls.count + 1))
        }
        guard document.write(to: destination) else {
            try? FileManager.default.removeItem(at: destination)
            throw FileConversionError.failed(destination.lastPathComponent, reason: String(localized: "The PDF couldn’t be written."))
        }
    }

    // MARK: Shrinking

    /// Long edge is at most this many pixels.
    static let shrinkMaxPixels = 1920

    /// JPEG and HEIC stay the same; PNG stays PNG for its transparency; the others become JPEG.
    static func shrunkExtension(for url: URL) -> String {
        let type = contentType(of: url)
        if type?.conforms(to: .heic) == true, canEncodeHEIC { return "heic" }
        if type?.conforms(to: .png) == true { return "png" }
        return "jpg"
    }

    @concurrent
    static func shrinkImage(_ url: URL, destination: URL) async throws {
        let name = url.lastPathComponent
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw FileConversionError.unreadable(name)
        }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height, 1), shrinkMaxPixels),
        ]
        guard var image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw FileConversionError.unreadable(name)
        }
        let type: UTType = switch destination.pathExtension {
        case "heic": .heic
        case "png": .png
        default: .jpeg
        }
        if type == .jpeg, properties[kCGImagePropertyHasAlpha] as? Bool == true, let flat = flattened(image) { image = flat }
        guard let output = CGImageDestinationCreateWithURL(destination as CFURL, type.identifier as CFString, 1, nil) else {
            throw FileConversionError.failed(name, reason: String(localized: "The encoder isn’t available."))
        }
        // Orientation was applied to the thumbnail; personal metadata such as location is not carried over.
        var write: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.72]
        if let dpi = properties[kCGImagePropertyDPIWidth] { write[kCGImagePropertyDPIWidth] = dpi; write[kCGImagePropertyDPIHeight] = dpi }
        CGImageDestinationAddImage(output, image, write as CFDictionary)
        guard CGImageDestinationFinalize(output) else {
            try? FileManager.default.removeItem(at: destination)
            throw FileConversionError.failed(name, reason: String(localized: "The file couldn’t be written."))
        }
    }

    @concurrent
    static func shrinkVideo(_ url: URL, destination: URL, progress: @escaping ProgressHandler) async throws {
        let asset = AVURLAsset(url: url)
        do {
            try await export(asset, preset: AVAssetExportPreset1280x720, fileType: .mp4, destination: destination, progress: progress)
        } catch let error as FileConversionError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw FileConversionError.failed(url.lastPathComponent, reason: error.localizedDescription)
        }
    }

    // MARK: Text recognition

    @concurrent
    static func recognizeText(in url: URL) async throws -> String {
        if contentType(of: url)?.conforms(to: .pdf) == true {
            guard let pdf = PDFDocument(url: url) else { throw FileConversionError.unreadable(url.lastPathComponent) }
            var pages: [String] = []
            for index in 0..<min(pdf.pageCount, 60) {
                try Task.checkCancellation()
                guard let page = pdf.page(at: index) else { continue }
                // If there is a text layer take it; have the scanned page read as an image.
                if let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    pages.append(text)
                } else if let image = render(page) {
                    let text = try recognize(image)
                    if !text.isEmpty { pages.append(text) }
                }
            }
            return pages.joined(separator: "\n\n")
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw FileConversionError.unreadable(url.lastPathComponent)
        }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        guard let image = orientedImage(source, index: index, properties: properties) else {
            throw FileConversionError.unreadable(url.lastPathComponent)
        }
        return try recognize(image)
    }

    private static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["tr-TR", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }

    // MARK: Video / audio (AVAssetExportSession)

    @concurrent
    static func exportMedia(_ url: URL, to format: ConversionFormat, destination: URL,
                            progress: @escaping ProgressHandler) async throws {
        let asset = AVURLAsset(url: url)
        let name = url.lastPathComponent
        switch format {
        case .m4a:
            guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else {
                throw FileConversionError.noAudio(name)
            }
            try await export(asset, preset: AVAssetExportPresetAppleM4A, fileType: .m4a,
                             destination: destination, progress: progress)
        case .mp4, .mov:
            let fileType: AVFileType = format == .mp4 ? .mp4 : .mov
            // If possible change the container without re-encoding (lossless, fast); otherwise encode at the highest quality.
            if await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetPassthrough,
                                                        with: asset, outputFileType: fileType) {
                do {
                    try await export(asset, preset: AVAssetExportPresetPassthrough, fileType: fileType,
                                     destination: destination, progress: progress)
                    return
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try? FileManager.default.removeItem(at: destination)
                }
            }
            try await export(asset, preset: AVAssetExportPresetHighestQuality, fileType: fileType,
                             destination: destination, progress: progress)
        default:
            throw FileConversionError.unsupported(format)
        }
    }

    private static func export(_ asset: AVAsset, preset: String, fileType: AVFileType, destination: URL,
                               progress: @escaping ProgressHandler) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            let name = (asset as? AVURLAsset)?.url.lastPathComponent ?? destination.lastPathComponent
            throw FileConversionError.failed(name, reason: String(localized: "The export couldn’t be started."))
        }
        session.shouldOptimizeForNetworkUse = fileType != .m4a
        // `states` is designed to be observed from another task while the export is running.
        nonisolated(unsafe) let observed = session
        let monitor = Task {
            for await state in observed.states(updateInterval: 0.2) {
                if case .exporting(let exportProgress) = state {
                    await progress(exportProgress.fractionCompleted)
                }
            }
        }
        defer { monitor.cancel() }
        do {
            try await session.export(to: destination, as: fileType)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    // MARK: Audio → WAV / AIFF (Linear PCM)

    @concurrent
    static func convertToPCM(_ url: URL, to format: ConversionFormat, destination: URL,
                             progress: @escaping ProgressHandler) async throws {
        let name = url.lastPathComponent
        let input: AVAudioFile
        do {
            input = try AVAudioFile(forReading: url)
        } catch {
            throw FileConversionError.unreadable(name)
        }
        let fileFormat = input.fileFormat
        var settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: fileFormat.sampleRate,
            AVNumberOfChannelsKey: fileFormat.channelCount,
            AVLinearPCMBitDepthKey: pcmBitDepth(for: fileFormat.streamDescription.pointee),
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: format == .aiff,
            AVLinearPCMIsNonInterleaved: false,
        ]
        if fileFormat.channelCount > 2, let layout = fileFormat.channelLayout {
            settings[AVChannelLayoutKey] = Data(bytes: layout.layout, count: MemoryLayout<AudioChannelLayout>.size)
        }
        let processing = input.processingFormat
        do {
            // The file type is determined from the extension (.wav / .aiff).
            let output = try AVAudioFile(forWriting: destination, settings: settings,
                                         commonFormat: processing.commonFormat, interleaved: processing.isInterleaved)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: processing, frameCapacity: 65_536) else {
                throw FileConversionError.failed(name, reason: String(localized: "An audio buffer couldn’t be allocated."))
            }
            let total = Double(max(input.length, 1))
            var reported = 0.0
            while input.framePosition < input.length {
                try Task.checkCancellation()
                try input.read(into: buffer)
                if buffer.frameLength == 0 { break }
                try output.write(from: buffer)
                let fraction = Double(input.framePosition) / total
                if fraction - reported >= 0.02 {
                    reported = fraction
                    await progress(fraction)
                }
            }
            output.close()
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    /// Bit depth of lossless sources is preserved; lossy sources are written as 16-bit.
    private static func pcmBitDepth(for description: AudioStreamBasicDescription) -> Int {
        switch description.mFormatID {
        case kAudioFormatLinearPCM:
            if description.mFormatFlags & kAudioFormatFlagIsFloat != 0 { return 24 }
            switch description.mBitsPerChannel {
            case 25...: return 32
            case 17...24: return 24
            default: return 16
            }
        case kAudioFormatAppleLossless, kAudioFormatFLAC:
            switch description.mFormatFlags {
            case AudioFormatFlags(kAppleLosslessFormatFlag_32BitSourceData): return 32
            case AudioFormatFlags(kAppleLosslessFormatFlag_24BitSourceData),
                 AudioFormatFlags(kAppleLosslessFormatFlag_20BitSourceData): return 24
            default: return 16
            }
        default:
            return 16
        }
    }

    // MARK: ZIP (ditto)

    @concurrent
    static func makeArchive(of urls: [URL], destination: URL) async throws {
        if urls.count == 1 {
            try await runDitto(source: urls[0], destination: destination)
            return
        }
        // Multiple items: copy them all into the "Archive" folder (cloned on APFS, takes no space) and compress that folder.
        let fileManager = FileManager.default
        let staging = (try? fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                            appropriateFor: destination.deletingLastPathComponent(), create: true))
            ?? fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }
        let folder = staging.appendingPathComponent(String(localized: "shelf.file.archive", defaultValue: "Archive"), isDirectory: true)
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            for url in urls {
                try Task.checkCancellation()
                let target = uniqueURL(in: folder, baseName: url.deletingPathExtension().lastPathComponent,
                                       extension: url.pathExtension)
                try fileManager.copyItem(at: url, to: target)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw FileConversionError.archiveFailed(error.localizedDescription)
        }
        try await runDitto(source: folder, destination: destination)
    }

    private static func runDitto(source: URL, destination: URL) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        // The folder is archived under its own name; not used for a single file since --keepParent would also add the parent folder.
        let isDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        process.arguments = ["-c", "-k", "--sequesterRsrc"] + (isDirectory ? ["--keepParent"] : [])
            + [source.path, destination.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        let running = process
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                running.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do {
                    try running.run()
                } catch {
                    running.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            running.terminate()
        }
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: destination)
            throw CancellationError()
        }
        guard status == 0 else {
            try? FileManager.default.removeItem(at: destination)
            let message = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw FileConversionError.archiveFailed(message?.isEmpty == false ? message : String(localized: "ditto exit code \(status)"))
        }
    }
}
