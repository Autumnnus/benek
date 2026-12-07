import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Pet: showcase scenes, pet selection, behavior, screen awareness and packs.
struct PetsSettings: View {
    @Bindable private var settings = AppSettings.shared
    @State private var pet = DesktopPet.shared
    @State private var demo: PetDemoScene.Kind = .roam

    private var selected: PetDefinition { pet.available.first { $0.id == settings.petID } ?? BuiltinPets.cat }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("", selection: $demo) {
                        ForEach([PetDemoScene.Kind.roam, .climb, .crawl]) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    PetDemoScene(kind: demo, definition: selected)
                    Text(demo.caption).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                Toggle("Pet on the desktop", isOn: $settings.petEnabled).settingsAnchor("petEnabled")
                    .onChange(of: settings.petEnabled) { _, on in DesktopPet.shared.setEnabled(on) }
            } footer: {
                Text("It only catches clicks on itself, so you can keep using the windows underneath. Drag it to move it, or right-click it to hide it.")
            }

            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], spacing: 6) {
                    ForEach(pet.available) { definition in
                        PetCard(definition: definition, selected: settings.petID == definition.id) {
                            settings.petID = definition.id
                            pet.reload()
                        }
                        .contextMenu { packMenu(definition) }
                    }
                }
                .padding(.vertical, 4)
                .settingsAnchor("petPicker")
                LabeledContent("Size") {
                    Slider(value: $settings.petSize, in: 0.6...1.6, step: 0.1)
                        .frame(width: 180)
                        .onChange(of: settings.petSize) { pet.reload() }
                }
                .settingsAnchor("petSize")
            } header: {
                Text("Your pet")
            } footer: {
                Text(selected.roams ? String(localized: "\(selected.name) doesn’t jump or climb — it roams freely anywhere on the screen.")
                     : selected.flies ? String(localized: "\(selected.name) flies instead of climbing, landing on top of windows.")
                     : String(localized: "Hover over it to pet it, click to make it jump, or drag it wherever you like. It startles when a notification arrives and dances while music plays."))
            }

            Section("Behavior") {
                Toggle("Climb windows and edges", isOn: $settings.petClimbsWindows).settingsAnchor("petClimbsWindows")
                Toggle("Chase the pointer", isOn: $settings.petChasesCursor).settingsAnchor("petChasesCursor")
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Stay away from spots you move it out of", isOn: $settings.petAvoidsSpots)
                    HStack(alignment: .firstTextBaseline) {
                        Text("Drag it away from the same spot a few times and it stays away longer. Drop it back there to let it return.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if (settings.petAvoidsSpots && !pet.avoidSpots.isEmpty) || !pet.favoriteSpots.isEmpty {
                            Button("Forget Spots") { pet.forgetSpots() }
                                .controlSize(.small)
                        }
                    }
                }
                .settingsAnchor("petAvoidsSpots")
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Sleep in the notch", isOn: $settings.petSleepsInNotch)
                    Text("When it’s tired, or while you’re in a call or sharing your screen, it tucks itself into the notch and peeks out now and then. Click it when it peeks to call it out.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .settingsAnchor("petSleepsInNotch")
            }

            Section {
                ForEach(PetGameKind.allCases) { kind in
                    PetGameRow(kind: kind)
                }
                LabeledContent("Try it") {
                    Menu("Start a Game") {
                        ForEach(PetGameKind.allCases) { kind in
                            Button {
                                if !settings.petEnabled {
                                    settings.petEnabled = true
                                    pet.setEnabled(true)
                                }
                                pet.play(kind)
                            } label: {
                                Label(kind.title, systemImage: kind.symbol)
                            }
                        }
                    }
                    .fixedSize()
                }
            } header: {
                Text("Games")
            } footer: {
                Text("You can also start a game by right-clicking your pet. Change what each game uses so it suits your pet: a fish for a penguin, a feather for a cat.")
            }
            .settingsAnchor("petGames")

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Events", isOn: $settings.petEventsEnabled)
                    Text("Off unless you turn it on. Short scenes play around your pet, like a raid it fights off. They use processing power only while one is playing, and never start on their own while you’re typing, in a call, sharing your screen, or watching something full screen.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .settingsAnchor("petEventsEnabled")
                if settings.petEventsEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("How often", selection: $settings.petEventFrequency) {
                            Text("Only when I start one").tag("manual")
                            Text("Now and then").tag("sometimes")
                            Text("Often").tag("often")
                        }
                        Text("A raid asks in the notch before it starts. The shorter events just begin, and you can end any of them from the notch.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Raids", isOn: $settings.petRaidsEnabled)
                        Text("Enemies come in from the edges of the screen and head for the notch; your pet fights them off. You only watch: your clicks pass straight through. The notch asks before a raid starts.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petRaidsEnabled")
                    if settings.petRaidsEnabled {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Enemies")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], alignment: .leading, spacing: 8) {
                                ForEach(PetEnemyKind.allCases) { kind in
                                    PetEnemyToggle(kind: kind, off: $settings.petRaidEnemiesOff)
                                }
                            }
                            Text("Use the brush to swap an enemy for an emoji or your own picture.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Bug hunts", isOn: $settings.petBugHuntEnabled)
                        Text("A bug scurries along the bottom of the screen and your pet pounces on it. Three bugs, usually under half a minute.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petBugHuntEnabled")
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Treasure chests", isOn: $settings.petTreasureEnabled)
                        Text("A chest drops nearby and your pet opens it. Each one holds a new toy your pet can play fetch with.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petTreasureEnabled")
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Star showers", isOn: $settings.petStarsEnabled)
                        Text("Stars drift down for a few seconds and your pet jumps to catch them. The calmest event.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petStarsEnabled")
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Duels", isOn: $settings.petDuelEnabled)
                        Text("Another pet walks in and the two spar; the first to land three touches wins. Nobody gets hurt.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petDuelEnabled")
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Thieves", isOn: $settings.petThiefEnabled)
                        Text("A sneaky shade grabs your pet’s toy and runs. Your pet chases it down to get the toy back.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petThiefEnabled")
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Butterflies", isOn: $settings.petButterflyEnabled)
                        Text("A butterfly flutters over, rests on your pet for a moment, and flies off. Your pet just watches.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petButterflyEnabled")
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Fireflies", isOn: $settings.petFirefliesEnabled)
                        Text("A few fireflies drift around your pet for a quarter of a minute. The quietest event, and the lightest on your Mac.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsAnchor("petFirefliesEnabled")
                    LabeledContent("Try it") {
                        Menu("Start an Event") {
                            ForEach(pet.enabledEvents) { kind in
                                Button {
                                    if !settings.petEnabled {
                                        settings.petEnabled = true
                                        pet.setEnabled(true)
                                    }
                                    pet.startEvent(kind)
                                } label: {
                                    Label(kind.title, systemImage: kind.symbol)
                                }
                            }
                        }
                        .fixedSize()
                        .disabled(pet.enabledEvents.isEmpty)
                    }
                }
            } header: {
                Text("Events")
            }

            Section {
                ForEach(Array(settings.petRules.enumerated()), id: \.offset) { index, _ in
                    PetRuleRow(index: index, rules: $settings.petRules)
                }
                HStack {
                    Button("Add Reaction") { settings.petRules.append(PetRule(.agentDone, .celebrate).stored) }
                    Spacer()
                    Button("Restore Defaults") { settings.petRules = PetRule.defaults }
                        .disabled(settings.petRules == PetRule.defaults)
                }
            } header: {
                Text("Reactions")
            } footer: {
                Text("Choose what your pet does when something happens on your Mac. A reaction that starts an event follows the same rules as events: it waits while you’re typing, in a call, watching a video, playing a game, or in full screen.")
            }
            .settingsAnchor("petRules")

            Section {
                PetVisionComparison(definition: selected)
                    .padding(.vertical, 4)
                PetVisionFacts()
                    .padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("See lines on the screen", isOn: $settings.petSeesLines)
                        .onChange(of: settings.petSeesLines) { _, on in
                            if on && !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
                        }
                    Text(visionText).font(.caption).foregroundStyle(.secondary)
                }
                .disabled(!settings.petClimbsWindows || selected.roams)
                .settingsAnchor("petSeesLines")
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Also land on lines inside apps", isOn: $settings.petUsesAppLines)
                        .onChange(of: settings.petUsesAppLines) { _, on in
                            if on && !AXIsProcessTrusted() { HUDController.shared.requestAccessibility() }
                        }
                    Text(accessibilityText).font(.caption).foregroundStyle(.secondary)
                }
                .disabled(!settings.petClimbsWindows || selected.roams)
                .settingsAnchor("petUsesAppLines")
            } header: {
                Text("Screen Vision")
            } footer: {
                Text("Both are off by default. Even with them off, it walks along the Dock, window edges, and the edges of the screen.")
            }

            Section {
                PetDropZone()
                    .settingsAnchor("petPacks")
                PetAICard()
                    .settingsAnchor("petAI")
                ForEach(pet.packProblems) { problem in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(problem.folder.lastPathComponent) couldn’t be loaded").font(.callout.weight(.medium))
                            Text(problem.reason).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([problem.folder]) }
                    }
                }
                LabeledContent("Pet packs folder") {
                    HStack {
                        Button("Open Folder") {
                            PetLibrary.ensureDirectory()
                            NSWorkspace.shared.open(PetLibrary.directory)
                        }
                        Button("Refresh") { pet.reload() }
                    }
                }
            } header: {
                Text("More pets")
            } footer: {
                Text("Drag drawings you’ve downloaded or bought (PNG, GIF, zip, or a folder) onto the area above. The app finds the frames, and you choose which animation each row is. Right-click a pet you’ve added to edit or delete it.")
            }
        }
        .onAppear { pet.reload() }
    }

    @ViewBuilder
    private func packMenu(_ definition: PetDefinition) -> some View {
        if let folder = PetLibrary.folder(of: definition) {
            Button("Edit…") { PetImporterWindow.shared.edit(definition) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            Divider()
            Button("Move to Trash", role: .destructive) {
                try? FileManager.default.trashItem(at: folder, resultingItemURL: nil)
                if settings.petID == definition.id { settings.petID = BuiltinPets.cat.id }
                pet.reload()
            }
        } else {
            Text("Built-in Pet")
        }
    }

    private var visionText: String {
        CGPreflightScreenCaptureAccess()
            ? String(localized: "Looks around before jumping and when the page it’s standing on scrolls.")
            : String(localized: "Looks around before jumping and when the page it’s standing on scrolls. Requires Screen Recording permission.")
    }

    private var accessibilityText: String {
        HUDController.shared.accessibilityGranted
            ? String(localized: "Uses the app’s own information instead of taking screenshots: toolbars, dividers, the top edge of a web page. The recording indicator doesn’t turn on, but this doesn’t work in apps like Chrome, VS Code, or Slack.")
            : String(localized: "Uses the app’s own information instead of taking screenshots: toolbars, dividers, the top edge of a web page. The recording indicator doesn’t turn on, but this doesn’t work in apps like Chrome, VS Code, or Slack. Requires Accessibility permission.")
    }
}

/// Drop area for drawings; clicking opens a file picker.
private struct PetDropZone: View {
    @State private var targeted = false

    var body: some View {
        Button { PetImporterWindow.shared.pickFiles() } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.on.square").font(.title2).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Pet").font(.callout.weight(.semibold))
                    Text("Drag drawings (PNG, GIF, zip, or a folder) here, or click to choose them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(targeted ? 0.15 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.5)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            DispatchQueue.main.async { PetImporterWindow.shared.importFiles(urls) }
            return true
        } isTargeted: { targeted = $0 }
    }
}

/// Opens the "Create with AI" wizard.
private struct PetAICard: View {
    @State private var creator = PetCreator.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            card
            if !creator.installed.isEmpty {
                Button("Or make one step by step with ChatGPT or Gemini…") { PetAICreatorWindow.shared.show() }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .onAppear { creator.refreshAgents() }
    }

    /// If a coding agent is installed, the description field opens in the notch; otherwise, the step-by-step wizard.
    private var card: some View {
        Button {
            if creator.installed.isEmpty { PetAICreatorWindow.shared.show() } else { NotchManager.shared.showPetCreator() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Create with AI").font(.callout.weight(.semibold))
                    if let agent = creator.installed.first {
                        Text("Describe a pet in the notch and \(agent.name) draws it, animations included. It appears on your desktop when it’s ready.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Describe a pet and have ChatGPT or Gemini draw it. The app sets up its animations for you.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.3)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct PetCard: View {
    let definition: PetDefinition
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                SpriteLoopView(frames: definition.animation(for: .walk).1.frames, fps: definition.animation(for: .walk).1.fps)
                    .frame(width: 64, height: 52)
                    .frame(width: 92, height: 60)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
                Text(definition.name).font(.callout.weight(.medium)).lineLimit(1)
                Text(definition.credit ?? (definition.id.hasPrefix("builtin") ? String(localized: "Built-in") : String(localized: "Pack")))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 104)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An enemy that comes in an ambush: its thumbnail, name, on/off checkbox and a menu to change its look.
private struct PetEnemyToggle: View {
    let kind: PetEnemyKind
    @Binding var off: [String]
    @State private var pickingEmoji = false

    private var look: PetEnemyLook { PetEnemyLibrary.look(kind) }
    private static let suggestions = ["👾", "👻", "🤖", "🦠", "🧟", "💀", "🐉", "🦂", "🕷️", "👹", "🛸", "☄️", "🐀", "🦇", "🐍", "🎃", "🧌", "🦖"]

    var body: some View {
        HStack(spacing: 4) {
            Toggle(isOn: Binding(get: { !off.contains(kind.rawValue) }, set: { on in
                if on { off.removeAll { $0 == kind.rawValue } } else if !off.contains(kind.rawValue) { off.append(kind.rawValue) }
            })) {
                HStack(spacing: 6) {
                    if let image = PetEnemyLibrary.thumbnail(kind) {
                        Image(decorative: image, scale: 1)
                            .interpolation(look == .drawing ? .none : .high)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 28, height: 28)
                    }
                    Text(kind.title)
                }
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 2)
            Menu {
                Button("Use an Emoji…") { pickingEmoji = true }
                Button("Choose an Image…") { chooseImage() }
                if look != .drawing {
                    Divider()
                    Button("Use the Original Drawing") { PetEnemyLibrary.reset(kind) }
                }
            } label: {
                Image(systemName: "paintbrush")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change how \(kind.title) looks")
            .popover(isPresented: $pickingEmoji, arrowEdge: .bottom) {
                PetEmojiPicker(title: String(localized: "Pick an emoji for \(kind.title)"), suggestions: Self.suggestions) { emoji in
                    PetEnemyLibrary.setEmoji(kind, emoji)
                    pickingEmoji = false
                }
            }
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose an image for \(kind.title). A picture with a transparent background that faces right works best.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !PetEnemyLibrary.setImage(kind, from: url) { NSSound.beep() }
    }
}

/// Emoji picker: ready-made suggestions or an emoji typed by hand. If `reset` is given, a button to return to our own drawing appears at the bottom.
private struct PetEmojiPicker: View {
    let title: String
    let suggestions: [String]
    var reset: (() -> Void)?
    let pick: (String) -> Void
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.callout.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 6), spacing: 4) {
                ForEach(suggestions, id: \.self) { emoji in
                    Button { pick(emoji) } label: {
                        Text(verbatim: emoji).font(.system(size: 20)).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                TextField("Or type an emoji", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(use)
                Button("Use", action: use)
                    .disabled(typed.isEmpty)
            }
            if let reset {
                Button("Use the Original Drawing", action: reset)
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 236)
    }

    private func use() {
        if let emoji = PetEnemyLibrary.firstEmoji(in: typed) { pick(emoji) } else { NSSound.beep() }
    }
}

/// A game: its name, what it is, and the object used in the game (changed on click).
private struct PetGameRow: View {
    let kind: PetGameKind
    @State private var picking = false

    private var suggestions: [String] {
        // In Fetch, toys that come out of chests come first.
        let found = kind == .fetch ? AppSettings.shared.petFoundToys : []
        return found + kind.suggestions.filter { !found.contains($0) }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: kind.symbol).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                Text(kind.caption).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if kind != .tag {
                Button { picking = true } label: {
                    Text(verbatim: kind.item.isEmpty ? kind.defaultItem : kind.item).font(.system(size: 17))
                        .frame(width: 26, height: 22)
                }
                .help("Change what this game uses")
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    PetEmojiPicker(title: String(localized: "Pick something for \(kind.title)"), suggestions: Array(suggestions.prefix(18)),
                                   reset: kind.item.isEmpty ? nil : {
                                       kind.item = ""
                                       picking = false
                                   }) { emoji in
                        kind.item = emoji
                        picking = false
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// A rule: "when this happens → do that".
private struct PetRuleRow: View {
    let index: Int
    @Binding var rules: [String]

    private var rule: PetRule {
        (rules.indices.contains(index) ? PetRule(stored: rules[index]) : nil) ?? PetRule(.agentDone, .celebrate)
    }

    private func store(_ rule: PetRule) {
        if rules.indices.contains(index) { rules[index] = rule.stored }
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(get: { rule.trigger }, set: { store(PetRule($0, rule.reaction)) })) {
                ForEach(PetTrigger.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { rule.reaction }, set: { store(PetRule(rule.trigger, $0)) })) {
                ForEach(PetReaction.allCases.filter { $0.event == nil }) { Text($0.title).tag($0) }
                Divider()
                ForEach(PetReaction.allCases.filter { $0.event != nil }) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            Button {
                if rules.indices.contains(index) { rules.remove(at: index) }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove this reaction")
        }
    }
}

extension PetEnemyKind {
    var title: String {
        switch self {
        case .slime: String(localized: "Slime")
        case .skeleton: String(localized: "Skeleton")
        case .bat: String(localized: "Bat")
        case .shade: String(localized: "Shade")
        case .bug: String(localized: "Bug")
        case .boss: String(localized: "King Slime")
        }
    }
}
