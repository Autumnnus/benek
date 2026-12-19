import ScreenCaptureKit
import AppKit
import SwiftUI

/// `--search-settings <query>…`: prints the ranking. `--snapshot-settings <folder>`: draws the settings window
/// off-screen and saves images of the search states. Used only during development.
enum SettingsSearchDebug {
    static func printResults(_ queries: [String]) {
        for query in queries {
            let results = SettingsSearch.search(query)
            print("» \(query)  (\(results.count))")
            for result in results.prefix(5) {
                print("   \(result.score)\t\(result.entry.title)  —  \(result.entry.breadcrumb)\(result.isFuzzy ? "  ~" : "")")
            }
            if results.isEmpty { print("   suggestion: \(SettingsSearch.suggestions(for: query))") }
        }
    }

    /// Opens the Settings › Pet page in a real window and saves it section by section (using the app's screen recording permission).
    static func petPage(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        SettingsWindowController.shared.show(page: .pets)
        // So that the "Forget spots" button is visible (not saved).
        DesktopPet.shared.addSampleSpotForScreenshot()
        func wait(_ seconds: Double) { RunLoop.main.run(until: .now.addingTimeInterval(seconds)) }
        wait(1.5)
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "Benek" }) else { return }
        for (index, anchor) in [nil, "petAvoidsSpots", "petSeesLines", "petPacks", "petPicker"].enumerated() {
            if let anchor { SettingsRouter.shared.highlight = anchor; wait(1.2) }
            var done = false
            let number = window.windowNumber
            Task {
                if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                   let scWindow = content.windows.first(where: { $0.windowID == CGWindowID(number) }) {
                    let config = SCStreamConfiguration()
                    config.width = Int(scWindow.frame.width * window.backingScaleFactor)
                    config.height = Int(scWindow.frame.height * window.backingScaleFactor)
                    if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: scWindow), configuration: config) {
                        _ = PetImporter.writePNG(image, to: directory.appendingPathComponent("pets-\(index).png"))
                    }
                }
                done = true
            }
            while !done { wait(0.1) }
        }
        window.close()
    }

    /// `--pet-events-shot <folder>`: draws the Settings › Pet › Events section and the raid cards in the notch
    /// in an off-screen window and saves them (does not come to the front, does not take focus).
    static func petEvents(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let settings = AppSettings.shared
        let wasEvents = settings.petEventsEnabled
        settings.petEventsEnabled = true
        SettingsRouter.shared.page = .pets
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 820, height: 760),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.contentViewController = NSHostingController(rootView: SettingsView())
        window.setContentSize(NSSize(width: 820, height: 760))
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        func wait(_ seconds: Double) { RunLoop.main.run(until: .now.addingTimeInterval(seconds)) }
        wait(1.0)
        SettingsRouter.shared.highlight = "petRaidsEnabled"
        wait(1.4)
        if let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("olaylar-ayar.png"))
        }
        // With enemies whose look was changed (emoji only: does not touch files).
        let wasLooks = settings.petRaidEnemyLooks
        settings.petRaidEnemyLooks = ["slime": "emoji:👾", "bat": "emoji:🦇", "boss": "emoji:🐉"]
        wait(0.8)
        if let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("olaylar-ayar-emoji.png"))
        }
        settings.petRaidEnemyLooks = wasLooks
        // Games and Reactions sections.
        for (name, anchor) in [("oyunlar-ayar", "petGames"), ("tepkiler-ayar", "petRules")] {
            SettingsRouter.shared.highlight = anchor
            wait(1.4)
            if let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
            }
        }
        window.close()
        enemyLooks(to: directory)
        lookRoundTrip(to: directory)
        toyImages(to: directory)
        onboardingEvents(to: directory)
        settings.petEventsEnabled = wasEvents
        // Notch cards (the row under the closed notch).
        PreviewRenderer.isRendering = true
        let cards: [(String, PetEventCenter.Phase, PetEventKind)] = [
            ("geliyor", .incoming, .raid), ("suruyor", .running, .raid), ("bitti", .result(kills: 7, escaped: 1), .raid),
            ("bocek", .running, .bugHunt), ("bocek-bitti", .done(String(localized: "Bugs caught: \(3)")), .bugHunt),
            ("hazine", .running, .treasure), ("hazine-bitti", .done(String(localized: "New toy: \("🧶")")), .treasure),
            ("yildiz", .running, .stars), ("yildiz-bitti", .done(String(localized: "Stars caught: \(7)")), .stars),
            ("duello", .running, .duel), ("duello-bitti", .done(String(localized: "Duel won!")), .duel),
            ("hirsiz", .running, .thief), ("hirsiz-bitti", .done(String(localized: "Toy rescued: \("🧶")")), .thief),
            ("kelebek", .running, .butterfly), ("atesbocegi", .running, .fireflies),
            ("topla", .running, .collect), ("topla-bitti", .done(String(localized: "Collected: \(6)")), .collect),
        ]
        for (name, phase, kind) in cards {
            PetEventCenter.shared.preview(phase, kind: kind, kills: 3, total: kind == .raid ? 7 : 3)
            let card = HStack(spacing: 10) {
                PetEventLeading(iconSize: 18)
                PetEventBanner().frame(width: 300, height: 30)
                PetEventTrailing()
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14).fill(.black))
            .padding(6)
            let renderer = ImageRenderer(content: card)
            renderer.scale = 2
            if let image = renderer.cgImage {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent("kart-\(name).png"))
            }
        }
    }

    /// Enemy frames: our own drawing, emoji and a user image (transparent + photo) side by side. Does not touch settings.
    private static func enemyLooks(to directory: URL) {
        // Two sample images: a drawing with a transparent background and an image with a background (like a photo).
        func sample(opaque: Bool) -> URL? {
            let size = 200
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            if opaque {
                context.setFillColor(CGColor(red: 0.2, green: 0.45, blue: 0.85, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            }
            context.setFillColor(CGColor(red: 0.95, green: 0.3, blue: 0.25, alpha: 1))
            context.fillEllipse(in: CGRect(x: 50, y: 40, width: 110, height: 90))
            context.fill(CGRect(x: 130, y: 110, width: 40, height: 20))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillEllipse(in: CGRect(x: 120, y: 85, width: 22, height: 22))
            guard let image = context.makeImage() else { return nil }
            let url = directory.appendingPathComponent(opaque ? "ornek-zeminli.jpg" : "ornek-saydam.png")
            let data = NSBitmapImageRep(cgImage: image).representation(using: opaque ? .jpeg : .png, properties: [:])
            return (try? data?.write(to: url)) != nil ? url : nil
        }
        let clear = sample(opaque: false).flatMap(PetEnemyLibrary.prepared(from:))
        let photo = sample(opaque: true).flatMap(PetEnemyLibrary.prepared(from:))
        var rows: [(String, PetEnemyArt)] = []
        var report = ""
        for kind in PetEnemyKind.allCases {
            if let art = PetEnemyLibrary.drawing(kind) { rows.append(("\(kind.rawValue) drawing", art)) }
            let emoji = ["slime": "👾", "skeleton": "🤖", "bat": "🦇", "shade": "👻", "bug": "🐀", "boss": "🐉"][kind.rawValue] ?? "👾"
            if let art = PetEnemyLibrary.emojiImage(emoji).flatMap({ PetEnemyLibrary.custom($0, kind, mirrored: true) }) { rows.append(("\(kind.rawValue) \(emoji)", art)) }
            for (name, image) in [("transparent image", clear), ("opaque image", photo)] where kind == .slime || kind == .shade {
                if let image, let art = PetEnemyLibrary.custom(image, kind, mirrored: false) { rows.append(("\(kind.rawValue) \(name)", art)) }
            }
        }
        for (name, art) in rows { report += "\(name): frame \(Int(art.size.width))×\(Int(art.size.height)) points, \(art.move.count) motions + hit\n" }
        report += "emoji check: “a” \(PetEnemyLibrary.emojiImage("a") != nil ? "drawn" : "not drawn"), transparent sample \(clear != nil), opaque sample \(photo != nil)\n"
        try? report.write(to: directory.appendingPathComponent("gorunusler.txt"), atomically: true, encoding: .utf8)
        let rowHeight: CGFloat = 76, width: CGFloat = 640
        let sheet = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .bottom, spacing: 10) {
                    Text(verbatim: row.0).font(.system(size: 11)).frame(width: 130, alignment: .leading)
                    ForEach(Array((row.1.move + [row.1.hit]).enumerated()), id: \.offset) { _, frame in
                        Image(decorative: frame, scale: 1).interpolation(row.1.smooth ? .high : .none).resizable()
                            .frame(width: row.1.size.width, height: row.1.size.height)
                    }
                }
                .frame(height: rowHeight, alignment: .bottom)
            }
        }
        .padding(12)
        .frame(width: width, alignment: .leading)
        .background(Color(white: 0.8))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.cgImage {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("gorunusler.png"))
        }
    }

    /// The flow of changing an enemy's look from start to finish, without permanently touching the user's folder or setting:
    /// pick an image → the file is written and the drawing comes from it → switch to emoji → the file is deleted → return to the original drawing.
    private static func lookRoundTrip(to directory: URL) {
        let settings = AppSettings.shared
        let wasLooks = settings.petRaidEnemyLooks
        let folder = directory.appendingPathComponent("gorunus-denemesi", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        PetEnemyLibrary.directoryOverride = folder
        func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
        var report = ""
        let sample = directory.appendingPathComponent("ornek-saydam.png")
        let picked = PetEnemyLibrary.setImage(.bat, from: sample)
        report += "image picked: \(picked), setting: \(settings.petRaidEnemyLooks["bat"] ?? "-"), files: \(files())\n"
        let fromFile = PetEnemyLibrary.art(.bat)
        report += "drawing came from the file: \(fromFile?.smooth == true), frame \(Int(fromFile?.size.width ?? 0))×\(Int(fromFile?.size.height ?? 0))\n"
        let again = PetEnemyLibrary.setImage(.bat, from: directory.appendingPathComponent("ornek-zeminli.jpg"))
        report += "second image: \(again), files (the old one should be deleted, a single file): \(files())\n"
        let bad = PetEnemyLibrary.setImage(.bat, from: directory.appendingPathComponent("gorunusler.txt"))
        report += "non-image file rejected: \(!bad), setting unchanged: \(settings.petRaidEnemyLooks["bat"]?.hasPrefix("image:") == true)\n"
        let emoji = PetEnemyLibrary.setEmoji(.bat, "  🦇 yarasa")
        report += "switched to emoji: \(emoji), setting: \(settings.petRaidEnemyLooks["bat"] ?? "-"), files (should be empty): \(files())\n"
        report += "non-emoji text rejected: \(!PetEnemyLibrary.setEmoji(.bat, "abc 123"))\n"
        PetEnemyLibrary.reset(.bat)
        report += "returned to the original drawing: setting \(settings.petRaidEnemyLooks["bat"] ?? "none ✓"), pixel drawing \(PetEnemyLibrary.art(.bat)?.smooth == false)\n"
        PetEnemyLibrary.directoryOverride = nil
        settings.petRaidEnemyLooks = wasLooks
        try? FileManager.default.removeItem(at: folder)
        try? report.write(to: directory.appendingPathComponent("gorunus-akisi.txt"), atomically: true, encoding: .utf8)
    }

    /// The games' objects: our own drawings and their versions replaced with emoji (as drawn in the game).
    private static func toyImages(to directory: URL) {
        let settings = AppSettings.shared
        let was = (settings.petFetchToy, settings.petChaseToy, settings.petTreatToy)
        var images: [(String, CGImage)] = []
        for (label, fetch, chase, treat) in [("drawing", "", "", ""), ("emoji", "🧶", "🪶", "🐟")] {
            settings.petFetchToy = fetch
            settings.petChaseToy = chase
            settings.petTreatToy = treat
            for (name, kind) in [("fetch", PetToy.Kind.ball), ("chase", .laser), ("treat", .treat)] {
                if let image = PetToyView.image(kind) { images.append(("\(name) \(label)", image)) }
            }
        }
        (settings.petFetchToy, settings.petChaseToy, settings.petTreatToy) = was
        let sheet = HStack(spacing: 14) {
            ForEach(Array(images.enumerated()), id: \.offset) { _, entry in
                VStack(spacing: 4) {
                    Image(decorative: entry.1, scale: 2).interpolation(.high)
                    Text(verbatim: entry.0).font(.system(size: 10))
                }
            }
        }
        .padding(12)
        .background(Color(white: 0.8))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.cgImage {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("oyuncaklar.png"))
        }
    }

    /// The pet step in setup (events off and on): in a real off-screen window (so the frame loops are drawn too), closed and open states.
    private static func onboardingEvents(to directory: URL) {
        let settings = AppSettings.shared
        let wasEvents = settings.petEventsEnabled, wasPet = settings.petEnabled
        PreviewRenderer.isRendering = true
        let model = OnboardingModel()
        settings.petEnabled = true
        model.loadPreview(step: .pet)
        let size = OnboardingView.size
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.contentViewController = NSHostingController(rootView: OnboardingView(model: model))
        window.setContentSize(size)
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        func wait(_ seconds: Double) { RunLoop.main.run(until: .now.addingTimeInterval(seconds)) }
        for (name, on) in [("kapali", false), ("acik", true)] {
            settings.petEventsEnabled = on
            wait(1.0)
            if let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("kurulum-hayvan-olaylar-\(name).png"))
            }
        }
        // Step order: when the pet is off, the pet steps are skipped.
        var order = ""
        for petOn in [true, false] {
            settings.petEnabled = petOn
            model.step = .pet
            model.next()
            let first = model.step
            model.step = .done
            model.back()
            order += "pet \(petOn ? "on" : "off"): Pet → \(first.title); Done ← \(model.step.title)\n"
        }
        try? order.write(to: directory.appendingPathComponent("kurulum-sira.txt"), atomically: true, encoding: .utf8)
        window.close()
        settings.petEventsEnabled = wasEvents
        settings.petEnabled = wasPet
        PreviewRenderer.isRendering = false
    }

    /// Draws the given settings pages off-screen, plus the Version History sheet, one image each.
    static func pages(_ pages: [SettingsPage], to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        PreviewRenderer.isRendering = true
        func wait(_ seconds: Double) { RunLoop.main.run(until: .now.addingTimeInterval(seconds)) }
        func save(_ window: NSWindow, _ name: String) {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
        }
        func offscreen<Content: View>(_ content: Content, _ size: NSSize) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.contentViewController = NSHostingController(rootView: content)
            window.setContentSize(size)
            window.orderFrontRegardless()
            window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            return window
        }
        let window = offscreen(SettingsView(), NSSize(width: 820, height: 900))
        for page in pages {
            SettingsRouter.shared.page = page
            wait(0.7)
            save(window, "settings-\(page.rawValue)")
        }
        window.close()
        let history = offscreen(VersionHistoryView(), NSSize(width: 480, height: 460))
        wait(0.5)
        save(history, "version-history")
        history.close()
    }

    static func snapshot(to directory: URL) {
        let router = SettingsRouter.shared
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 820, height: 600),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.contentViewController = NSHostingController(rootView: SettingsView())
        window.setContentSize(NSSize(width: 820, height: 600))
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))

        func wait(_ seconds: Double) { RunLoop.main.run(until: .now.addingTimeInterval(seconds)) }
        func save(_ name: String) {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
        }

        wait(0.8)
        save("0-initial")
        SettingsRecents.record("petSize")
        SettingsRecents.record("autoCopyCodes")
        let home = NSWindow(contentRect: NSRect(x: -4000, y: -3000, width: 600, height: 600),
                            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        home.contentViewController = NSHostingController(rootView: SettingsSearchResultsView().frame(width: 600, height: 600))
        home.orderFrontRegardless()
        home.setFrameOrigin(NSPoint(x: -4000, y: -3000))
        wait(0.6)
        if let view = home.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("0-home.png"))
        }
        home.close()
        for (name, query) in [("1-pil", "pil"), ("2-typo-bildrim", "bildrim"), ("3-sarki-sozu", "sarki sozu"),
                              ("4-gizle", "gizle"), ("5-none", "qwxz"), ("6-suggest", "parlaklık ayarı yok")] {
            router.query = query
            wait(0.6)
            save(name)
        }
        router.query = "gizle"
        wait(0.3)
        router.selection = 3
        wait(0.4)
        save("7-keyboard-selection")
        router.query = "gizle"
        router.scope = .appearance
        wait(0.4)
        save("8-scope")
        if let entry = SettingsIndex.entry("petSize") {
            router.open(entry)
            wait(1.15)
            save("9-open-petSize")
        }
        if let entry = SettingsIndex.entry("autoCopyCodes") {
            router.open(entry)
            wait(1.15)
            save("10-open-autoCopyCodes")
        }
        if let entry = SettingsIndex.entry("agentPersonalData") {
            router.open(entry)
            wait(1.15)
            save("11-open-agents")
        }
        window.close()
    }
}
