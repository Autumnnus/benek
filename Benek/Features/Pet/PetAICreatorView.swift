import AppKit
import ImageIO
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

/// "Create with AI" wizard: the user describes the pet, the app prepares a templated prompt, and when the image drawn by ChatGPT/Gemini is dropped back in,
/// it removes the background, finds the frames and assigns the motions itself,
/// then opens the "Add pet" window pre-filled.
final class PetAICreatorWindow {
    static let shared = PetAICreatorWindow()
    private var window: NSWindow?

    func show() {
        if let window, window.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = PetAICreatorModel()
        let view = PetAICreatorView(model: model) { [weak self] draft in
            self?.window?.close()
            if let draft { PetImporterWindow.shared.open(draft) }
        }
        let window = NSWindow(tracking: view)
        window.title = String(localized: "Create a Pet with AI")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 640, height: 620))
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

@Observable
final class PetAICreatorModel {
    enum Step: Int, CaseIterable { case describe, ask, add }

    var step: Step = .describe
    var subject = "" {
        didSet {
            // If the user did not pick the form by hand, guess it from the description (bird → flies, spider → crawls).
            guard !kindChosen, subject != oldValue else { return }
            kind = PetAITemplate.guessKind(subject) ?? .walks
        }
    }
    var look = ""
    var kind: PetAIKind = .walks
    var kindChosen = false
    var style: PetAIStyle = .pixel
    /// How many images to request: 1 basic, 2 for two people (custom motion, reactions), 3 everything.
    var pictures = 3
    /// Image dropped for each picture (only the first is required).
    var images: [CGImage?] = [nil, nil, nil]
    var busy = false
    var error: String?

    var request: PetAIRequest {
        PetAIRequest(subject: subject, look: look, kind: kind, style: style, pictures: pictures)
    }

    var canContinue: Bool { !request.trimmedSubject.isEmpty }

    /// Processes the images (heavy part in the background), then builds the draft.
    func create() async -> PetDraft? {
        guard images[0] != nil else { return nil }
        busy = true
        error = nil
        defer { busy = false }
        let request = request, images = images
        do {
            let outputs = try await Task.detached(priority: .userInitiated) {
                try PetAIImport.process(request, images: images)
            }.value
            return try PetAIImport.makeDraft(request, outputs: outputs)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}

// MARK: - From image to draft

nonisolated enum PetAIImport {
    struct Processed: @unchecked Sendable {
        let output: PetAISheetProcessor.Output
        let sheet: PetAISheet
        let fileName: String
    }

    /// The first image is required; later ones are scaled down by the first one's scale so the character stays the same size.
    static func process(_ request: PetAIRequest, images: [CGImage?]) throws -> [Processed] {
        let sheets = request.sheets
        guard let main = images.first ?? nil, let spec = sheets.first else { return [] }
        let first = try PetAISheetProcessor.process(main, sheet: spec, style: request.style)
        var result = [Processed(output: first, sheet: spec, fileName: "ai-1.png")]
        for index in sheets.indices.dropFirst() where index < images.count {
            guard let image = images[index] else { continue }
            let output = try PetAISheetProcessor.process(image, sheet: sheets[index], style: request.style, reference: first)
            result.append(Processed(output: output, sheet: sheets[index], fileName: "ai-\(index + 1).png"))
        }
        return result
    }

    /// Image title (above the prompt box and the drop area).
    static func title(_ index: Int, of count: Int) -> String {
        guard count > 1 else { return String(localized: "Picture") }
        switch index {
        case 0: return String(localized: "Picture 1: basic moves")
        case 1: return String(localized: "Picture 2: personality")
        default: return String(localized: "Picture 3: acrobatics")
        }
    }

    /// Assigns the motions by row order in the template.
    @MainActor
    static func makeDraft(_ request: PetAIRequest, outputs: [Processed]) throws -> PetDraft {
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("BenekPetAI/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        var sheets: [SheetDraft] = []
        var exact = true
        for item in outputs {
            let url = work.appendingPathComponent(item.fileName)
            guard PetImporter.writePNG(item.output.image, to: url),
                  let sheet = SheetDraft(source: url, fileName: item.fileName, image: item.output.image, guess: nil, fps: 8,
                                         detect: false, frameWidth: item.output.frameWidth, frameHeight: item.output.frameHeight)
            else { throw PetAISheetProcessor.ProcessError(message: String(localized: "Couldn’t read this picture.")) }
            if item.output.framesPerRow.count != item.sheet.rows.count
                || item.output.framesPerRow.contains(where: { $0 != item.sheet.columns }) { exact = false }
            for index in sheet.rows.indices where sheet.rows[index].row < item.sheet.rows.count {
                let template = item.sheet.rows[sheet.rows[index].row]
                sheet.rows[index].action = template.action
                sheet.rows[index].fps = template.fps
                sheet.rows[index].loop = template.action.defaultLoops
            }
            sheets.append(sheet)
        }
        let draft = PetDraft(name: request.petName, sheets: sheets)
        draft.flies = request.kind == .flies
        draft.crawls = request.kind == .crawls
        draft.facesRight = true
        draft.fitScale()
        draft.previewAction = request.kind == .flies ? .fly : .walk
        draft.notice = exact
            ? String(localized: "The animations were set up automatically. Check the preview, then click Add.")
            : String(localized: "The picture didn’t follow the template exactly, so some rows may have the wrong animation. Check each row below.")
        return draft
    }

    static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

// MARK: - View

struct PetAICreatorView: View {
    @Bindable var model: PetAICreatorModel
    let finish: (PetDraft?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(step: model.step).padding(.vertical, 14)
            Divider()
            Group {
                switch model.step {
                case .describe: DescribeStep(model: model)
                case .ask: AskStep(request: model.request)
                case .add: AddStep(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Divider()
            HStack {
                if model.step != .describe {
                    Button("Back") { model.step = PetAICreatorModel.Step(rawValue: model.step.rawValue - 1) ?? .describe }
                }
                Spacer()
                Button("Cancel") { finish(nil) }.keyboardShortcut(.cancelAction)
                switch model.step {
                case .describe:
                    Button("Next") { model.step = .ask }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canContinue)
                case .ask:
                    Button("I Have the Picture") { model.step = .add }
                        .keyboardShortcut(.defaultAction)
                case .add:
                    if model.busy { ProgressView().controlSize(.small) }
                    Button("Create Pet") {
                        Task { if let draft = await model.create() { finish(draft) } }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.images[0] == nil || model.busy)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 640, height: 620)
    }
}

private struct StepHeader: View {
    let step: PetAICreatorModel.Step

    var body: some View {
        HStack(spacing: 10) {
            ForEach(PetAICreatorModel.Step.allCases, id: \.self) { item in
                HStack(spacing: 6) {
                    Text("\(item.rawValue + 1)")
                        .font(.caption.weight(.bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(item.rawValue <= step.rawValue ? Color.accentColor : Color.secondary.opacity(0.25)))
                        .foregroundStyle(item.rawValue <= step.rawValue ? Color.white : Color.secondary)
                    Text(title(item))
                        .font(.callout.weight(item == step ? .semibold : .regular))
                        .foregroundStyle(item == step ? .primary : .secondary)
                }
                if item != .add {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func title(_ step: PetAICreatorModel.Step) -> String {
        switch step {
        case .describe: String(localized: "Describe")
        case .ask: String(localized: "Ask the AI")
        case .add: String(localized: "Add the Picture")
        }
    }
}

private struct DescribeStep: View {
    @Bindable var model: PetAICreatorModel

    private var suggestions: [String] {
        [String(localized: "Cat"), String(localized: "Dog"), String(localized: "Fox"), String(localized: "Rabbit"),
         String(localized: "Hamster"), String(localized: "Owl"), String(localized: "Dragon"), String(localized: "Robot"),
         String(localized: "Ghost"), String(localized: "Ladybug")]
    }

    var body: some View {
        Form {
            Section {
                TextField("What is it?", text: $model.subject, prompt: Text("e.g. a fluffy cat, a tiny dragon, a robot"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(suggestions, id: \.self) { word in
                            Button(word) { model.subject = word }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }
                TextField("Colors and details", text: $model.look, prompt: Text("e.g. orange with white paws, a green scarf"))
            } header: {
                Text("Your Pet")
            } footer: {
                Text("Write it in your own words. The AI understands any language.")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Moves by", selection: Binding(get: { model.kind }, set: { model.kind = $0; model.kindChosen = true })) {
                        Text("Walking").tag(PetAIKind.walks)
                        Text("Flying").tag(PetAIKind.flies)
                        Text("Crawling").tag(PetAIKind.crawls)
                    }
                    .pickerStyle(.segmented)
                    Text(kindCaption).font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Style", selection: $model.style) {
                        Text("Pixel Art").tag(PetAIStyle.pixel)
                        Text("Cartoon").tag(PetAIStyle.cartoon)
                    }
                    .pickerStyle(.segmented)
                    Text("Pixel art looks sharpest at a pet’s small size.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Moves", selection: $model.pictures) {
                        Text("Basic").tag(1)
                        Text("More").tag(2)
                        if model.kind != .crawls { Text("All").tag(3) }
                    }
                    .pickerStyle(.segmented)
                    Text(picturesCaption).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Template")
            } footer: {
                Text("The app writes the rest for you: which moves to draw, how to lay them out and the background, so it can set up every animation by itself.")
            }
        }
        .formStyle(.grouped)
    }

    private var picturesCaption: String {
        switch model.request.sheets.count {
        case 1: String(localized: "One picture: standing, walking, sitting, sleeping and the like.")
        case 2: String(localized: "Two pictures: adds a signature move the AI comes up with (like breathing fire), being petted, getting startled and dancing.")
        default: String(localized: "Three pictures: adds the rest too, like waking up, landing, being carried and hanging.")
        }
    }

    private var kindCaption: String {
        switch model.kind {
        case .walks: String(localized: "Walks, runs, sits, sleeps and jumps, like a cat or dog.")
        case .flies: String(localized: "Flies, hops and pecks, landing on top of windows, like a bird.")
        case .crawls: String(localized: "Roams anywhere on the screen, drawn from above, like a spider.")
        }
    }
}

private struct AskStep: View {
    let request: PetAIRequest
    @State private var copied: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Copy this text and paste it into an AI that can make pictures, like ChatGPT or Gemini.")
                    .font(.callout)
                HStack {
                    Button { NSWorkspace.shared.open(URL(string: "https://chatgpt.com/")!) } label: {
                        Label("Open ChatGPT", systemImage: "arrow.up.right.square")
                    }
                    Button { NSWorkspace.shared.open(URL(string: "https://gemini.google.com/app")!) } label: {
                        Label("Open Gemini", systemImage: "arrow.up.right.square")
                    }
                }
                let prompts = request.prompts
                ForEach(prompts.indices, id: \.self) { index in
                    promptBox(title: PetAIImport.title(index, of: prompts.count), text: prompts[index], index: index + 1)
                }
                if prompts.count > 1 {
                    Text("Send them one at a time in the same chat, waiting for each picture before sending the next.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Label("If a row is missing or there’s writing on the picture, ask the AI to try again. It often takes a couple of tries.",
                      systemImage: "lightbulb")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(18)
        }
    }

    private func promptBox(title: String, text: String, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.callout.weight(.semibold))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = index
                } label: {
                    Label(copied == index ? String(localized: "Copied") : String(localized: "Copy"),
                          systemImage: copied == index ? "checkmark" : "doc.on.doc")
                }
            }
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: [260, 150, 100][min(request.sheets.count, 3) - 1])
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
        }
    }
}

private struct AddStep: View {
    @Bindable var model: PetAICreatorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.request.sheets.count > 1
                 ? String(localized: "Save each picture the AI made and drag it into its box. Or copy a picture in the chat and click Paste under its box.")
                 : String(localized: "Save the picture the AI made and drag it here. Or copy the picture in the chat and click Paste."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 16) {
                let count = model.request.sheets.count
                ForEach(0..<count, id: \.self) { index in
                    ImageSlot(title: index == 0 ? PetAIImport.title(index, of: count)
                                  : String(localized: "\(PetAIImport.title(index, of: count)) (optional)"),
                              image: $model.images[index], compact: count > 2)
                }
            }
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }
            Text("The app removes the background, finds each frame and picks the animations. You can still change anything in the next window.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
    }
}

/// Image drop area: file, image dragged from a browser, paste, or file picker.
private struct ImageSlot: View {
    let title: String
    @Binding var image: CGImage?
    var compact = false
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.callout.weight(.semibold)).lineLimit(2, reservesSpace: compact)
            Button(action: choose) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(targeted ? 0.15 : 0.04))
                    RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.5))
                    if let image {
                        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit).padding(8)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus").font(.largeTitle).foregroundStyle(Color.accentColor)
                            Text("Drag the Picture Here").font(.callout)
                            Text("or click to choose it").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: compact ? 182 : 280, height: compact ? 250 : 300)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onDrop(of: [.fileURL, .image], isTargeted: $targeted, perform: drop)
            HStack {
                Button("Paste", action: paste)
                if image != nil { Button("Remove") { image = nil } }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        image = PetLibrary.image(at: url)
    }

    private func paste() {
        let board = NSPasteboard.general
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first,
           let loaded = PetLibrary.image(at: url) {
            image = loaded
        } else if let data = board.data(forType: .png) ?? board.data(forType: .tiff), let loaded = PetAIImport.image(from: data) {
            image = loaded
        } else {
            NSSound.beep()
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let binding = $image
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let data = try? Data(contentsOf: url) else { return }
                Task { @MainActor in if let loaded = PetAIImport.image(from: data) { binding.wrappedValue = loaded } }
            }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                Task { @MainActor in if let loaded = PetAIImport.image(from: data) { binding.wrappedValue = loaded } }
            }
            return true
        }
        return false
    }
}

// MARK: - Test

/// `--pet-ai-test <folder> <walks|flies|crawls> <pixel|cartoon> <image1> [image2]`: writes the prompts, cleaned
/// sheets and the log; renders the wizard's three steps and the pre-filled "Add pet" window,
/// saves the package, loads it back and deletes it.
enum PetAIDebug {
    static func run(output: URL, arguments: [String]) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var log = ""
        let kind = PetAIKind(rawValue: arguments.first ?? "") ?? .walks
        let style = PetAIStyle(rawValue: arguments.dropFirst().first ?? "") ?? .pixel
        let files = arguments.dropFirst(2).map { URL(fileURLWithPath: $0) }
        let model = PetAICreatorModel()
        model.subject = files.first?.deletingPathExtension().lastPathComponent ?? "test cat"
        model.look = "orange with white paws"
        model.kind = kind
        model.kindChosen = true
        model.style = style
        model.pictures = max(files.count, 1)
        for (index, prompt) in model.request.prompts.enumerated() {
            try? prompt.write(to: output.appendingPathComponent("prompt-\(index + 1).txt"), atomically: true, encoding: .utf8)
        }
        for (index, file) in files.prefix(3).enumerated() { model.images[index] = PetLibrary.image(at: file) }
        for step in PetAICreatorModel.Step.allCases {
            model.step = step
            capture(PetAICreatorView(model: model) { _ in }, size: NSSize(width: 640, height: 620),
                    to: output.appendingPathComponent("wizard-\(step.rawValue + 1).png"))
        }
        do {
            guard model.images[0] != nil else { throw PetAISheetProcessor.ProcessError(message: "resim yok") }
            let start = Date()
            let outputs = try PetAIImport.process(model.request, images: model.images)
            log += String(format: "processing %.2f s\n", Date().timeIntervalSince(start))
            for item in outputs {
                log += item.output.log
                _ = PetImporter.writePNG(item.output.image, to: output.appendingPathComponent(item.fileName))
            }
            let draft = try PetAIImport.makeDraft(model.request, outputs: outputs)
            log += "name: \(draft.name), scale: \(draft.scale), flies: \(draft.flies), crawls: \(draft.crawls)\nnote: \(draft.notice ?? "-")\n"
            for sheet in draft.sheets {
                for row in sheet.rows {
                    log += "  \(sheet.fileName) row \(row.row): \(row.frames) frames, \(row.fps) fps, \(row.action?.rawValue ?? "-")\n"
                }
            }
            log += "sorun: \(draft.problem ?? "yok"), ipucu: \(draft.missingHint ?? "-")\n"
            capture(PetImporterView(draft: draft) { _ in }, size: NSSize(width: 860, height: 720),
                    to: output.appendingPathComponent("importer.png"))
            if draft.problem == nil {
                let id = try draft.save()
                let folder = PetLibrary.directory.appendingPathComponent(String(id.dropFirst(5)))
                let pack = try PetLibrary.loadPack(folder: folder)
                log += "saved and restored: \(pack.animations.keys.map(\.rawValue).sorted()), size \(pack.size)\n"
                try FileManager.default.removeItem(at: folder)
            }
        } catch {
            log += "HATA: \(error.localizedDescription)\n"
        }
        try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        print(log)
    }

    /// Opens the real window and captures it with the app's screen recording permission (controls can only be drawn this way).
    private static func capture<V: View>(_ view: V, size: NSSize, to url: URL) {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.setContentSize(size)
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until: .now.addingTimeInterval(1.2))
        var done = false
        let number = window.windowNumber, backing = window.backingScaleFactor
        Task {
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
               let scWindow = content.windows.first(where: { $0.windowID == CGWindowID(number) }) {
                let config = SCStreamConfiguration()
                config.width = Int(scWindow.frame.width * backing)
                config.height = Int(scWindow.frame.height * backing)
                if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: scWindow), configuration: config) {
                    _ = PetImporter.writePNG(image, to: url)
                }
            }
            done = true
        }
        while !done { RunLoop.main.run(until: .now.addingTimeInterval(0.1)) }
        window.close()
    }
}
