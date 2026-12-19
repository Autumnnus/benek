import AppKit
import SwiftUI

/// If launched with the `--render-previews <folder>` argument, draws different states of the notch as PNGs and exits.
/// For visual checks; does not come into play in normal use.
enum PreviewRenderer {
    /// While drawing the preview, modifiers ImageRenderer cannot draw (AppKit-based) are skipped.
    static var isRendering = false

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        // Experiments that play something on screen do not run while the user is watching video, playing a game or in full screen
        // (the experiment pet should not appear over what they are watching). To run anyway: --force.
        // --unseen: experiment windows stay transparent; since nothing shows on screen, it can always run.
        if args.contains("--unseen") { PetPanel.unseen = true }
        if !args.contains("--force"), !PetPanel.unseen, args.contains(where: { ["--pet-sim", "--pet-bench", "--pet-lab", "--pet-crawl-test", "--pet-drag-test"].contains($0) }),
           let reason = DesktopPet.doNotDisturbReason() {
            let message = "Experiment not run: \(reason). Postponed so the user is not disturbed (use --force to override).\n"
            print(message)
            if let index = args.firstIndex(where: { $0.hasPrefix("--pet-") }), index + 1 < args.count {
                let folder = URL(fileURLWithPath: args[index + 1], isDirectory: true)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? message.write(to: folder.appendingPathComponent("POSTPONED.txt"), atomically: true, encoding: .utf8)
            }
            return true
        }
        if let index = args.firstIndex(of: "--lookup-lyrics"), index + 3 < args.count {
            let title = args[index + 1], artist = args[index + 2], duration = Double(args[index + 3]) ?? 0
            LyricsService.shared.load(title: title, artist: artist, album: "", duration: duration, key: "test")
            let deadline = Date.now.addingTimeInterval(15)
            while !LyricsService.shared.hasLyrics && Date.now < deadline {
                RunLoop.main.run(until: .now.addingTimeInterval(0.2))
            }
            let lines = LyricsService.shared.lines
            print("\(title) | \(artist) -> \(lines.count) lines; at 60 s: \(LyricsService.shared.line(at: 60)?.current.text ?? "-")")
            return true
        }
        if let index = args.firstIndex(of: "--lookup-artwork"), index + 2 < args.count {
            let title = args[index + 1], artist = args[index + 2]
            Task {
                let image = await ArtworkLookup.artwork(title: title, artist: artist)
                print("\(title) | \(artist) -> \(image == nil ? "NONE" : (ArtworkLookup.lastMatch ?? "?"))")
                exit(0)
            }
            RunLoop.main.run(until: .now.addingTimeInterval(20))
            return true
        }
        if let index = args.firstIndex(of: "--reply-banner-test"), index + 1 < args.count {
            ReplyBannerTest.run(to: args[index + 1])
            return true
        }
        if let index = args.firstIndex(of: "--dump-notification-ax"), index + 1 < args.count {
            let filter = index + 2 < args.count ? args[index + 2] : nil
            let text = NotificationAXDebug.dump(appFilter: filter)
            try? text.write(toFile: args[index + 1], atomically: true, encoding: .utf8)
            return true
        }
        if let index = args.firstIndex(of: "--focus-tab"), index + 1 < args.count {
            BrowserTabs.focusTest(needle: args[index + 1])
            return true
        }
        if let index = args.firstIndex(of: "--dump-browser-tabs"), index + 1 < args.count {
            try? BrowserTabs.debugDump(force: args.dropFirst(index + 2).first == "force").write(toFile: args[index + 1], atomically: true, encoding: .utf8)
            return true
        }
        if let index = args.firstIndex(of: "--dump-meeting"), index + 1 < args.count {
            try? MeetingMonitor.debugDump().write(toFile: args[index + 1], atomically: true, encoding: .utf8)
            return true
        }
        if let index = args.firstIndex(of: "--pet-vision-test"), index + 1 < args.count {
            PetVision.runTest(to: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return true
        }
        if let index = args.firstIndex(of: "--pet-crawl-test"), index + 1 < args.count {
            DesktopPet.crawlTest(output: URL(fileURLWithPath: args[index + 1], isDirectory: true),
                                 petID: index + 2 < args.count ? args[index + 2] : "builtin.spider")
            return true
        }
        if let index = args.firstIndex(of: "--pet-drag-test"), index + 1 < args.count {
            DesktopPet.dragTest(output: URL(fileURLWithPath: args[index + 1], isDirectory: true),
                                petID: index + 2 < args.count ? args[index + 2] : "builtin.cat")
            return true
        }
        if let index = args.firstIndex(of: "--agent-control-test"), index + 2 < args.count {
            // Tries only the read-only MCP tools in this process (does not change settings).
            let arguments = (try? JSONSerialization.jsonObject(with: Data(args[index + 2].utf8))) as? [String: Any] ?? [:]
            var reply: [String: Any]?
            Task { reply = await AgentControl.shared.handle(["tool": args[index + 1], "arguments": arguments, "client": "test"], readOnlyTest: true) }
            while reply == nil { RunLoop.main.run(until: .now.addingTimeInterval(0.1)) }
            for item in reply?["content"] as? [[String: Any]] ?? [] {
                if let text = item["text"] as? String { print(text) }
                if let data = item["data"] as? String { print("[image \(data.count) base64 chars]") }
            }
            print("isError: \(reply?["isError"] ?? "?")")
            return true
        }
        if let index = args.firstIndex(of: "--pet-create"), index + 2 < args.count {
            // End-to-end experiment: actually runs the agent, installs the pet into the library.
            let creator = PetCreator.shared
            creator.agent = PetCreator.Agent(rawValue: args[index + 1]) ?? .codex
            creator.text = args[index + 2]
            creator.start()
            print("started: \(creator.phase)")
            while creator.phase == .working { RunLoop.main.run(until: .now.addingTimeInterval(1)) }
            print("result: \(creator.phase), images: \(creator.pictureCount), id: \(creator.createdID ?? "-")")
            return true
        }
        if let index = args.firstIndex(of: "--pet-ai-test"), index + 4 < args.count {
            PetAIDebug.run(output: URL(fileURLWithPath: args[index + 1], isDirectory: true), arguments: Array(args[(index + 2)...]))
            return true
        }
        if let index = args.firstIndex(of: "--pet-import-test"), index + 2 < args.count {
            PetImportDebug.run(output: URL(fileURLWithPath: args[index + 1], isDirectory: true),
                               files: args[(index + 2)...].map { URL(fileURLWithPath: $0) })
            return true
        }
        if let index = args.firstIndex(of: "--screen-watch-test"), index + 1 < args.count {
            MeetingMonitor.screenWatchTest(to: args[index + 1])
            return true
        }
        if let index = args.firstIndex(of: "--dump-pet-ledges"), index + 1 < args.count {
            let tree = index + 2 < args.count ? args[index + 2] : nil
            try? PetLedgeScanner.dump(tree: tree).write(toFile: args[index + 1], atomically: true, encoding: .utf8)
            return true
        }
        if let index = args.firstIndex(of: "--shelf-tools-test"), index + 1 < args.count {
            ShelfToolsDebug.run(in: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return true
        }
        if let index = args.firstIndex(of: "--glass-snapshot"), index + 1 < args.count {
            GlassDebug.run(to: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return true
        }
        if let index = args.firstIndex(of: "--search-settings"), index + 1 < args.count {
            SettingsSearchDebug.printResults(Array(args[(index + 1)...]))
            return true
        }
        if let index = args.firstIndex(of: "--pet-lab"), index + 1 < args.count {
            DesktopPet.lab(output: URL(fileURLWithPath: args[index + 1], isDirectory: true), petID: index + 2 < args.count ? args[index + 2] : nil)
            return true
        }
        if args.contains("--pet-brain-sim") {
            print(PetBrain.simulationReport())
            return true
        }
        if let index = args.firstIndex(of: "--pet-sim"), index + 1 < args.count {
            let rest = Array(args[(index + 2)...])
            let pet = rest.first.flatMap { $0.contains(".") ? $0 : nil }
            DesktopPet.simulate(output: URL(fileURLWithPath: args[index + 1], isDirectory: true), petID: pet,
                                scenarios: pet == nil ? rest : Array(rest.dropFirst()))
            return true
        }
        if let index = args.firstIndex(of: "--pet-events-shot"), index + 1 < args.count {
            SettingsSearchDebug.petEvents(to: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return true
        }
        if args.contains("--pet-presence") {
            // Puts nothing on screen: the current result of full-screen / game / audio detection.
            let front = NSWorkspace.shared.frontmostApplication
            print("displays covered by full screen: \(DesktopPet.coveredDisplays().count) / \(NSScreen.screens.count)")
            print("frontmost app: \(front?.bundleIdentifier ?? "-"), is game: \(DesktopPet.isGame(front))")
            print("audio playing: \(DesktopPet.audioIsPlaying())")
            print("experiments postponed: \(DesktopPet.doNotDisturbReason() ?? "no")")
            print("full-screen computation self-test:\n" + DesktopPet.coveredSelfTest())
            return true
        }
        if let index = args.firstIndex(of: "--pet-bench"), index + 1 < args.count {
            PetBench.run(output: URL(fileURLWithPath: args[index + 1], isDirectory: true), scenarios: Array(args[(index + 2)...]))
            return true
        }
        if let index = args.firstIndex(of: "--pet-settings-shot"), index + 1 < args.count {
            SettingsSearchDebug.petPage(to: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return true
        }
        if let index = args.firstIndex(of: "--snapshot-settings-pages"), index + 1 < args.count {
            // --snapshot-settings-pages <folder> [page…]: each settings page as an image (all pages when none is named).
            let directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
            let pages = args[(index + 2)...].compactMap(SettingsPage.init(rawValue:))
            SettingsSearchDebug.pages(pages.isEmpty ? SettingsPage.allCases : pages, to: directory)
            return true
        }
        if let index = args.firstIndex(of: "--snapshot-settings"), index + 1 < args.count {
            let directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            SettingsSearchDebug.snapshot(to: directory)
            return true
        }
        if args.contains("--release-self-test") {
            // Experiment for the pure rules about distribution; puts nothing on screen.
            let home = "/Users/x"
            let places: [(String, InstallLocation.Place)] = [
                ("/Applications/Benek.app", .applications), ("/Users/x/Applications/Benek.app", .applications),
                ("/Users/x/Downloads/Benek.app", .elsewhere), ("/Volumes/Benek/Benek.app", .elsewhere),
                ("/private/var/folders/ab/T/AppTranslocation/1234/d/Benek.app", .elsewhere),
                ("/Users/x/dev/benek/build/Build/Products/Release/Benek.app", .developerBuild),
                ("/Users/x/dev/benek/build.noindex/Build/Products/Release/Benek.app", .developerBuild),
            ]
            var failures = 0
            for (path, expected) in places where InstallLocation.place(of: path, home: home) != expected { failures += 1; print("PLACE WRONG:", path) }
            // Migration of data left under the old name: in temporary folders, without touching real data.
            let files = FileManager.default
            let sandbox = files.temporaryDirectory.appendingPathComponent("BenekSelfTest-\(UUID().uuidString)", isDirectory: true)
            defer { try? files.removeItem(at: sandbox) }
            func write(_ text: String, _ path: String) {
                let url = sandbox.appendingPathComponent(path)
                try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? text.write(to: url, atomically: true, encoding: .utf8)
            }
            func read(_ path: String) -> String? { try? String(contentsOf: sandbox.appendingPathComponent(path), encoding: .utf8) }
            var migration = 0
            func expect(_ condition: Bool, _ what: String) { migration += 1; if !condition { failures += 1; print("MIGRATION FAILED:", what) } }
            // 1. No new folder: the old folder is moved as it is.
            write("a", "one/old/pets/a.json")
            expect(LegacyMigration.merge(sandbox.appendingPathComponent("one/old"), into: sandbox.appendingPathComponent("one/new")) == 1, "move count")
            expect(read("one/new/pets/a.json") == "a" && !files.fileExists(atPath: sandbox.appendingPathComponent("one/old").path), "folder moved")
            // 2. New folder exists: only those not there are moved, existing ones are not overwritten.
            write("eski", "two/old/shelf.json"); write("eski", "two/old/clipboard.json"); write("yeni", "two/new/shelf.json")
            expect(LegacyMigration.merge(sandbox.appendingPathComponent("two/old"), into: sandbox.appendingPathComponent("two/new")) == 1, "merge count")
            expect(read("two/new/shelf.json") == "yeni" && read("two/new/clipboard.json") == "eski", "not overwritten")
            expect(read("two/old/shelf.json") == "eski", "unmoved file stayed in its old place")
            // 3. No old folder: nothing happens.
            expect(LegacyMigration.merge(sandbox.appendingPathComponent("none"), into: sandbox.appendingPathComponent("three/new")) == 0
                   && !files.fileExists(atPath: sandbox.appendingPathComponent("three/new").path), "untouched if old is missing")
            // 4. If the old folder is a link to the new one: nothing to move.
            write("x", "four/new/x.json")
            try? files.createSymbolicLink(at: sandbox.appendingPathComponent("four/old"), withDestinationURL: sandbox.appendingPathComponent("four/new"))
            expect(LegacyMigration.merge(sandbox.appendingPathComponent("four/old"), into: sandbox.appendingPathComponent("four/new")) == 0
                   && read("four/new/x.json") == "x", "link preserved")
            print(failures == 0 ? "release-self-test: \(places.count + migration) rules passed" : "release-self-test: \(failures) failures")
            return true
        }
        guard let index = args.firstIndex(of: "--render-previews"), index + 1 < args.count else { return false }
        let directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let only = index + 2 < args.count ? args[index + 2] : nil
        if only == "onboarding" || only == "onboarding-dark" {
            renderOnboarding(to: directory, scheme: only == "onboarding" ? .light : .dark)
        } else if only == "pets" {
            renderPets(to: directory)
        } else if only == "petdemo" {
            renderPetDemos(to: directory)
        } else {
            render(to: directory, only: only)
        }
        return true
    }

    /// Promo scenes: row = scene, column = different moments.
    private static func renderPetDemos(to directory: URL) {
        isRendering = true
        let times: [Double] = [0.5, 2.6, 3.6, 5.2, 7.4, 9.6, 12.0, 14.5]
        for (name, pet) in [("cat", BuiltinPets.cat), ("bird", BuiltinPets.bird)] {
            let content = VStack(alignment: .leading, spacing: 6) {
                ForEach(PetDemoScene.Kind.allCases) { kind in
                    HStack(spacing: 6) {
                        ForEach(times, id: \.self) { time in
                            PetDemoScene(kind: kind, definition: pet, time: time).frame(width: 300)
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.black)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1.5
            guard let rendered = renderer.cgImage, let image = sRGB(rendered) else { continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent("petdemo-\(name).png"))
        }
    }

    /// All motions of each pet: row = motion, column = frame.
    private static func renderPets(to directory: URL) {
        isRendering = true
        PetLibrary.ensureDirectory()
        for definition in BuiltinPets.all + PetLibrary.loadPacks() {
            let rows = PetAction.allCases.filter(definition.has)
            let scale: CGFloat = 5
            let cell = CGSize(width: definition.size.width / definition.scale * scale + 12,
                              height: definition.size.height / definition.scale * scale + 12)
            let columns = rows.map { definition.animations[$0]!.frames.count }.max() ?? 1
            let content = VStack(alignment: .leading, spacing: 4) {
                ForEach(rows, id: \.self) { action in
                    HStack(spacing: 4) {
                        Text(action.rawValue).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(width: 70, alignment: .leading)
                        ForEach(Array(definition.animations[action]!.frames.enumerated()), id: \.offset) { _, frame in
                            Image(decorative: frame, scale: 1).interpolation(.none).resizable()
                                .frame(width: CGFloat(frame.width) * scale, height: CGFloat(frame.height) * scale)
                                .frame(width: cell.width, height: cell.height, alignment: .bottom)
                                .background(Color(white: 0.32))
                        }
                    }
                }
            }
            .padding(12)
            .frame(width: 70 + CGFloat(columns) * (cell.width + 4) + 40, alignment: .leading)
            .background(Color(white: 0.18))
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            guard let image = renderer.cgImage else { continue }
            let url = directory.appendingPathComponent("pet-\(definition.id).png")
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
            renderPoses(definition, to: directory)
        }
    }

    /// Postures on a wall, ceiling and corner; the blue line is the surface it clings to. The feet should face the line, the face the direction of travel.
    private static func renderPoses(_ definition: PetDefinition, to directory: URL) {
        typealias Case = (title: String, pose: DesktopPet.Pose, onRight: Bool, up: Bool, right: Bool, action: PetAction)
        let cases: [Case] = [
            ("ground →", .upright, true, true, true, .walk), ("ground ←", .upright, true, true, false, .walk),
            ("wall right ↑", .wall, true, true, true, .climb), ("wall right ↓", .wall, true, false, true, .climb),
            ("wall left ↑", .wall, false, true, true, .climb), ("wall left ↓", .wall, false, false, true, .climb),
            ("ceiling →", .ceiling, true, true, true, .walk), ("ceiling ←", .ceiling, true, true, false, .walk),
            ("corner", .hang, true, true, false, .hang),
        ]
        let scale: CGFloat = 5
        let box = CGSize(width: definition.size.width / definition.scale * scale, height: definition.size.height / definition.scale * scale)
        let side = max(box.width, box.height) + 16
        let content = HStack(spacing: 10) {
            ForEach(Array(cases.enumerated()), id: \.offset) { _, item in
                let (rotation, flipped) = DesktopPet.orientation(item.pose, wallOnRight: item.onRight, climbingUp: item.up,
                                                                 facingRight: item.right, facesRight: definition.facesRight)
                let frame = definition.animation(for: item.action).1.frames[0]
                VStack(spacing: 4) {
                    ZStack {
                        ZStack(alignment: .bottom) {
                            Image(decorative: frame, scale: 1).interpolation(.none).resizable()
                                .frame(width: CGFloat(frame.width) * scale, height: CGFloat(frame.height) * scale)
                        }
                        .frame(width: box.width, height: box.height, alignment: .bottom)
                        .scaleEffect(x: flipped ? -1 : 1, y: 1)
                        .rotationEffect(.degrees(rotation))
                        surface(item.pose, onRight: item.onRight, box: box)
                    }
                    .frame(width: side, height: side)
                    .background(Color(white: 0.32))
                    Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .padding(12)
        .background(Color(white: 0.18))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        let url = directory.appendingPathComponent("poses-\(definition.id).png")
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    @ViewBuilder
    private static func surface(_ pose: DesktopPet.Pose, onRight: Bool, box: CGSize) -> some View {
        let line = Color.cyan
        switch pose {
        case .upright: line.frame(height: 2).offset(y: box.height / 2 + 1)
        case .ceiling: line.frame(height: 2).offset(y: -box.height / 2 - 1)
        case .hang: line.frame(width: box.width / 2, height: 2).offset(x: box.width * 0.05 + box.width / 4, y: -box.height / 2 - 1)
        case .wall: line.frame(width: 2).offset(x: (onRight ? 1 : -1) * (box.height / 2 + 1))
        }
    }

    private static func renderOnboarding(to directory: URL, scheme: ColorScheme) {
        isRendering = true
        let model = OnboardingModel()
        for step in OnboardingModel.Step.allCases {
            model.loadPreview(step: step, scheme: scheme)
            let size = OnboardingView.size
            let renderer = ImageRenderer(content: OnboardingView(model: model).frame(width: size.width, height: size.height))
            RunLoop.main.run(until: .now.addingTimeInterval(0.3))
            renderer.scale = 2
            guard let rendered = renderer.cgImage, let image = sRGB(rendered) else { continue }
            let url = directory.appendingPathComponent("onboarding-\(step.rawValue)-\(step.title).png")
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        }
        // The pet step once more with the Screen Vision comparison open.
        OnboardingWindowController.previewPetDemo = .linesOn
        defer { OnboardingWindowController.previewPetDemo = .roam }
        model.loadPreview(step: .pet, scheme: scheme)
        let renderer = ImageRenderer(content: OnboardingView(model: model).frame(width: OnboardingView.size.width, height: OnboardingView.size.height))
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        renderer.scale = 2
        if let rendered = renderer.cgImage, let image = sRGB(rendered) {
            let url = directory.appendingPathComponent("onboarding-\(OnboardingModel.Step.pet.rawValue)b-vision.png")
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    private struct Scenario {
        let name: String
        var style: NotchStyle = .notch
        var media = true
        /// Draws it the way a MacBook with a hardware notch (camera in the middle) shows it.
        var macBook = false
        /// Shows the lyric line with sample lyrics.
        var lyrics = false
        let setup: (NotchViewModel) -> Void
    }

    private static func render(to directory: URL, only: String?) {
        guard let screen = NSScreen.screens.first else { return }
        isRendering = true
        let center = LiveActivityCenter.shared
        let scenarios: [Scenario] = [
            Scenario(name: "01-idle", media: false) { _ in },
            Scenario(name: "02-media-compact") { _ in center.mediaActive = true },
            Scenario(name: "03-track-change") { _ in center.show(.trackChange, for: 60) },
            Scenario(name: "04-hud-volume") { _ in center.show(.hud(.volume, level: 0.62, muted: false), for: 60) },
            Scenario(name: "05-charging") { _ in center.show(.charging(level: 76, isCharging: true), for: 60) },
            Scenario(name: "06-airpods") { _ in
                center.show(.bluetooth(name: "AirPods Pro", symbol: "airpodspro", battery: 84, connected: true), for: 60)
            },
            Scenario(name: "07-open-home") { vm in vm.open(tab: .home) },
            Scenario(name: "08-open-home-empty", media: false) { vm in vm.open(tab: .home) },
            Scenario(name: "09-open-shelf") { vm in vm.open(tab: .shelf) },
            Scenario(name: "10-open-timer") { vm in vm.open(tab: .timer) },
            Scenario(name: "11-island-media", style: .island) { _ in center.mediaActive = true },
            Scenario(name: "12-island-open", style: .island) { vm in vm.open(tab: .home) },
            Scenario(name: "13-timer-compact") { _ in
                TimerController.shared.start(minutes: 25)
            },
            Scenario(name: "14-duo-media-timer") { _ in
                center.mediaActive = true
                TimerController.shared.start(minutes: 12)
            },
            Scenario(name: "15-event") { _ in
                CalendarService.shared.loadPreviewEvents()
            },
            Scenario(name: "16-hud-loud") { _ in
                center.mediaActive = true
                center.show(.hud(.volume, level: 0.94, muted: false), for: 60)
            },
            Scenario(name: "17-unlock") { _ in center.show(.unlocked, for: 60) },
            Scenario(name: "18-focus") { _ in
                center.show(.focus(name: PreviewSample.text("Do Not Disturb", tr: "Rahatsız Etme"), symbol: "moon.fill", on: true), for: 60)
            },
            Scenario(name: "24-mic-muted") { _ in
                center.show(.micMute(muted: true, unsupported: false), for: 60)
            },
            Scenario(name: "22-progress-outline") { _ in
                AppSettings.shared.progressOutline = true
                center.mediaActive = true
            },
            Scenario(name: "21-notification") { _ in
                NotificationMirror.shared.loadPreview()
                center.show(.notification, for: 60)
            },
            Scenario(name: "21b-notification-code") { _ in
                NotificationMirror.shared.loadPreview(code: true)
                center.show(.notification, for: 60)
            },
            Scenario(name: "23b-open-notifications-code") { vm in
                NotificationMirror.shared.loadPreview(code: true)
                vm.open(tab: .notifications)
            },
            Scenario(name: "23c-open-notifications-actions") { vm in
                NotificationMirror.shared.loadPreview(actions: true)
                vm.open(tab: .notifications)
            },
            Scenario(name: "21c-notification-action") { _ in
                NotificationMirror.shared.loadPreview(actions: true)
                center.show(.notification, for: 60)
            },
            Scenario(name: "23-open-notifications") { vm in
                NotificationMirror.shared.loadPreview()
                vm.open(tab: .notifications)
            },
            Scenario(name: "25-notification-reply") { vm in
                NotificationMirror.shared.loadPreview()
                NotificationMirror.shared.replyingTo = -1
                vm.open(tab: .notifications)
            },
            Scenario(name: "26-open-clipboard") { vm in
                ClipboardHistory.shared.loadPreview()
                vm.open(tab: .clipboard)
            },
            Scenario(name: "28-download", media: false) { _ in
                DownloadMonitor.shared.loadPreview(done: false)
            },
            Scenario(name: "29-download-done") { _ in
                DownloadMonitor.shared.loadPreview(done: true)
                LiveActivityCenter.shared.show(.downloadDone, for: 60)
            },
            Scenario(name: "30-screenshot") { _ in
                ScreenshotMonitor.shared.loadPreview()
                LiveActivityCenter.shared.show(.screenshot, for: 60)
            },
            Scenario(name: "35-open-ai") { vm in
                AIUsageService.shared.loadPreview()
                AIUsageService.shared.selected = nil
                vm.open(tab: .ai)
            },
            Scenario(name: "35e-ai-cost") { vm in
                AIUsageService.shared.loadPreview()
                AICostService.shared.loadPreview()
                AIUsageService.shared.selected = AICostService.selectionID
                vm.open(tab: .ai)
            },
            Scenario(name: "35b-ai-claude") { vm in
                AIUsageService.shared.loadPreview()
                vm.open(tab: .ai)
            },
            Scenario(name: "35c-ai-openrouter") { vm in
                AIUsageService.shared.loadPreview()
                AIUsageService.shared.selected = AIProvider.openrouter.rawValue
                vm.open(tab: .ai)
            },
            Scenario(name: "36-ai-meter", media: false) { _ in
                AIUsageService.shared.loadPreview()
                center.aiUsageActive = true
            },
            Scenario(name: "37-ai-alert") { _ in
                AIUsageService.shared.loadPreview(alert: true)
                center.show(.aiAlert, for: 60)
            },
            Scenario(name: "38-agent-approval") { _ in
                AgentApprovals.shared.loadPreview()
            },
            Scenario(name: "39-agent-question") { _ in
                AgentApprovals.shared.loadPreview(question: true)
            },
            Scenario(name: "54-agent-working") { _ in
                AgentSessions.shared.loadPreview(done: false)
            },
            Scenario(name: "70-meeting-zoom") { _ in
                MeetingMonitor.shared.loadPreview(platform: .zoom)
            },
            Scenario(name: "71-meeting-zoom-muted-sharing") { _ in
                MeetingMonitor.shared.loadPreview(platform: .zoom, muted: true, sharing: true)
            },
            Scenario(name: "72-meeting-zoom-controls") { _ in
                MeetingMonitor.shared.loadPreview(platform: .zoom, controls: true)
            },
            Scenario(name: "73-meeting-meet-controls") { _ in
                MeetingMonitor.shared.loadPreview(platform: .meet, inBrowser: true, controls: true)
            },
            Scenario(name: "74-meeting-duo-media") { _ in
                MeetingMonitor.shared.loadPreview(platform: .meet, inBrowser: true)
                center.mediaActive = true
            },
            Scenario(name: "75-meeting-island-controls", style: .island) { _ in
                MeetingMonitor.shared.loadPreview(platform: .zoom, muted: true, controls: true)
            },
            Scenario(name: "76-meeting-teams-web-controls") { _ in
                MeetingMonitor.shared.loadPreview(platform: .teams, inBrowser: true, controls: true)
            },
            Scenario(name: "77-screen-share") { _ in
                MeetingMonitor.shared.loadSharingPreview()
            },
            Scenario(name: "78-screen-share-controls") { _ in
                MeetingMonitor.shared.loadSharingPreview(controls: true)
            },
            Scenario(name: "80-macbook-media", macBook: true) { _ in center.mediaActive = true },
            Scenario(name: "96-updated", media: false) { _ in
                Changelog.loadPreview()
                center.show(.update, for: 60)
            },
            Scenario(name: "90-lyrics-below", lyrics: true) { _ in center.mediaActive = true },
            Scenario(name: "91-lyrics-window-below", lyrics: true) { vm in
                center.mediaActive = true
                vm.setLyricsWindowBelow(true)
            },
            Scenario(name: "92-lyrics-agent", lyrics: true) { _ in
                center.mediaActive = true
                center.agentWorkingActive = true
            },
            Scenario(name: "93-lyrics-agent-window-below", lyrics: true) { vm in
                center.mediaActive = true
                center.agentWorkingActive = true
                vm.setLyricsWindowBelow(true)
            },
            Scenario(name: "94-macbook-lyrics-window-below", macBook: true, lyrics: true) { vm in
                center.mediaActive = true
                vm.setLyricsWindowBelow(true)
            },
            Scenario(name: "95-macbook-lyrics-agent-window-below", macBook: true, lyrics: true) { vm in
                center.mediaActive = true
                center.agentWorkingActive = true
                vm.setLyricsWindowBelow(true)
            },
            Scenario(name: "81-macbook-charging", macBook: true) { _ in center.show(.charging(level: 76, isCharging: true), for: 60) },
            Scenario(name: "82-macbook-notification", macBook: true) { _ in
                NotificationMirror.shared.loadPreview()
                center.show(.notification, for: 60)
            },
            Scenario(name: "83-macbook-agent-approval", macBook: true) { _ in AgentApprovals.shared.loadPreview() },
            Scenario(name: "84-macbook-open-home", macBook: true) { vm in vm.open(tab: .home) },
            Scenario(name: "85-macbook-open-system", macBook: true) { vm in vm.open(tab: .system) },
            Scenario(name: "55-agent-done") { _ in
                AgentSessions.shared.loadPreview(done: true)
                center.show(.agentDone, for: 60)
            },
            Scenario(name: "39-disk") { _ in
                DiskMonitor.shared.loadPreview()
                center.show(.disk, for: 60)
            },
            Scenario(name: "40-qr") { _ in
                QRScanner.shared.loadPreview()
                center.show(.qr, for: 60)
            },
            Scenario(name: "41-pomodoro") { vm in
                PomodoroController.shared.loadPreview()
                TimerController.shared.mode = .pomodoro
                vm.open(tab: .timer)
            },
            Scenario(name: "41b-pomodoro-compact") { _ in
                PomodoroController.shared.loadPreview()
                center.pomodoroActive = true
            },
            Scenario(name: "42-stopwatch") { vm in
                StopwatchController.shared.loadPreview()
                TimerController.shared.mode = .stopwatch
                vm.open(tab: .timer)
            },
            Scenario(name: "44-space") { _ in
                SpaceMonitor.shared.loadPreview()
                center.show(.space, for: 60)
            },
            Scenario(name: "45-keyboard-clean") { _ in
                KeyboardCleaner.shared.loadPreview()
                center.keyboardCleanActive = true
            },
            Scenario(name: "47-controls", style: .island) { vm in
                vm.open(tab: .home)
                vm.showsControls = true
                vm.togglePin()
            },
            Scenario(name: "48-open-keyboard-clean", style: .island) { vm in
                KeyboardCleaner.shared.loadPreview()
                center.keyboardCleanActive = true
                vm.open(tab: .home)
            },
            // Pointer behavior: hovering over an event with buttons should not open the notch.
            Scenario(name: "49-hover-keyboard-clean", style: .island) { vm in
                KeyboardCleaner.shared.loadPreview()
                center.keyboardCleanActive = true
                let rect = vm.shapeRect(for: vm.closedSize)
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX + 60, y: rect.midY))
            },
            // Comparison: on music, hovering opens it.
            Scenario(name: "50-hover-media", style: .island) { vm in
                center.mediaActive = true
                let rect = vm.shapeRect(for: vm.closedSize)
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX, y: rect.midY))
            },
            // While pinned, it stays open when the pointer moves away and when clicking outside.
            Scenario(name: "51-pinned-mouse-out", style: .island) { vm in
                let rect = vm.shapeRect(for: vm.closedSize)
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX, y: rect.midY))
                vm.open(tab: .home)
                vm.togglePin()
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX, y: rect.minY - 400))
                vm.handleMouse(.leftMouseDown, location: CGPoint(x: rect.midX, y: rect.minY - 400))
            },
            // When not pinned, the same gesture closes it.
            Scenario(name: "52-unpinned-mouse-out", style: .island) { vm in
                let rect = vm.shapeRect(for: vm.closedSize)
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX, y: rect.midY))
                vm.open(tab: .home)
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX, y: rect.minY - 400))
            },
            // A temporary event with buttons does not disappear while the pointer is over it, even after its time runs out.
            Scenario(name: "53-hover-holds-disk", style: .island) { vm in
                DiskMonitor.shared.loadPreview()
                center.show(.disk, for: 0.3)
                let rect = vm.shapeRect(for: vm.closedSize)
                vm.handleMouse(.mouseMoved, location: CGPoint(x: rect.midX, y: rect.midY))
            },
            Scenario(name: "46-keystroke") { _ in
                KeystrokeOverlay.shared.loadPreview()
                center.show(.keystroke, for: 60)
            },
            Scenario(name: "43-break") { _ in
                BreakReminders.shared.loadPreview()
                center.show(.breakReminder, for: 60)
            },
            Scenario(name: "31e-system-sound") { vm in
                SystemStats.shared.loadPreview()
                AppAudioMixer.shared.loadPreview()
                SystemStats.shared.section = .sound
                vm.open(tab: .system)
            },
            Scenario(name: "31d-system-display") { vm in
                SystemStats.shared.loadPreview()
                ExternalBrightness.shared.loadPreview()
                SystemStats.shared.section = .display
                vm.open(tab: .system)
            },
            Scenario(name: "31-open-system") { vm in
                SystemStats.shared.loadPreview()
                vm.open(tab: .system)
            },
            Scenario(name: "31b-system-memory") { vm in
                SystemStats.shared.loadPreview()
                SystemStats.shared.section = .memory
                vm.open(tab: .system)
            },
            Scenario(name: "31c-system-network") { vm in
                SystemStats.shared.loadPreview()
                SystemStats.shared.section = .network
                vm.open(tab: .system)
            },
            Scenario(name: "31d-system-disk") { vm in
                SystemStats.shared.loadPreview()
                SystemStats.shared.section = .disk
                vm.open(tab: .system)
            },
            Scenario(name: "31e-system-apps") { vm in
                SystemStats.shared.loadPreview()
                UserDefaults.standard.set(UsagePeriod.now.rawValue, forKey: "systemAppsPeriod")
                SystemStats.shared.section = .apps
                vm.open(tab: .system)
            },
            Scenario(name: "31f-system-usage-hour") { vm in
                SystemStats.shared.loadPreview()
                AppUsageHistory.shared.loadPreview()
                UserDefaults.standard.set(UsagePeriod.hour.rawValue, forKey: "systemAppsPeriod")
                SystemStats.shared.section = .apps
                vm.open(tab: .system)
            },
            Scenario(name: "31g-system-usage-today") { vm in
                SystemStats.shared.loadPreview()
                AppUsageHistory.shared.loadPreview()
                UserDefaults.standard.set(UsagePeriod.today.rawValue, forKey: "systemAppsPeriod")
                SystemStats.shared.section = .apps
                vm.open(tab: .system)
            },
            Scenario(name: "32-system-meter", media: false) { _ in
                SystemStats.shared.loadPreview()
                center.systemStatsActive = true
            },
            Scenario(name: "33-system-alert") { _ in
                SystemStats.shared.loadPreview(alert: true)
                center.show(.systemAlert, for: 60)
            },
            Scenario(name: "27-open-notes") { vm in
                RemindersService.shared.loadPreview()
                QuickNote.shared.loadPreview()
                vm.open(tab: .notes)
            },
            Scenario(name: "19-open-calendar") { vm in
                CalendarService.shared.loadPreviewEvents()
                vm.open(tab: .calendar)
            },
            Scenario(name: "20-open-home-event") { vm in
                CalendarService.shared.loadPreviewEvents()
                vm.open(tab: .home)
            },
            Scenario(name: "56-open-home-agents") { vm in
                CalendarService.shared.loadPreviewEvents()
                AgentSessions.shared.loadPreview(done: false, home: true)
                vm.open(tab: .home)
            },
            Scenario(name: "57-open-home-agents-no-media", media: false) { vm in
                CalendarService.shared.loadPreviewEvents()
                AgentSessions.shared.loadPreview(done: false, home: true)
                vm.open(tab: .home)
            },
            Scenario(name: "58-petcreator-open", media: false) { vm in
                PetCreator.shared.loadPreview(.idle)
                vm.open(tab: .home)
                vm.showsPetCreator = true
            },
            Scenario(name: "59-petcreator-working-open", media: false) { vm in
                PetCreator.shared.loadPreview(.working)
                vm.open(tab: .home)
                vm.showsPetCreator = true
            },
            Scenario(name: "60-petcreator-working", media: false) { _ in PetCreator.shared.loadPreview(.working) },
            Scenario(name: "61-petcreator-done", media: false) { _ in
                PetCreator.shared.loadPreview(.done(name: "Ember"))
                center.show(.petCreated, for: 60)
            },
            Scenario(name: "62-petcreator-failed", media: false) { _ in
                PetCreator.shared.loadPreview(.failed(String(localized: "Couldn’t find the pet in the AI’s pictures.")))
                center.show(.petCreated, for: 60)
            },
            Scenario(name: "65-update", media: false) { _ in
                UpdateChecker.shared.loadPreview()
                center.show(.update, for: 60)
            },
            Scenario(name: "64-agentcontrol-changed", media: false) { _ in
                AgentControl.shared.loadPreview()
                center.show(.agentControl, for: 60)
            },
            Scenario(name: "66-agent-progress", media: false) { _ in
                AgentControl.shared.loadPreview(.progress)
                center.agentProgressActive = true
            },
            Scenario(name: "67-agent-message", media: false) { _ in
                AgentControl.shared.loadPreview(.message)
                center.show(.agentControl, for: 60)
            },
            Scenario(name: "68-opencode-approval") { _ in
                AgentApprovals.shared.loadPreview(openCode: true)
            },
            Scenario(name: "63-petcreator-done-open", media: false) { vm in
                PetCreator.shared.loadPreview(.done(name: "Ember"))
                vm.open(tab: .home)
                vm.showsPetCreator = true
            },
        ]

        // Scenarios switch the lyric line on and off; the user's own choice is put back afterwards.
        let userCompactLyrics = AppSettings.shared.compactLyrics
        defer { AppSettings.shared.compactLyrics = userCompactLyrics }
        for scenario in scenarios where only == nil || scenario.name.contains(only!) {
            center.dismissTransient()
            center.mediaActive = false
            center.eventActive = false
            center.approvalActive = false
            center.agentWorkingActive = false
            center.agentProgressActive = false
            AgentControl.shared.progress = nil
            AgentSessions.shared.clearPreview()
            center.pomodoroActive = false
            center.stopwatchActive = false
            center.keyboardCleanActive = false
            MeetingMonitor.shared.clearPreview()
            KeyboardCleaner.shared.loadPreview(false)
            TimerController.shared.mode = .countdown
            if scenario.name != "22-progress-outline" { AppSettings.shared.progressOutline = false }
            TimerController.shared.reset()
            WeatherService.shared.loadPreviewSnapshot()
            if scenario.media { MediaController.shared.loadPreviewSample() } else { MediaController.shared.clearPreviewSample() }
            Changelog.clearPreview()
            AppSettings.shared.compactLyrics = scenario.lyrics
            LyricsService.shared.loadPreview(scenario.lyrics)
            // The shelf is drawn with sample files in every image; the user's real file names should not end up in the images.
            ShelfStore.shared.loadPreview()

            // MacBook: a 14-inch MacBook Pro notch is about 185 × 32 points, and the menu bar is as tall as the notch.
            let geometry = scenario.macBook
                ? NotchGeometry(screenFrame: screen.frame, hasPhysicalNotch: true, style: .notch,
                                closedBody: CGSize(width: 185, height: 32), topInset: 0,
                                openWidth: NotchGeometry.openBodyWidth(besideNotch: CGSize(width: 185, height: 32)))
                : NotchGeometry.make(for: screen, style: scenario.style)
            let vm = NotchViewModel(geometry: geometry)
            scenario.setup(vm)
            // Wait for the opening animations to finish.
            RunLoop.main.run(until: .now.addingTimeInterval(0.8))

            let size = geometry.windowSize
            let menuBar = scenario.macBook ? geometry.closedBody.height : screen.menuBarHeight
            let content = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.36, green: 0.42, blue: 0.62), Color(red: 0.75, green: 0.55, blue: 0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.white.opacity(0.22)).frame(height: menuBar)
                NotchRootView(vm: vm)
                if scenario.macBook {
                    // The hardware cut-out (no pixels there) with the camera, outlined so the image shows what stays hidden.
                    ZStack {
                        UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                            .stroke(Color.red.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        Circle().fill(Color(white: 0.16)).overlay(Circle().fill(Color(red: 0.2, green: 0.25, blue: 0.45)).padding(2.5))
                            .frame(width: 8, height: 8)
                    }
                    .frame(width: geometry.closedBody.width, height: geometry.closedBody.height)
                }
            }
            .frame(width: size.width, height: size.height)

            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            guard let rendered = renderer.cgImage, let image = sRGB(rendered) else { continue }
            let rep = NSBitmapImageRep(cgImage: image)
            let url = directory.appendingPathComponent("\(scenario.name).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        if only == nil || "30-lock-screen".contains(only!) {
            renderLockScreen(to: directory.appendingPathComponent("30-lock-screen.png"))
        }
    }

    /// Lock screen card, on a dark gradient instead of the wallpaper.
    private static func renderLockScreen(to url: URL) {
        LiveActivityCenter.shared.dismissTransient()
        MediaController.shared.loadPreviewSample()
        WeatherService.shared.loadPreviewSnapshot()
        CalendarService.shared.loadPreviewEvents()
        RunLoop.main.run(until: .now.addingTimeInterval(0.5))
        let content = LockScreenOverlay()
            .frame(width: LockScreenController.cardWidth + LockScreenController.cardMargin * 2, height: 300)
            .background(LinearGradient(colors: [Color(red: 0.12, green: 0.2, blue: 0.38), Color(red: 0.45, green: 0.3, blue: 0.42)],
                                       startPoint: .top, endPoint: .bottom))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let rendered = renderer.cgImage, let image = sRGB(rendered) else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    /// ImageRenderer can produce BT.2100 PQ for HDR content; convert to sRGB for comparison.
    private static func sRGB(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}
