import AppKit
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

/// "Add pet" window: builds a bundle from dragged drawings or edits an existing bundle.
final class PetImporterWindow {
    static let shared = PetImporterWindow()
    private var window: NSWindow?

    /// Lets the user pick a PNG, GIF, zip or folder with a file picker.
    func pickFiles() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Pet Drawings")
        panel.message = String(localized: "You can choose PNG or GIF drawings, a zip file, or a folder.")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.png, .gif, .zip, .folder]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importFiles(panel.urls)
    }

    func importFiles(_ urls: [URL]) {
        do {
            open(try PetImporter.draft(from: urls))
        } catch {
            showError(error.localizedDescription)
        }
    }

    func edit(_ definition: PetDefinition) {
        guard let folder = PetLibrary.folder(of: definition) else { return }
        do {
            open(try PetDraft(manifestFolder: folder, editing: true))
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Couldn’t Add Pet")
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    func open(_ draft: PetDraft) {
        window?.close()
        let view = PetImporterView(draft: draft) { [weak self] savedID in
            if let savedID {
                AppSettings.shared.petID = savedID
                DesktopPet.shared.reload()
                if !AppSettings.shared.petEnabled {
                    AppSettings.shared.petEnabled = true
                    DesktopPet.shared.setEnabled(true)
                }
            }
            self?.window?.close()
        }
        let window = NSWindow(tracking: view)
        window.title = draft.existingFolder == nil ? String(localized: "Add Pet") : String(localized: "Edit Pet")
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 860, height: 720))
        window.contentMinSize = NSSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct PetImporterView: View {
    @Bindable var draft: PetDraft
    let finish: (String?) -> Void
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 8) {
                    PetStage(draft: draft)
                        .frame(width: 320, height: 180)
                    Picker("Preview", selection: $draft.previewAction) {
                        ForEach(PetAction.allCases, id: \.self) { action in
                            Text(draft.assigned(action) ? action.title : String(localized: "\(action.title) (not assigned)")).tag(action)
                        }
                    }
                    .frame(width: 320)
                }
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Name", text: $draft.name, prompt: Text("e.g. Gray Cat"))
                    TextField("Artist", text: $draft.credit, prompt: Text("Who made the drawings (optional)"))
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle("Drawing faces right", isOn: $draft.facesRight)
                        Text("Change this if the pet walks backward in the preview.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Picker("Movement", selection: $draft.body) {
                            ForEach(PetBody.allCases) { body in Text(body.title).tag(body) }
                        }
                        Text(draft.body.caption)
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LabeledContent("Size") {
                        HStack {
                            Slider(value: $draft.scale, in: 1...6, step: 0.5)
                            Text(String(format: "%.1f×", draft.scale)).monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    LabeledContent("Walking speed") {
                        HStack {
                            Slider(value: $draft.walkSpeed, in: 15...120, step: 5)
                            Text("\(Int(draft.walkSpeed))").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            .padding(18)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let notice = draft.notice {
                        Label(notice, systemImage: "sparkles")
                            .font(.callout)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
                    }
                    Text("Each row is one animation. Watch its preview, then choose what it is from the menu next to it. Leave rows you don’t want set to “Don’t Use”.")
                        .font(.callout).foregroundStyle(.secondary)
                    ForEach(draft.sheets) { sheet in
                        SheetEditor(draft: draft, sheet: sheet)
                    }
                }
                .padding(18)
            }

            Divider()

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if let message = error ?? draft.problem {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else if let hint = draft.missingHint {
                        Text(hint).foregroundStyle(.secondary)
                    } else {
                        Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                .font(.callout)
                .lineLimit(2)
                Spacer()
                Button("Cancel") { finish(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(draft.existingFolder == nil ? String(localized: "Add") : String(localized: "Save")) {
                    do { finish(try draft.save()) } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.problem != nil)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 760, minHeight: 520)
    }
}

/// How the pet will look on screen: for walking motions it goes back and forth on the stage.
private struct PetStage: View {
    let draft: PetDraft
    @WindowHidden private var hidden

    var body: some View {
        LivePetStage(draft: draft, paused: hidden)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct LivePetStage: View {
    let draft: PetDraft
    let paused: Bool

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1 / 20, paused: paused)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1))
                    Rectangle().fill(Color.secondary.opacity(0.35)).frame(height: 1).offset(y: -22)
                    sprite(time: time, size: geometry.size)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func sprite(time: Double, size: CGSize) -> some View {
        if let (sheet, row) = draft.resolved(draft.previewAction), !row.images.isEmpty {
            let images = row.images
            let index = row.loop ? Int(time * row.fps) % images.count : min(Int(time.truncatingRemainder(dividingBy: Double(images.count) / row.fps + 1.2) * row.fps), images.count - 1)
            let pixel = min(draft.scale, (size.height - 40) / CGFloat(sheet.frameHeight))
            let width = CGFloat(sheet.frameWidth) * pixel, height = CGFloat(sheet.frameHeight) * pixel
            let foot = CGFloat(row.bottom) * pixel
            let (x, movingRight) = position(time: time, track: size.width - width - 24)
            Image(decorative: images[index], scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: width, height: height)
                .scaleEffect(x: movingRight == draft.facesRight ? 1 : -1, y: 1)
                .offset(x: 12 + x, y: -22 + foot)
        } else {
            Text("No animation to preview").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Back-and-forth for motions that change position; centered and facing right for the others.
    private func position(time: Double, track: CGFloat) -> (CGFloat, Bool) {
        let action = draft.previewAction
        guard action.moves, track > 0 else { return (max(track, 0) / 2, true) }
        let speed = action == .run ? draft.walkSpeed * 2.8 : draft.walkSpeed
        let period = Double(track) * 2 / max(speed, 1)
        let phase = time.truncatingRemainder(dividingBy: period) / period
        return phase < 0.5 ? (track * phase * 2, true) : (track * (1 - phase) * 2, false)
    }
}

private struct SheetEditor: View {
    let draft: PetDraft
    @Bindable var sheet: SheetDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Label(sheet.fileName, systemImage: "photo").font(.headline).lineLimit(1)
                Text("\(sheet.image.width)×\(sheet.image.height) px").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Frame size:").foregroundStyle(.secondary)
                Stepper(value: Binding(get: { sheet.frameWidth }, set: { sheet.setFrameSize(width: $0, height: sheet.frameHeight) }),
                        in: 4...sheet.image.width) {
                    Text("\(sheet.frameWidth)").monospacedDigit()
                }
                Text("×").foregroundStyle(.secondary)
                Stepper(value: Binding(get: { sheet.frameHeight }, set: { sheet.setFrameSize(width: sheet.frameWidth, height: $0) }),
                        in: 4...sheet.image.height) {
                    Text("\(sheet.frameHeight)").monospacedDigit()
                }
                Menu("Sizes") {
                    Button("Detect Automatically") { sheet.autoDetect() }
                    Divider()
                    ForEach([16, 24, 32, 48, 64, 96, 128], id: \.self) { size in
                        if size <= sheet.image.width && size <= sheet.image.height {
                            Button("\(size)×\(size)") { sheet.setFrameSize(width: size, height: size) }
                        }
                    }
                    Button("Full Height (Single Row)") { sheet.setFrameSize(width: sheet.image.height, height: sheet.image.height) }
                }
                .fixedSize()
            }
            SheetGrid(sheet: sheet)
            VStack(spacing: 6) {
                ForEach(sheet.rows) { row in
                    RowEditor(draft: draft, sheet: sheet, row: row)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.06)))
    }
}

/// The drawing sheet with the frame lines on it; so you can see at a glance whether the frame size is right.
private struct SheetGrid: View {
    let sheet: SheetDraft

    var body: some View {
        let maxHeight: CGFloat = 130, maxWidth: CGFloat = 780
        let zoom = min(maxHeight / CGFloat(sheet.image.height), maxWidth / CGFloat(sheet.image.width), 4)
        let width = CGFloat(sheet.image.width) * zoom, height = CGFloat(sheet.image.height) * zoom
        Image(decorative: sheet.image, scale: 1)
            .interpolation(.none)
            .resizable()
            .frame(width: width, height: height)
            .background(CheckerBoard())
            .overlay {
                Canvas { context, _ in
                    var path = Path()
                    for column in 0...sheet.columns {
                        let x = CGFloat(column * sheet.frameWidth) * zoom
                        path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: height))
                    }
                    for row in 0...sheet.rowCount {
                        let y = CGFloat(row * sheet.frameHeight) * zoom
                        path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: width, y: y))
                    }
                    context.stroke(path, with: .color(.accentColor.opacity(0.7)), lineWidth: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CheckerBoard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 6
            for row in 0..<Int(size.height / cell) + 1 {
                for column in 0..<Int(size.width / cell) + 1 where (row + column) % 2 == 0 {
                    context.fill(Path(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)),
                                 with: .color(.secondary.opacity(0.12)))
                }
            }
        }
    }
}

private struct RowEditor: View {
    let draft: PetDraft
    let sheet: SheetDraft
    let row: RowDraft

    private var index: Int? { sheet.rows.firstIndex { $0.row == row.row } }

    var body: some View {
        HStack(spacing: 12) {
            SpriteLoopView(frames: row.images, fps: row.fps, flipped: !draft.facesRight)
                .frame(width: 58, height: 58)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)))
            .onTapGesture { if let action = row.action { draft.previewAction = action } }

            VStack(alignment: .leading, spacing: 2) {
                Text("Row \(row.row + 1)").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { row.action }, set: { draft.assign($0, sheet: sheet, row: row.row) })) {
                    Text("Don’t Use").tag(PetAction?.none)
                    Divider()
                    ForEach(PetAction.allCases, id: \.self) { action in
                        Text(action.title).tag(PetAction?.some(action))
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                Text(row.action?.hint ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 180, alignment: .leading)

            Stepper(value: binding(\.frames, range: 1...row.cells.count), in: 1...row.cells.count) {
                Text("\(row.frames) frames").monospacedDigit()
            }
            .frame(width: 110)
            Stepper(value: binding(\.fps, range: 1...30), in: 1...30) {
                Text("\(Int(row.fps)) fps").monospacedDigit()
            }
            .frame(width: 130)
            Toggle("Loop", isOn: binding(\.loop))
                .help("When off, it plays once and stays on the last frame (for lying down or landing, for example).")
            Spacer(minLength: 0)
        }
        .opacity(row.action == nil ? 0.55 : 1)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<RowDraft, Value>) -> Binding<Value> {
        Binding(get: { row[keyPath: keyPath] },
                set: { value in if let index { sheet.rows[index][keyPath: keyPath] = value } })
    }

    private func binding<Value: Comparable>(_ keyPath: WritableKeyPath<RowDraft, Value>, range: ClosedRange<Value>) -> Binding<Value> {
        Binding(get: { row[keyPath: keyPath] },
                set: { value in if let index { sheet.rows[index][keyPath: keyPath] = min(max(value, range.lowerBound), range.upperBound) } })
    }
}

/// `--pet-import-test <folder> <files…>`: produces the draft, prints what it found, saves a screenshot of the window
/// as PNG, saves the bundle, loads it back and then deletes it. For testing detection.
enum PetImportDebug {
    static func run(output: URL, files: [URL]) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var log = ""
        do {
            let draft = try PetImporter.draft(from: files)
            log += "name: \(draft.name), scale: \(draft.scale), flies: \(draft.flies)\n"
            for sheet in draft.sheets {
                log += "\(sheet.fileName): \(sheet.image.width)×\(sheet.image.height), frame \(sheet.frameWidth)×\(sheet.frameHeight)\n"
                for row in sheet.rows {
                    log += "  row \(row.row): \(row.frames) frames, \(row.fps) fps, bottom gap \(row.bottom), action \(row.action?.rawValue ?? "-")\n"
                }
            }
            log += "problem: \(draft.problem ?? "none"), hint: \(draft.missingHint ?? "-")\n"
            // Opens the real window and captures it with the app's own screen recording permission (controls only render this way).
            let window = NSWindow(contentViewController: NSHostingController(rootView: PetImporterView(draft: draft) { _ in }))
            window.setContentSize(NSSize(width: 860, height: 720))
            window.center()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            RunLoop.main.run(until: .now.addingTimeInterval(1.5))
            var done = false
            let number = window.windowNumber
            Task {
                if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                   let scWindow = content.windows.first(where: { $0.windowID == CGWindowID(number) }) {
                    let config = SCStreamConfiguration()
                    config.width = Int(scWindow.frame.width * (window.backingScaleFactor))
                    config.height = Int(scWindow.frame.height * (window.backingScaleFactor))
                    if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: scWindow), configuration: config) {
                        _ = PetImporter.writePNG(image, to: output.appendingPathComponent("importer.png"))
                    }
                }
                done = true
            }
            while !done { RunLoop.main.run(until: .now.addingTimeInterval(0.1)) }
            window.close()
            if draft.problem == nil {
                let id = try draft.save()
                let folder = PetLibrary.directory.appendingPathComponent(String(id.dropFirst(5)))
                log += "saved: \(folder.lastPathComponent)\n"
                log += (try? String(contentsOf: folder.appendingPathComponent("pet.json"), encoding: .utf8)) ?? ""
                let pack = try PetLibrary.loadPack(folder: folder)
                log += "\nreloaded: \(pack.animations.keys.map(\.rawValue).sorted()), size \(pack.size)\n"
                let edited = try PetDraft(manifestFolder: folder, editing: true)
                log += "edit draft: \(edited.assignedActions.map(\.rawValue))\n"
                try FileManager.default.removeItem(at: folder)
            }
        } catch {
            log += "ERROR: \(error.localizedDescription)\n"
        }
        try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        print(log)
    }
}
