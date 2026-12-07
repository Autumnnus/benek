import AppKit
import PDFKit

/// `--shelf-tools-test <folder>`: generates sample files and tries the Shelf tools (shrink, merge PDFs, text).
enum ShelfToolsDebug {
    static func run(in directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = NSImage(size: NSSize(width: 3000, height: 2000), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 160, weight: .bold), .foregroundColor: NSColor.black]
            ("Çentik rafı\nŞarkı sözleri 2026" as NSString).draw(at: NSPoint(x: 200, y: 700), withAttributes: style)
            return true
        }
        let png = directory.appendingPathComponent("sample.png")
        if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: png)
        }
        let pdfA = directory.appendingPathComponent("a.pdf"), pdfB = directory.appendingPathComponent("b.pdf")
        for url in [pdfA, pdfB] {
            let document = PDFDocument()
            if let page = PDFPage(image: image) { document.insert(page, at: 0) }
            document.write(to: url)
        }
        print("formats png:", FileConverter.availableFormats(for: [png]).map(\.rawValue))
        print("formats 1 pdf:", FileConverter.availableFormats(for: [pdfA]).map(\.rawValue))
        print("formats 2 pdf:", FileConverter.availableFormats(for: [pdfA, pdfB]).map(\.rawValue))

        var done = false
        Task {
            do {
                let small = try await FileConverter.convert([png], to: .shrink, outputDirectory: directory) { _ in }
                for url in small {
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    let original = (try? png.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    let pixels = NSImageRep(contentsOf: url).map { "\($0.pixelsWide)×\($0.pixelsHigh)" } ?? "?"
                    print("shrink:", url.lastPathComponent, pixels, "\(original / 1024) KB → \(size / 1024) KB")
                }
                let merged = try await FileConverter.convert([pdfA, pdfB], to: .pdf, outputDirectory: directory) { _ in }
                print("merge:", merged.map(\.lastPathComponent), "pages:", merged.first.flatMap(PDFDocument.init(url:))?.pageCount ?? 0)
                let text = try await FileConverter.extractText(from: [png]) { _ in }
                print("text (png):", text.replacingOccurrences(of: "\n", with: " | "))
                let pdfText = try await FileConverter.extractText(from: [pdfA]) { _ in }
                print("text (pdf):", pdfText.replacingOccurrences(of: "\n", with: " | "))
            } catch {
                print("ERROR:", error.localizedDescription)
            }
            done = true
        }
        while !done { RunLoop.main.run(until: .now.addingTimeInterval(0.1)) }
    }
}
