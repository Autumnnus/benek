import AppKit
import Observation
import OSLog
import ScreenCaptureKit
import SwiftUI

/// A small pet living on the screen. It roams above the Dock, along the top edges of open windows and along the front app's
/// ledges (toolbar…); climbs the sides of windows and the screen, hangs from corners,
/// walks upside down under the menu bar. Hovering over it pets it, clicking makes it jump (it falls if it is clinging),
/// it can be dragged around and hidden with a right click. Apart from itself, it doesn't block clicks.
@Observable
final class DesktopPet {
    static let shared = DesktopPet()

    struct Particle: Identifiable {
        let id = UUID()
        let text: String
        let born: Date
        let dx: CGFloat
        let color: Color
        var lifetime: TimeInterval = 1.4
        /// Rising speed (points/s); if negative it drifts down (the z's of the sleep in the notch).
        var rise: CGFloat = 34
    }

    // View state (written straight to the layers, see `PetSpriteView`; SwiftUI doesn't observe it)
    @ObservationIgnored private(set) var frame: CGImage?
    @ObservationIgnored var particles: [Particle] = []
    private(set) var definition: PetDefinition = BuiltinPets.cat
    private(set) var available: [PetDefinition] = BuiltinPets.all
    /// Ones in the bundle folder that failed to load (shown in settings with the reason).
    private(set) var packProblems: [PetLibrary.Problem] = []
    /// When hiding (and right before appearing) the view shrinks and vanishes.
    @ObservationIgnored var vanished = false {
        didSet { if vanished != oldValue { view?.setVanished(vanished) } }
    }
    /// Dangling and swinging while held (degrees, clockwise; swings below the point it is held).
    @ObservationIgnored private(set) var swing: Double = 0
    /// Places where the user lifted the pet many times: it won't stay there for a while.
    var avoidSpots: [AvoidSpot] = []
    /// Places where the user pets the pet: it goes back there to rest.
    var favoriteSpots: [FavoriteSpot] = []

    // Mind (see PetMind.swift, PetBrain.swift)
    @ObservationIgnored var needs = PetNeeds()
    /// The job it is doing right now; its effect on its needs is applied when it finishes.
    @ObservationIgnored var activity: PetActivity?
    /// The next job an event wants (greeting, celebration, break invitation…).
    @ObservationIgnored var forcedActivity: PetActivity?
    @ObservationIgnored var arrival: Arrival = .sit
    @ObservationIgnored var zoomLegs = 0
    /// Sleeping by its own choice (separate from sleeping while the user is away: `isUserIdle`).
    @ObservationIgnored var napping = false
    @ObservationIgnored var pettedFor: TimeInterval = 0
    @ObservationIgnored var pettedAt: Date?
    @ObservationIgnored var awaySince: Date?
    @ObservationIgnored var needsAdvanced = Date.now
    @ObservationIgnored var moodSaved = Date.now
    @ObservationIgnored var senses = Senses()
    /// Sleeping in the notch (its home); `peeking`: has stuck its head out and is looking.
    @ObservationIgnored var atHome = false
    @ObservationIgnored var peeking = false
    @ObservationIgnored var peekStart = Date.distantPast
    @ObservationIgnored var nextPeek = Date.distantFuture
    @ObservationIgnored var homeSince = Date.distantPast
    @ObservationIgnored var homeRect = CGRect.zero
    @ObservationIgnored var homeTask: Task<Void, Never>?
    /// For experiments: needs rate, forced calm mode and a record of the decisions made.
    @ObservationIgnored var timeScale = 1.0
    @ObservationIgnored var forcedQuiet: Bool?
    @ObservationIgnored var decisions: [PetActivity] = []
    /// Hiding behind a window (see PetMind.swift): the target, whether the panel is below that window, whether it is looking.
    @ObservationIgnored var hideSpot: HideSpot?
    @ObservationIgnored var hiddenBehind = false
    @ObservationIgnored var hidePeeking = false
    /// The ongoing raid, its scene, and the moment the next raid will be proposed (see PetRaid.swift).
    @ObservationIgnored var raid: Raid?
    @ObservationIgnored var stage: EventStage?
    /// The ongoing short event: bug hunt, treasure or star shower (see PetEvents.swift).
    @ObservationIgnored var encounter: PetEncounter?
    /// For experiments: make this the event whose time has come.
    @ObservationIgnored var forcedEventKind: PetEventKind?
    /// The last moment the user was watching / playing something / in full screen (so events wait a while longer).
    @ObservationIgnored var lastWatching = Date.distantPast
    /// Tag game (see PetGames.swift).
    @ObservationIgnored var tag: TagGame?
    @ObservationIgnored var nextRaidAt: Date?
    /// The toy being played with and the game's state (see PetToys.swift).
    @ObservationIgnored var toy: PetToy?
    @ObservationIgnored var game: Game?

    @ObservationIgnored var panel: NSPanel?
    @ObservationIgnored var view: PetSpriteView?
    @ObservationIgnored var timer: Timer?
    /// Loop interval: 0 = in sync with the display, −1 = stopped.
    @ObservationIgnored var interval: TimeInterval = -1
    @ObservationIgnored var lastTick = Date.now
    /// The largest of the frames (pixels); to avoid scanning all frames every time.
    @ObservationIgnored var baseSize = CGSize(width: 18, height: 14)
    @ObservationIgnored var floorFrame = CGRect.zero
    @ObservationIgnored var idleChecked = Date.distantPast
    @ObservationIgnored var userIdle = false
    @ObservationIgnored var fullscreenDisplays: Set<CGDirectDisplayID> = []
    /// Full-screen apps the pet itself sees (see PetPresence.swift) and the timer that checks them.
    @ObservationIgnored var seenFullscreen: Set<CGDirectDisplayID> = []
    @ObservationIgnored var fullscreenWatch: Timer?
    @ObservationIgnored var watchLogged = false
    @ObservationIgnored var hiddenForFullscreen = false
    @ObservationIgnored var hideTask: Task<Void, Never>?
    var hiding: Bool { hideTask != nil }

    // Physics: standing position = middle of the feet, screen coordinates (bottom-left origin).
    // On a wall x = the wall's line, y = middle of the body; on the ceiling and while hanging y = the line it clings to.
    @ObservationIgnored var x: CGFloat = 300
    @ObservationIgnored var y: CGFloat = 0
    @ObservationIgnored var vy: CGFloat = 0
    @ObservationIgnored var airborne = false
    @ObservationIgnored var leap: Leap?
    @ObservationIgnored var pose = Pose.upright
    /// The edge it climbs or hangs from at a corner.
    @ObservationIgnored var cling: Wall?
    @ObservationIgnored var climbingUp = true
    /// The edge it walks up to in order to climb.
    @ObservationIgnored var pendingWall: Wall?

    // Behavior
    @ObservationIgnored var action: PetAction = .sit
    @ObservationIgnored var actionStart = Date.now
    /// When sitting or lying, it briefly stands up before starting to walk.
    @ObservationIgnored var standingUpUntil: Date?
    // Free roaming (spider): heading (radians, 0 = right, increases counterclockwise) and target point.
    @ObservationIgnored var heading: CGFloat = .pi / 2
    @ObservationIgnored var crawlTarget: CGPoint?
    /// Short pause midway (spiders walk in stops and starts).
    @ObservationIgnored var pauseUntil = Date.distantPast
    @ObservationIgnored var busyUntil = Date.now
    @ObservationIgnored var walkTarget: CGFloat?
    @ObservationIgnored var facingRight = true

    // Motion layer: liveliness added to the drawing (needs no new art, works on every pet).
    /// Spring: positive = stretch, negative = squash. Crouches when jumping, stretches in the air, squashes and recovers on landing.
    @ObservationIgnored var squash: CGFloat = 0
    @ObservationIgnored var squashVelocity: CGFloat = 0
    /// Forward lean while running (degrees).
    @ObservationIgnored var lean: Double = 0
    /// Mirroring of the drawing (1 … −1): when changing direction it turns by passing through the middle.
    @ObservationIgnored var flip: CGFloat = 1
    /// Height of the feet above the ground: the bounce of hopping pets.
    @ObservationIgnored var lift: CGFloat = 0
    /// Current walking speed: starts by accelerating, slows down when approaching the target.
    @ObservationIgnored var speed: CGFloat = 0
    /// Distance traveled: walking frames advance with distance, not with the clock (when it slows down the feet slow down too, no sliding).
    @ObservationIgnored var travelled: CGFloat = 0
    /// Phase (0…1) of the current hop of a hopping pet.
    @ObservationIgnored var hopPhase: CGFloat = 0
    @ObservationIgnored var running = false
    @ObservationIgnored var hovering = false
    /// Fake pointer in experiments: a real mouse event can't be sent while the screen is locked.
    @ObservationIgnored var pointerOverride: CGPoint?
    /// The pointer's position on screen (bottom-left origin).
    var pointer: CGPoint { pointerOverride ?? NSEvent.mouseLocation }
    @ObservationIgnored var dragging = false
    @ObservationIgnored var grabOffset = CGSize.zero
    // Carrying: mouse trail (for throw velocity), the pick-up point, swing speed and horizontal speed while airborne.
    @ObservationIgnored var dragSamples: [(time: TimeInterval, point: CGPoint)] = []
    @ObservationIgnored var pickedUpAt = CGPoint.zero
    @ObservationIgnored var swingVelocity: Double = 0
    @ObservationIgnored var vx: CGFloat = 0
    /// After being dropped it shakes itself off on landing; if it has learned a place to avoid, it shows that.
    @ObservationIgnored var justDropped = false
    @ObservationIgnored var learnedSpot = false
    /// The pointer is still over it when dropped: until the pointer moves away once this doesn't count as petting (otherwise it can't flee or climb).
    @ObservationIgnored var releasedUnderPointer = false
    /// So that in an experiment the avoidance memory isn't written to the user's.
    @ObservationIgnored var keepsSpotsInMemory = false
    @ObservationIgnored var lastNotification: Int64?
    @ObservationIgnored var lastParticle = Date.distantPast
    @ObservationIgnored var wasSleeping = false

    // Windows and the ground on them
    @ObservationIgnored var windows: [Window] = []
    @ObservationIgnored var ledges: [Ledge] = []
    @ObservationIgnored var walls: [Wall] = []
    @ObservationIgnored var windowsRead = Date.distantPast
    /// Ledges found in apps' windows (last scan per app).
    @ObservationIgnored var appLines: [pid_t: PetLedgeScanner.Result] = [:]
    @ObservationIgnored var scanning = false
    @ObservationIgnored var scanKey = ""
    @ObservationIgnored var scanned = Date.distantPast
    /// Ground derived from windows and the apps' accessibility info; `ledges` = these + the ones seen.
    @ObservationIgnored var baseLedges: [Ledge] = []
    /// Ledges found by looking at the screen (last look).
    @ObservationIgnored var seenLines: [Ledge] = []
    @ObservationIgnored var looking = false
    @ObservationIgnored var lastLook = Date.distantPast
    /// Where the last look was made: if the pet moved away, the ledges are stale.
    @ObservationIgnored var lookOrigin = CGPoint(x: -10_000, y: -10_000)
    /// Will choose where to jump once the look finishes.
    @ObservationIgnored var climbAfterLook = false
    /// The last moment the screen may have changed: scrolling, a click, a window moving.
    @ObservationIgnored var sceneChanged = Date.distantPast
    @ObservationIgnored var eventMonitor: Any?
    @ObservationIgnored var windowSignature = 0
    @ObservationIgnored var visionPermission = false
    @ObservationIgnored var permissionChecked = Date.distantPast

    enum Pose: CaseIterable { case upright, wall, ceiling, hang }

    /// Rotation and mirroring of the drawing. Which way should the drawing face before rotating so that
    /// after rotating its face points in its direction of travel.
    nonisolated static func orientation(_ pose: Pose, wallOnRight: Bool, climbingUp: Bool, facingRight: Bool,
                                        facesRight: Bool, upright: Bool = false) -> (rotation: Double, flipped: Bool) {
        let rotation: Double
        let preRight: Bool
        switch pose {
        case .upright, .hang:
            rotation = 0
            preRight = facingRight
        case .ceiling:
            rotation = 180
            preRight = !facingRight
        case .wall where upright:
            // A biped climbs upright: not rotated, its face looks at the edge.
            rotation = 0
            preRight = wallOnRight
        case .wall:
            // 90° counterclockwise: a right-facing drawing points up, its feet turn right.
            rotation = wallOnRight ? -90 : 90
            preRight = wallOnRight ? climbingUp : !climbingUp
        }
        return (rotation, preRight != facesRight)
    }

    struct Leap {
        let from: CGPoint
        let to: CGPoint
        let start: Date
        let duration: TimeInterval
        let height: CGFloat
        /// On landing it clings to this edge.
        var grab: Wall?
        /// On arrival it enters the notch (its home).
        var home = false
    }

    struct Window {
        let id: Int
        let pid: pid_t
        let rect: CGRect
    }

    /// A horizontal ledge that can be walked on. `owner`: the order of the window it belongs to (those in front can cover it).
    struct Ledge {
        let minX: CGFloat
        let maxX: CGFloat
        let y: CGFloat
        let owner: Int
        /// Found by looking at the screen (border, text box, music bar…): can change when the page scrolls.
        var seen = false
    }

    /// A vertical edge that can be climbed: the sides of a window or the edges of the screen.
    struct Wall {
        /// To find the same edge even if the window moves.
        let key: String
        let x: CGFloat
        /// The wall is to the pet's right (the pet is to the left of the wall).
        let onRight: Bool
        let bottom: CGFloat
        let top: CGFloat
        /// Its top touches the menu bar: from there it moves onto the ceiling.
        let toCeiling: Bool
        let owner: Int
    }

    static let gravity: CGFloat = 2400
    /// Pose transitions: `log stream --level debug --predicate 'category == "pet"'`.
    static let log = Logger(subsystem: AppIdentity.subsystem, category: "pet")
    static let margin: CGFloat = 50

    var settings: AppSettings { AppSettings.shared }
    var scale: CGFloat { definition.scale * settings.petSize }
    var size: CGSize { CGSize(width: baseSize.width * scale, height: baseSize.height * scale) }
    /// The box in which the view places the drawing (before rotation).
    var spriteBox: CGSize { size }
    var canClimb: Bool { settings.petClimbsWindows && definition.canClimbWalls && !crawls }
    /// Can walk upside down on the ceiling (quadrupeds only).
    var canCeiling: Bool { canClimb && definition.kind == .quadruped }
    /// Roams anywhere without gravity (crawlers and gliders): (x, y) is the middle of the body.
    var crawls: Bool { definition.roams }
    /// A drawing seen from above turns to the direction it is heading (spider). Gliders are seen from the side, only mirrored.
    var topDown: Bool { definition.kind == .crawler }
    var floats: Bool { definition.kind == .floater }
    var hops: Bool { definition.kind == .hopper }
    /// Half of the space it takes along the edge while clinging and how far it sticks out from the edge
    /// (width / height for a side-turned quadruped, the reverse for an upright-climbing biped).
    var wallHalf: CGFloat { (definition.climbsUpright ? size.height : size.width) / 2 }
    var wallDepth: CGFloat { definition.climbsUpright ? size.width : size.height }

    // MARK: - On / off

    func setEnabled(_ enabled: Bool) {
        enabled ? start() : stop()
    }

    /// When the bundle folder changes or a pet is selected.
    func reload() {
        PetLibrary.ensureDirectory()
        let report = PetLibrary.loadReport()
        available = BuiltinPets.all + report.packs
        packProblems = report.problems
        definition = available.first { $0.id == settings.petID } ?? BuiltinPets.cat
        baseSize = CGSize(width: definition.size.width / definition.scale, height: definition.size.height / definition.scale)
        crawlTarget = nil
        lift = 0
        hopPhase = 0
        view?.setBobbing(floats ? 3.5 : 0)
        if panel != nil {
            homeTask?.cancel()
            endEvent()
            if atHome { leaveHome() }
            endHiding()
            napping = false
            activity = nil
            // The new pet may not be able to climb; let it start standing.
            if pose != .upright { letGo() }
            if crawls {
                airborne = false
                leap = nil
                walkTarget = nil
            } else if groundBelow(x: x, y: y + 1) < y - 2 {
                // If it is left in the middle of the screen after the spider, let it fall to the ground.
                airborne = true
                vy = 0
            }
            layoutPanel()
            set(.sit, for: 2)
        }
    }

    func start() {
        // If it is re-enabled while hiding, give up vanishing.
        if hiding {
            hideTask?.cancel()
            hideTask = nil
            vanished = false
            return
        }
        guard panel == nil, !PreviewRenderer.isRendering else { return }
        reload()
        loadSpots()
        loadMood()
        needsAdvanced = .now
        primeSenses()
        vanished = true
        let panel = PetPanel.make()
        let view = PetSpriteView()
        view.onFrame = { DesktopPet.shared.tick() }
        view.setVanishedImmediately(true)
        panel.contentView = view
        self.panel = panel
        self.view = view
        view.setBobbing(floats ? 3.5 : 0)
        lastNotification = NotificationMirror.shared.history.first?.id
        let floor = screenFrame
        pose = .upright
        cling = nil
        x = floor.midX + CGFloat.random(in: -200...200)
        y = crawls ? floor.midY + CGFloat.random(in: -150...150) : floor.minY
        layoutPanel()
        panel.orderFrontRegardless()
        set(.sit, for: 2)
        lastTick = .now
        schedule(moving: true)
        watchFullscreen(true)
        seenFullscreen = Self.coveredDisplays()
        updateFullscreenHiding()
        // Let it appear with a spring once the view has been drawn.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            if DesktopPet.shared.panel != nil, !DesktopPet.shared.hiding { DesktopPet.shared.vanished = false }
        }
    }

    /// Gears: while moving, in sync with the display (smooth; the old 30 fps loop
    /// stuttered on 100–120 Hz displays), while still only at the frame rate of the current motion (~4 times/s when sitting, ~3 when sleeping).
    /// A bit more often when the pointer is near: so it notices being hovered over without delay.
    func schedule(moving: Bool) {
        var interval: TimeInterval = 0
        if !moving {
            let fps = definition.animation(for: action).1.fps
            var rate = min(max(fps, 3), 12)
            let mouse = pointer, body = bodyRect
            if hypot(mouse.x - body.midX, mouse.y - body.midY) < 260 { rate = max(rate, 10) }
            interval = 1 / rate
        }
        guard interval != self.interval || (timer == nil && !moving) else { return }
        self.interval = interval
        timer?.invalidate()
        timer = nil
        view?.setFrameUpdates(moving)
        guard !moving else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { DesktopPet.shared.tick() }
        }
        timer?.tolerance = interval * 0.25
    }

    func stop() {
        if panel != nil { saveMood() }
        endEvent()
        endGame(quietly: true)
        endHiding()
        homeTask?.cancel()
        homeTask = nil
        atHome = false
        peeking = false
        napping = false
        activity = nil
        hideTask?.cancel()
        hideTask = nil
        timer?.invalidate()
        timer = nil
        interval = -1
        watchFullscreen(false)
        view?.stopFrameUpdates()
        view = nil
        panel?.orderOut(nil)
        panel = nil
        hiddenForFullscreen = false
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
    }

    // MARK: - Hide

    /// Right click › Hide: a small hop, a sparkle and it disappears; the setting is turned off too.
    func hide() {
        guard let panel, !hiding else { return }
        endEvent()
        endGame(quietly: true)
        endHiding()
        homeTask?.cancel()
        napping = false
        dragging = false
        hovering = false
        walkTarget = nil
        pendingWall = nil
        panel.ignoresMouseEvents = true
        Haptics.tap(.generic)
        toUpright()
        crawlTarget = nil
        if !airborne && !crawls { hopTo(CGPoint(x: x, y: y), height: 24, duration: 0.32) }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(170))
            guard !Task.isCancelled else { return }
            let pet = DesktopPet.shared
            pet.vanished = true
            pet.sparkle()
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            pet.settings.petEnabled = false
            pet.stop()
        }
    }

    /// Items of the right-click menu (asked again every time it opens).
    func menuEntries() -> [PetMenuEntry] {
        var entries: [PetMenuEntry] = [.info(moodLine), .separator]
        if raid != nil {
            entries.append(.action(title: String(localized: "End Raid"), symbol: "stop.circle") { DesktopPet.shared.endRaid() })
        } else if playing {
            entries.append(.action(title: String(localized: "Stop Playing"), symbol: "stop.circle") {
                DesktopPet.shared.endEvent()
                DesktopPet.shared.endGame()
            })
        } else if encounter != nil {
            entries.append(.action(title: String(localized: "End Event"), symbol: "stop.circle") { DesktopPet.shared.endEvent() })
        } else {
            entries.append(.submenu(title: String(localized: "Play"), symbol: "gamecontroller.fill", entries: PetGameKind.allCases.map { kind in
                .action(title: kind.title, symbol: kind.symbol) { DesktopPet.shared.play(kind) }
            }))
            // If events are on (off by default), they are also started from here.
            let events = enabledEvents
            if !events.isEmpty {
                entries.append(.submenu(title: String(localized: "Start an Event"), symbol: "sparkles.rectangle.stack", entries: events.map { kind in
                    .action(title: kind.title, symbol: kind.symbol) { DesktopPet.shared.startEvent(kind) }
                }))
            }
        }
        entries += [
            .separator,
            .action(title: String(localized: "Hide Pet"), symbol: "eye.slash") { DesktopPet.shared.hide() },
            .action(title: String(localized: "Create a New Pet with AI…"), symbol: "sparkles") {
                PetCreator.shared.refreshAgents()
                if PetCreator.shared.installed.isEmpty { PetAICreatorWindow.shared.show() } else { NotchManager.shared.showPetCreator() }
            },
            .separator,
            .action(title: String(localized: "Pet Settings…"), symbol: "gearshape") { DesktopPet.shared.openSettings() },
        ]
        return entries
    }

    /// Right click › Settings: go to the pet section.
    func openSettings() {
        SettingsWindowController.shared.show(page: .pets)
        SettingsRouter.shared.flash("petPicker")
    }

    func sparkle() {
        let now = Date.now
        let colors: [Color] = [.white, .yellow, .pink, .cyan]
        for index in 0..<7 {
            show(Particle(text: index.isMultiple(of: 2) ? "✦" : "•", born: now,
                          dx: CGFloat(index - 3) * 9 + .random(in: -3...3),
                          color: colors[index % colors.count], lifetime: 0.75))
        }
    }

    // MARK: - Full screen

    /// It withdraws so it doesn't roam at the bottom of the screen, over the content, in full-screen content such as video.
    func setFullscreenDisplays(_ displays: Set<CGDirectDisplayID>) {
        fullscreenDisplays = displays
        updateFullscreenHiding()
    }

    func updateFullscreenHiding() {
        guard let panel else { return }
        let body = bodyRect
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: body.midX, y: body.midY)) } ?? NSScreen.main
        let hide = screen.map { fullscreenDisplays.contains($0.displayID) || seenFullscreen.contains($0.displayID) } ?? false
        guard hide != hiddenForFullscreen else { return }
        hiddenForFullscreen = hide
        if hide {
            // In full-screen content toys and events shouldn't stay in the middle either.
            endEvent()
            endGame(quietly: true)
            endHiding()
            // While hidden the loop stops; the processor stays idle.
            timer?.invalidate()
            timer = nil
            interval = -1
            view?.setFrameUpdates(false)
            dragging = false
            panel.ignoresMouseEvents = true
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 0 } completionHandler: {
                MainActor.assumeIsolated {
                    if DesktopPet.shared.hiddenForFullscreen { panel.orderOut(nil) }
                }
            }
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.35; panel.animator().alphaValue = PetPanel.shownAlpha }
            set(.sit, for: 2)
            lastTick = .now
            schedule(moving: true)
        }
    }

    /// The panel is square around the middle of the body: so the rotated drawing and the hearts rising above it both fit.
    func layoutPanel() {
        guard let panel else { return }
        let side = max(size.width, size.height, 60) + Self.margin * 2
        let body = bodyRect
        let frame = NSRect(x: (body.midX - side / 2).rounded(), y: (body.midY - side / 2).rounded(), width: side, height: side)
        // Don't keep the window server busy while standing still.
        if frame != panel.frame { panel.setFrame(frame, display: false) }
    }

    /// The pet's rectangle on screen (according to its pose; also for mouse interaction).
    var bodyRect: CGRect {
        let width = size.width, height = size.height, foot = definition.footInset * scale
        if crawls {
            // A centered square because it can turn in any direction.
            let side = max(width, height) * 0.85
            return CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
        }
        switch pose {
        case .upright:
            return CGRect(x: x - width / 2, y: y - foot, width: width, height: height)
        case .ceiling:
            return CGRect(x: x - width / 2, y: y - height + foot, width: width, height: height)
        case .hang:
            return CGRect(x: x - width / 2, y: y - height, width: width, height: height)
        case .wall:
            let onRight = cling?.onRight ?? true
            if definition.climbsUpright {
                return CGRect(x: onRight ? x - width : x, y: y - height / 2, width: width, height: height)
            }
            return CGRect(x: onRight ? x - height + foot : x - foot, y: y - width / 2, width: height, height: width)
        }
    }

    /// Read once per frame (at the start of `tick`); ground calculations call it often.
    var screenFrame: CGRect {
        floorFrame.isEmpty ? currentScreenFrame() : floorFrame
    }

    func currentScreenFrame() -> CGRect {
        let body = bodyRect
        let center = CGPoint(x: body.midX, y: body.midY)
        return (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    }

    // MARK: - Loop

    func tick() {
        let now = Date.now
        let dt = min(now.timeIntervalSince(lastTick), 0.1)
        lastTick = now
        floorFrame = currentScreenFrame()
        refreshWindows(now)
        lookIfNeeded(now)
        updateMouse()
        react(now)
        feel(now)
        sense(now)

        if atHome {
            // In its home: doesn't walk or fall; only sticks its head out now and then.
            let lively = homeStep(now)
            if atHome {
                layoutPanel()
                let springing = render(now, dt)
                schedule(moving: lively || hovering || springing)
                return
            }
        }

        if dragging {
            // The trail is kept when the mouse stops too: so the velocity comes out zero on release.
            follow(pointer)
            setAction(.dragged)
        } else if let leap {
            advance(leap, now)
        } else if crawls {
            crawlStep(dt, now)
        } else if airborne {
            fallStep(dt)
        } else {
            switch pose {
            case .upright:
                followGround()
                think(now)
                walk(dt)
            case .wall: climbStep(dt, now)
            case .ceiling: ceilingStep(dt, now)
            case .hang: hangStep(now)
            }
        }

        if pose == .upright && !crawls {
            x = min(max(x, screenFrame.minX + size.width / 2), screenFrame.maxX - size.width / 2)
        }
        updateSwing(dt, now)
        toyStep(dt, now)
        tagStep(now)
        raidStep(dt, now)
        encounterStep(dt, now)
        layoutPanel()
        let lively = render(now, dt)
        let moving = dragging || leap != nil || airborne || walkTarget != nil || crawlTarget != nil || hovering
            || pose == .wall || swing != 0 || lively || toyActive || raid != nil || encounter?.needsFrames == true || tag != nil
        schedule(moving: moving)
    }

    /// Chooses the frame, advances the motion layer and writes to the view. Returns true if a spring or turn is ongoing
    /// (so the loop stays in sync with the display).
    @discardableResult
    func render(_ now: Date, _ dt: TimeInterval) -> Bool {
        let (resolved, animation) = definition.animation(for: action)
        let image: CGImage
        if resolved == .jump, let leap, animation.frames.count >= 3 {
            // Jump frames depend on the jump phase (crouch, launch, peak, descend); doesn't restart in the air.
            let progress = min(max(now.timeIntervalSince(leap.start) / leap.duration, 0), 0.999)
            image = animation.frames[Int(progress * Double(animation.frames.count))]
        } else if hops, hopPhase > 0, [.walk, .run].contains(resolved) {
            // Hopping pet: frames depend on the hop phase.
            image = animation.frame(atCycle: Double(min(hopPhase, 0.999)))
        } else if isStriding, [.walk, .run, .climb].contains(resolved), animation.frames.count > 1 {
            image = animation.frame(atCycle: Double(travelled / cycleLength(resolved, animation)))
        } else {
            image = animation.frame(at: now.timeIntervalSince(actionStart))
        }
        if image !== frame { frame = image }
        var (rotation, flipped) = Self.orientation(pose, wallOnRight: cling?.onRight ?? true, climbingUp: climbingUp,
                                                   facingRight: facingRight, facesRight: definition.facesRight,
                                                   upright: definition.climbsUpright)
        if topDown {
            // The drawing is seen from above and faces right; it turns to its direction of travel (positive angle is clockwise).
            rotation = -Double(heading) * 180 / .pi
            flipped = !definition.facesRight
        }
        let lively = animate(dt, flipped: flipped, turning: pose == .upright && !topDown && !dragging)

        var look = PetLook()
        look.image = image
        look.imageSize = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        look.box = size
        look.foot = definition.footInset * scale
        look.rotation = rotation
        look.flip = flip
        look.swing = swing
        look.squash = squash
        look.lean = lean
        look.lift = lift
        look.thrust = attackThrust * (definition.facesRight ? 1 : -1)
        if pose == .upright, !crawls, !dragging, !atHome {
            // The shadow stays on the ground: when jumping it separates from the pet and fades as it rises.
            let drop = max(y - groundBelow(x: x, y: y + 1), 0)
            look.shadowDrop = drop
            look.shadow = drop < 46 ? 1 - drop / 46 : 0
        }
        // Pixel art that is scaled up stays sharp; fine drawings that are scaled down or drawn 1:1 are smoothed.
        look.sharp = scale * (panel?.backingScaleFactor ?? 2) >= 1.5
        view?.apply(look)

        if particles.contains(where: { now.timeIntervalSince($0.born) > $0.lifetime }) {
            particles.removeAll { now.timeIntervalSince($0.born) > $0.lifetime }
        }
        return lively
    }

    /// Is it moving by its own steps (walking, running, climbing, crawling).
    var isStriding: Bool {
        !dragging && leap == nil && !airborne && (walkTarget != nil || crawlTarget != nil || pose == .wall)
    }

    /// Distance covered in one walk cycle: at normal speed the frames play at their own pace.
    func cycleLength(_ action: PetAction, _ animation: PetAnimation) -> CGFloat {
        let nominal: CGFloat = switch action {
        case .run: definition.runSpeed
        case .climb: definition.walkSpeed * (definition.climbsUpright ? 1.3 : 1.6)
        default: definition.walkSpeed
        }
        return max(nominal * settings.petSize * CGFloat(animation.duration), 4)
    }

    /// Spring, lean and turn. Returns true if there is still movement.
    func animate(_ dt: TimeInterval, flipped: Bool, turning: Bool) -> Bool {
        // Spring: stretches slightly with vertical speed in the air, returns to zero on the ground. In small steps (to stay stable).
        var stretch: CGFloat = 0
        if !dragging, !crawls, pose == .upright {
            if let leap {
                let t = CGFloat(min(max(Date.now.timeIntervalSince(leap.start) / leap.duration, 0), 1))
                let rise = (leap.to.y - leap.from.y + leap.height * 4 * (1 - 2 * t)) / CGFloat(leap.duration)
                stretch = min(abs(rise) / 5200, 0.1)
            } else if airborne {
                stretch = min(abs(vy) / 5200, 0.12)
            }
        }
        var remaining = min(dt, 0.1)
        while remaining > 0 {
            let step = CGFloat(min(remaining, 1.0 / 120))
            squashVelocity += ((stretch - squash) * 300 - squashVelocity * 20) * step
            squash = min(max(squash + squashVelocity * step, -0.32), 0.22)
            remaining -= 1.0 / 120
        }
        let springing = abs(squash - stretch) > 0.004 || abs(squashVelocity) > 0.03
        if !springing { squash = stretch; squashVelocity = 0 }

        // Leans forward while running.
        var forward = 0.0
        if (raid?.attackStart ?? encounter?.attackStart) != nil, pose == .upright, !topDown {
            forward = 11
        } else if pose == .upright, !crawls, !dragging {
            if leap != nil, definition.flies { forward = 6 } else if walkTarget != nil, leap == nil, !airborne {
                let top = max(definition.runSpeed * settings.petSize, 1)
                forward = running ? 7 * Double(min(speed / top, 1)) : 1.5
            }
        }
        lean += (forward - lean) * min(1, dt * 10)
        if abs(lean - forward) < 0.05 { lean = forward }

        // When changing direction the drawing doesn't flip instantly; it turns by passing through the middle.
        let target: CGFloat = flipped ? -1 : 1
        if turning, flip != target {
            let step = CGFloat(dt) * 13
            flip = target > flip ? min(flip + step, target) : max(flip - step, target)
        } else {
            flip = target
        }
        return springing || lean != forward || flip != target
    }

    // MARK: - Mouse

    func updateMouse() {
        guard let panel, !hiding else { return }
        if atHome, !peeking {
            // Don't catch clicks while invisible in the notch.
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            hovering = false
            return
        }
        let mouse = pointer
        let over = bodyRect.insetBy(dx: -4, dy: -4).contains(mouse)
        // Catch the mouse only while over the pet; the rest passes to the windows below.
        if panel.ignoresMouseEvents == over && !dragging { panel.ignoresMouseEvents = !over }
        if !over { releasedUnderPointer = false }
        let petted = over && !releasedUnderPointer && !dragging
        if petted != hovering {
            hovering = petted
            if petted && !airborne && leap == nil && pose == .upright { busyUntil = .now }
        }
    }

    func tapped() {
        guard !dragging, !hiding else { return }
        Haptics.tap(.generic)
        homeTask?.cancel()
        if atHome {
            // Clicked while peeking: comes out of its home.
            emit("♥", count: 2, color: .pink)
            leaveHome()
            return
        }
        if hiddenBehind {
            // Found in its hiding place: delighted, it comes out.
            emit("♥", count: 3, color: .pink)
            PetBrain.played(&needs, amount: 0.15)
            endHiding()
            walkTarget = nil
            activity = nil
            hopTo(CGPoint(x: x, y: y), height: 36, duration: 0.45)
            return
        }
        endHiding()
        wake()
        activity = nil
        // Clicking while it's clinging makes it let go and fall.
        if pose != .upright {
            emit("!", count: 1, color: .yellow)
            letGo()
            return
        }
        if floats {
            // A gliding pet doesn't flee: it springs with joy, sometimes does its show.
            if definition.has(.trick), Bool.random() {
                performTrick()
            } else {
                emit("♥", count: 3, color: .pink)
                squashVelocity += 2.2
                crawlTarget = nil
                set(.love, for: 1.2)
            }
            return
        }
        if crawls {
            emit("!", count: 1, color: .yellow)
            scurry(from: pointer)
            return
        }
        // A pet with a special move sometimes shows it instead of jumping.
        if definition.has(.trick), !airborne, leap == nil, Bool.random() {
            performTrick()
            return
        }
        emit("♥", count: 3, color: .pink)
        if definition.flies {
            hopTo(CGPoint(x: x + CGFloat.random(in: -60...60), y: y), height: 50, duration: 0.6)
        } else {
            hopTo(CGPoint(x: x, y: y), height: 46, duration: 0.5)
        }
    }

    /// So the notch doesn't open while carrying this pet.
    var isCarried: Bool { dragging }

    /// `translation`: how far the pointer has moved since the start of the drag (SwiftUI: y down).
    func dragChanged(translation: CGSize) {
        guard !hiding else { return }
        let mouse = pointer
        if !dragging {
            homeTask?.cancel()
            if atHome { leaveHome() }
            endHiding()
            wake()
            activity = nil
            if vanished { vanished = false }
            // The point it holds is the one under the pointer when the mouse was pressed, not when the drag was noticed.
            let pressed = CGPoint(x: mouse.x - translation.width, y: mouse.y + translation.height)
            let body = bodyRect
            pickedUpAt = CGPoint(x: body.midX, y: body.midY)
            toUpright()
            dragging = true
            leap = nil
            airborne = false
            vx = 0
            vy = 0
            walkTarget = nil
            pendingWall = nil
            crawlTarget = nil
            standingUpUntil = nil
            dragSamples = []
            grabOffset = crawls ? CGSize(width: pressed.x - x, height: pressed.y - y)
                : CGSize(width: pressed.x - x, height: min(pressed.y - y, size.height * 0.8))
            setAction(.dragged)
            emit("!", count: 1, color: .yellow)
        }
        // On every mouse event: stick to the pointer without waiting for 30 fps.
        follow(mouse)
        layoutPanel()
    }

    func follow(_ mouse: CGPoint) {
        x = mouse.x - grabOffset.width
        y = mouse.y - grabOffset.height
        let now = ProcessInfo.processInfo.systemUptime
        dragSamples.append((now, mouse))
        dragSamples.removeAll { now - $0.time > 0.12 }
    }

    /// Mouse speed over the last ~0.1 seconds (points/s).
    var dragVelocity: CGVector {
        guard let first = dragSamples.first, let last = dragSamples.last, last.time - first.time > 0.015 else { return .zero }
        let dt = CGFloat(last.time - first.time)
        return CGVector(dx: (last.point.x - first.point.x) / dt, dy: (last.point.y - first.point.y) / dt)
    }

    /// While held it dangles opposite to its direction of travel, its feet swing when still; on release it springs back.
    func updateSwing(_ dt: TimeInterval, _ now: Date) {
        var target = 0.0
        if dragging {
            target = min(max(Double(dragVelocity.dx) * 0.035, -40), 40)
                + sin(now.timeIntervalSinceReferenceDate * 9) * 4
        }
        guard dragging || swing != 0 || swingVelocity != 0 else { return }
        swingVelocity += ((target - swing) * 120 - swingVelocity * 11) * dt
        var next = swing + swingVelocity * dt
        if !dragging, abs(next) < 0.3, abs(swingVelocity) < 2 {
            next = 0
            swingVelocity = 0
        }
        if next != swing { swing = next }
    }

    func dragEnded() {
        guard dragging else { return }
        dragging = false
        releasedUnderPointer = true
        // Catch up to the last mouse event: so on release it is exactly under the pointer.
        follow(pointer)
        if pose == .upright && !crawls { x = min(max(x, screenFrame.minX + size.width / 2), screenFrame.maxX - size.width / 2) }
        var velocity = dragVelocity
        let speed = hypot(velocity.dx, velocity.dy)
        if speed > 2200 { velocity = CGVector(dx: velocity.dx / speed * 2200, dy: velocity.dy / speed * 2200) }
        dragSamples = []
        let body = bodyRect
        let drop = CGPoint(x: body.midX, y: body.midY)
        learnedSpot = learn(from: pickedUpAt, to: drop)
        justDropped = true
        let notch = notchRect(near: drop)
        if crawls {
            settleDrop()
            if let notch, notch.insetBy(dx: -8, dy: -8).intersects(body) {
                // If set down on the notch, it runs away downward.
                emit("!", count: 1, color: .yellow)
                scurry(from: CGPoint(x: notch.midX, y: notch.maxY + 40))
            } else if speed > 320 {
                // Thrown: runs in that direction.
                heading = atan2(velocity.dy, velocity.dx)
                crawlTarget = clamped(CGPoint(x: x + velocity.dx * 0.3, y: y + velocity.dy * 0.3), to: crawlArea(around: drop))
                running = true
                pauseUntil = .distantPast
                busyUntil = .now
            } else {
                // Stays where it was dropped, and after a brief startle carries on.
                set(.scared, for: 0.5)
            }
            return
        }
        let frame = screenFrame
        let half = size.width / 2
        if let notch, notch.insetBy(dx: -6, dy: -6).intersects(body) {
            // Dropped on the notch: the notch flings it sideways.
            emit("!", count: 1, color: .yellow)
            y = min(y, frame.maxY - size.height)
            vx = (drop.x < notch.midX ? -1 : 1) * 520
            vy = 300
            airborne = true
            setAction(.fall)
            return
        }
        if body.maxY > frame.maxY + 2 {
            // Dropped on the menu bar: one that can climb clings to the ceiling, the others fall from beneath it.
            if canCeiling, speed < 600 {
                settleDrop()
                hangFromCeiling(at: x, notch: notch)
                return
            }
            y = frame.maxY - size.height
        }
        if y < frame.minY - 2 {
            // Climbs up onto the Dock (or the bottom of the screen).
            hopTo(CGPoint(x: x, y: frame.minY), height: 16 + (frame.minY - y) * 0.3, duration: 0.35)
            return
        }
        if speed < 260, let wall = wallBeside(body) {
            // Dropped right next to an edge: clings to it.
            settleDrop()
            startClimbing(wall, up: Bool.random(), center: min(max(drop.y, wall.bottom + wallHalf + 4), wall.top - wallHalf - 4))
            return
        }
        // If thrown it flies at that speed; if it hits an edge it clings, on landing it shakes itself off.
        vx = velocity.dx
        vy = definition.flies ? max(velocity.dy, -400) : velocity.dy
        airborne = true
        setAction(definition.flies ? .fly : .fall)
    }

    /// Carrying finished: if it has learned a place to avoid, shows it with a small marker.
    func settleDrop() {
        justDropped = false
        if learnedSpot { emit("✓", count: 1, color: .green) }
        learnedSpot = false
    }

    /// The climbable edge right next to where it was dropped.
    func wallBeside(_ body: CGRect) -> Wall? {
        guard canClimb else { return nil }
        let half = size.width / 2
        return walls.filter { wall in
            let gap = wall.onRight ? wall.x - body.maxX : body.minX - wall.x
            return gap > -half && gap < 14 && body.midY - wallHalf > wall.bottom + 2 && body.midY + wallHalf < wall.top - 2
                && wallVisible(wall, at: body.midY)
        }
        .min { abs($0.x - body.midX) < abs($1.x - body.midX) }
    }

    /// The rectangle of the notch on screen (small when closed, large when open).
    func notchRect(near point: CGPoint) -> CGRect? {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main,
              let controller = NotchManager.shared.controllers[screen.displayID], !controller.isSuppressed else { return nil }
        let model = controller.viewModel
        if model.isOpen { return model.shapeRect(for: model.geometry.openSize) }
        guard !model.isIdleHidden else { return nil }
        return model.shapeRect(for: model.closedSize)
    }

    /// In the air: gravity, horizontal speed if thrown. If it hits an edge it clings, bounces off the side of the screen.
    func fallStep(_ dt: TimeInterval) {
        let step = CGFloat(dt)
        let previous = CGPoint(x: x, y: y)
        if definition.flies {
            // Glides by flapping its wings.
            vy = max(vy - Self.gravity * 0.35 * step, -190)
            vx *= CGFloat(pow(0.3, dt))
        } else {
            vy -= Self.gravity * step
            vx *= CGFloat(pow(0.75, dt))
        }
        if abs(vx) < 4 { vx = 0 }
        x += vx * step
        y += vy * step
        if abs(vx) > 220, catchWall(from: previous) { return }
        let frame = screenFrame
        let half = size.width / 2
        if x < frame.minX + half { x = frame.minX + half; vx = abs(vx) * 0.35 }
        if x > frame.maxX - half { x = frame.maxX - half; vx = -abs(vx) * 0.35 }
        if y + size.height > frame.maxY, vy > 0 { y = frame.maxY - size.height; vy = 0 }
        let ground = groundBelow(x: x, y: previous.y + 1)
        if y <= ground {
            let impact = -vy
            y = ground
            airborne = false
            vy = 0
            vx = 0
            land(impact: impact)
        } else {
            setAction(definition.flies ? .fly : .fall)
        }
    }

    /// Thrown and hit an edge: clings and climbs.
    func catchWall(from previous: CGPoint) -> Bool {
        guard canClimb else { return false }
        let half = size.width / 2
        let center = y + size.height / 2 - definition.footInset * scale
        for wall in walls {
            let crossed = wall.onRight
                ? vx > 0 && previous.x + half <= wall.x && x + half >= wall.x
                : vx < 0 && previous.x - half >= wall.x && x - half <= wall.x
            guard crossed, center - wallHalf > wall.bottom + 2, center + wallHalf < wall.top - 2, wallVisible(wall, at: center) else { continue }
            vx = 0
            vy = 0
            airborne = false
            settleDrop()
            emit("!", count: 1, color: .yellow)
            startClimbing(wall, up: true, center: center)
            return true
        }
        return false
    }

    // MARK: - Avoidance memory

    /// Where the user picked the pet up and carried it away. The more often it is lifted from the same place,
    /// the bigger the area gets and the longer it is remembered: once 15 min, twice 2 h, three times 1 day, more 1 week.
    struct AvoidSpot: Codable, Equatable {
        var x: Double
        var y: Double
        var count: Int
        var last: Date

        var radius: CGFloat { 110 + 45 * CGFloat(min(count, 4) - 1) }

        var lifetime: TimeInterval {
            switch count {
            case ...1: 15 * 60
            case 2: 2 * 3600
            case 3: 24 * 3600
            default: 7 * 24 * 3600
            }
        }

        func isActive(at now: Date) -> Bool { now.timeIntervalSince(last) < lifetime }

        func contains(_ point: CGPoint) -> Bool { hypot(point.x - x, point.y - y) < radius }
    }

    static let spotsKey = "petAvoidSpots"

    func loadSpots() {
        guard !keepsSpotsInMemory else { return }
        guard let data = UserDefaults.standard.data(forKey: Self.spotsKey),
              let spots = try? JSONDecoder().decode([AvoidSpot].self, from: data) else { return }
        let now = Date.now
        avoidSpots = spots.filter { $0.isActive(at: now) }
    }

    func saveSpots() {
        guard !keepsSpotsInMemory else { return }
        if avoidSpots.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.spotsKey)
        } else if let data = try? JSONEncoder().encode(avoidSpots) {
            UserDefaults.standard.set(data, forKey: Self.spotsKey)
        }
    }

    /// `--pet-settings-shot`: a sample spot in memory (not saved) so that the "Forget Spots" button shows.
    func addSampleSpotForScreenshot() {
        guard avoidSpots.isEmpty else { return }
        keepsSpotsInMemory = true
        avoidSpots = [AvoidSpot(x: 0, y: 0, count: 2, last: .now)]
    }

    /// Settings › Forget.
    func forgetSpots() {
        avoidSpots = []
        saveSpots()
        favoriteSpots = []
        saveFavorites()
    }

    /// Carrying finished: remember where it was picked up. If it was put back at a remembered place the user
    /// wants it there; that place is forgotten. True if it learned something new (a second time from the same place).
    func learn(from start: CGPoint, to end: CGPoint) -> Bool {
        guard settings.petAvoidsSpots else { return false }
        let now = Date.now
        var spots = avoidSpots.filter { $0.isActive(at: now) }
        defer {
            if spots != avoidSpots {
                avoidSpots = spots
                saveSpots()
            }
        }
        if let index = spots.firstIndex(where: { $0.contains(end) }) {
            Self.log.debug("put back at a remembered place, forgetting it")
            spots.remove(at: index)
            return false
        }
        // A small nudge doesn't mean "go away from here".
        guard hypot(end.x - start.x, end.y - start.y) > 90 else { return false }
        forgetFavorite(near: start)
        if let index = spots.firstIndex(where: { $0.contains(start) }) {
            spots[index].count += 1
            spots[index].last = now
            // The center drifts toward where the user was really bothered.
            spots[index].x += (start.x - spots[index].x) * 0.3
            spots[index].y += (start.y - spots[index].y) * 0.3
            Self.log.debug("place to avoid: time \(spots[index].count), radius \(Int(spots[index].radius))")
            return true
        }
        spots.append(AvoidSpot(x: start.x, y: start.y, count: 1, last: now))
        if spots.count > 16 { spots.removeFirst(spots.count - 16) }
        return false
    }

    /// Is this point (middle of the body) at a place where the user lifted the pet.
    func avoided(_ point: CGPoint) -> Bool {
        guard settings.petAvoidsSpots, !avoidSpots.isEmpty else { return false }
        let now = Date.now
        return avoidSpots.contains { $0.isActive(at: now) && $0.contains(point) }
    }

    /// A choice that doesn't fall on avoided places (the last one if none is found in a few tries).
    func pick<T>(_ make: () -> T, avoiding point: (T) -> CGPoint) -> T {
        var choice = make()
        var tries = 0
        while tries < 10, avoided(point(choice)) {
            choice = make()
            tries += 1
        }
        return choice
    }

    /// Middle of its body while standing.
    var standingCenter: CGPoint { CGPoint(x: x, y: y + size.height / 2) }

    // MARK: - Events

    func react(_ now: Date) {
        let newest = NotificationMirror.shared.history.first?.id
        if newest != lastNotification {
            lastNotification = newest
            guard newest != nil, panel != nil, !hiding, !hiddenForFullscreen else { return }
            fire(.notification)
        }
    }

    // MARK: - Behavior

    /// So it doesn't sleep in an experiment even when the user is absent.
    @ObservationIgnored var ignoresIdle = false

    var isUserIdle: Bool {
        if ignoresIdle { return false }
        guard Date.now.timeIntervalSince(idleChecked) > 1 else { return userIdle }
        idleChecked = .now
        let anyInput = CGEventType(rawValue: ~0)!
        userIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) > 150
            || NotchManager.shared.isScreenLocked
        return userIdle
    }

    func think(_ now: Date) {
        // While being petted: turn to the pointer, hearts appear. (In tag, the pointer touching it is being tagged, not petting.)
        if hovering, tag == nil {
            walkTarget = nil
            pendingWall = nil
            face(pointer.x > x)
            setAction(.love)
            if now.timeIntervalSince(lastParticle) > 0.55 { emit("♥", count: 1, color: .pink) }
            beingPetted(now)
            return
        }
        if pettedAt != nil { pettingEnded() }
        if isUserIdle {
            walkTarget = nil
            pendingWall = nil
            napping = false
            if action != .sleep && action != .lie { set(.lie, for: 3) }
            if action == .lie && now >= busyUntil { setAction(.sleep) }
            if action == .sleep && now.timeIntervalSince(lastParticle) > 2.6 { emit(["z", "z", "Z"].randomElement()!, count: 1, color: .white) }
            if !wasSleeping { awaySince = now }
            wasSleeping = true
            return
        }
        if wasSleeping {
            wasSleeping = false
            activity = nil
            set(definition.has(.stretch) ? .stretch : .sit, for: 1.6)
            // If it was gone for a long time, greets.
            if let awaySince, now.timeIntervalSince(awaySince) > 240 { greet() }
            awaySince = nil
            return
        }
        if raidThink(now) { return }
        if encounterThink(now) { return }
        if tagThink(now) { return }
        if playStep(now) { return }
        if hideStep(now) { return }
        if napStep(now) {
            walkTarget = nil
            pendingWall = nil
            return
        }
        if settings.petChasesCursor {
            let mouse = pointer
            if abs(mouse.x - x) > 70, mouse.y < y + 260, mouse.y > y - 40 {
                walkTarget = mouse.x
                arrival = .sit
                pendingWall = nil
                running = abs(mouse.x - x) > 220
                return
            }
        }
        // If it is sitting at a place where the user lifted it, it gets up and leaves.
        if walkTarget == nil, now.timeIntervalSince(actionStart) > 1.2, avoided(standingCenter) {
            leaveSpot()
            return
        }
        guard now >= busyUntil, walkTarget == nil else { return }
        decide(now)
    }

    /// While being petted: the need for attention decreases; if it lasts long enough, that spot becomes a place it likes.
    func beingPetted(_ now: Date) {
        let elapsed = pettedAt.map { min(now.timeIntervalSince($0), 0.5) } ?? 0
        pettedAt = now
        pettedFor += elapsed
        PetBrain.petted(&needs, seconds: elapsed)
        napping = false
    }

    func wander() {
        arrival = .sit
        let area = groundSpan()
        let span = area.upperBound - area.lowerBound
        guard span > 40 else { set(.sit, for: 3); return }
        let center = { (target: CGFloat) in CGPoint(x: target, y: self.y + self.size.height / 2) }
        var target = pick({ CGFloat.random(in: area) }, avoiding: center)
        if abs(target - x) < 40 {
            let far = x < (area.lowerBound + area.upperBound) / 2 ? area.upperBound : area.lowerBound
            if !avoided(center(far)) { target = far }
        }
        walkTarget = target
        pendingWall = nil
        running = Int.random(in: 0..<6) == 0
    }

    /// Leaves the avoided place: walks to the nearest exit on the surface it stands on; otherwise jumps elsewhere or drops down.
    func leaveSpot() {
        arrival = .sit
        napping = false
        let area = groundSpan()
        let half = size.height / 2
        let exits = stride(from: area.lowerBound, through: area.upperBound, by: 10)
            .filter { !avoided(CGPoint(x: $0, y: y + half)) }
        if let exit = exits.min(by: { abs($0 - x) < abs($1 - x) }) {
            // Don't stop at the boundary: go a bit further.
            let further = min(max(exit + (exit > x ? 1 : -1) * .random(in: 30...160), area.lowerBound), area.upperBound)
            walkTarget = avoided(CGPoint(x: further, y: y + half)) ? exit : further
            pendingWall = nil
            // If far away, runs off.
            running = abs((walkTarget ?? x) - x) > 70
            Self.log.debug("walking out of the avoided place")
            return
        }
        if climb() { return }
        if y > screenFrame.minY + 1 {
            // The whole ledge is in an avoided place: jump down.
            let right = x >= (area.lowerBound + area.upperBound) / 2
            let landX = (right ? area.upperBound : area.lowerBound) + (right ? 30 : -30)
            hopTo(CGPoint(x: landX, y: groundBelow(x: landX, y: y - 2)), height: 30, duration: 0.55)
        } else {
            set(.sit, for: 3)
        }
    }

    func walk(_ dt: TimeInterval) {
        guard let target = walkTarget else {
            speed = 0
            if lift != 0 || hopPhase != 0 { lift = 0; hopPhase = 0 }
            return
        }
        let right = target > x
        if let until = standingUpUntil {
            if Date.now < until { return }
            standingUpUntil = nil
        } else if [.sit, .lie, .sleep, .groom, .love].contains(action), definition.has(.idle) {
            face(right)
            setAction(action == .sit || action == .groom || action == .love ? .idle : .sit)
            standingUpUntil = .now.addingTimeInterval(action == .idle ? 0.35 : 0.5)
            return
        }
        // Starts by accelerating, slows down when approaching the target; doesn't slide at constant speed.
        let top = (running ? definition.runSpeed : definition.walkSpeed) * settings.petSize
        let braking = sqrt(2 * top * 5 * abs(target - x)) + top * 0.3
        speed = min(speed + top * 7 * CGFloat(dt), top, braking)
        var step = speed * CGFloat(dt)
        face(right)
        if hops {
            // Like a rabbit: advances by hopping, touching the ground for a brief moment at the end of each hop.
            if Date.now < pauseUntil {
                setAction(.idle)
                lift = 0
                return
            }
            let length = size.width * (running ? 1.25 : 0.85)
            step *= 1.45
            hopPhase += step / max(length, 8)
            if hopPhase >= 1 {
                hopPhase = 0
                lift = 0
                squashVelocity -= running ? 0.7 : 1.0
                pauseUntil = .now.addingTimeInterval(running ? 0.04 : .random(in: 0.09...0.16))
            } else {
                lift = size.height * (running ? 0.34 : 0.28) * 4 * hopPhase * (1 - hopPhase)
            }
        }
        setAction(running ? .run : .walk)
        if abs(target - x) <= max(step, 0.5) {
            x = target
            walkTarget = nil
            speed = 0
            lift = 0
            hopPhase = 0
            if let wall = pendingWall {
                pendingWall = nil
                grab(wall)
            } else {
                arrived()
            }
            return
        }
        let next = x + (right ? step : -step)
        if groundBelow(x: next, y: y + 1) < y - 2 {
            walkTarget = nil
            pendingWall = nil
            speed = 0
            lift = 0
            hopPhase = 0
            atEdge(goingRight: right, next: next)
            return
        }
        x = next
        travelled += step
    }

    /// Reached the edge of the window it walks on: turns back, jumps down, climbs down the edge or hangs from the corner.
    func atEdge(goingRight right: Bool, next: CGFloat) {
        let corner = canClimb && !avoided(CGPoint(x: x, y: y))
            ? walls.first { $0.owner < windows.count && $0.onRight != right && abs($0.top - y) < 3 && abs($0.x - x) < size.width }
            : nil
        var choices = ["jump", "turn"]
        if corner != nil { choices += ["down", "down", "hang"] }
        switch choices.randomElement()! {
        case "down":
            startClimbing(corner!, up: false, center: y - wallHalf - 2)
        case "hang":
            startHanging(corner!)
        case "jump":
            let landX = next + (right ? 30 : -30)
            hopTo(CGPoint(x: landX, y: groundBelow(x: landX, y: y - 2)), height: 30, duration: 0.55)
        default:
            set(.sit, for: 2)
        }
    }

    /// Jump (or fly) onto a window or an app's ledge; also to a window beside or below.
    @discardableResult
    func climb() -> Bool {
        guard settings.petClimbsWindows else { return false }
        freshenSurfaces()
        let reachX: CGFloat = definition.flies ? 900 : 420
        let reachUp: CGFloat = definition.flies ? 900 : 480
        let reachDown: CGFloat = definition.flies ? 900 : 520
        var candidates: [CGPoint] = []
        for ledge in ledges {
            let rise = ledge.y - y
            guard rise < reachUp, -rise < reachDown else { continue }
            // Not the ledge it stands on; if it's at the same height it must be another window.
            if abs(rise) < 24, ledge.minX - 10 <= x, x <= ledge.maxX + 10 { continue }
            let low = max(ledge.minX + 20, x - reachX)
            let high = min(ledge.maxX - 20, x + reachX)
            guard low <= high else { continue }
            for _ in 0..<3 {
                let px = CGFloat.random(in: low...high)
                guard isVisible(x: px, ledge: ledge), !avoided(CGPoint(x: px, y: ledge.y + size.height / 2)) else { continue }
                candidates.append(CGPoint(x: px, y: ledge.y))
            }
        }
        guard let target = candidates.randomElement() else { return false }
        let up = target.y >= y
        Self.log.debug("jumping y=\(Int(self.y)) → \(Int(target.y)) (\(self.ledges.count) ledges)")
        hopTo(target, height: max(target.y - y, 0) + (up ? 70 : 40), duration: definition.flies ? 1.1 : (up ? 0.75 : 0.6))
        return true
    }

    func hopTo(_ target: CGPoint, height: CGFloat, duration: TimeInterval, grab: Wall? = nil, home: Bool = false) {
        walkTarget = nil
        pendingWall = nil
        if target.x != x { face(target.x > x) }
        leap = Leap(from: CGPoint(x: x, y: y), to: target, start: .now, duration: duration, height: height, grab: grab, home: home)
        setAction(definition.flies ? .fly : .jump)
        if !definition.flies, pose == .upright {
            // Crouches before launching; the spring stretches it in the air.
            squash = -0.13
            squashVelocity = 0
        }
    }

    func advance(_ leap: Leap, _ now: Date) {
        let t = min(now.timeIntervalSince(leap.start) / leap.duration, 1)
        let eased = CGFloat(t)
        x = leap.from.x + (leap.to.x - leap.from.x) * eased
        y = leap.from.y + (leap.to.y - leap.from.y) * eased + leap.height * 4 * eased * (1 - eased)
        if t >= 1 {
            self.leap = nil
            x = leap.to.x
            y = leap.to.y
            if leap.home {
                enterHome()
                return
            }
            if let wall = leap.grab {
                startClimbing(wall, up: true, center: y + wallHalf)
                return
            }
            // If the target window vanished in the meantime, fall.
            if groundBelow(x: x, y: y + 2) < y - 2 { airborne = true; vy = 0; vx = 0 } else { land(impact: leap.height * 9) }
        }
    }

    func land(impact: CGFloat = 0) {
        speed = 0
        if !definition.flies || impact > 900 {
            // Squashes on landing and recovers with a spring; on a hard landing dust rises from under its feet.
            squashVelocity -= min(1.1 + impact / 650, 3.6)
            if impact > 520 { view?.puff(strength: min(impact / 1500, 1)) }
        }
        if impact > 1300 {
            // Fell from a height: stars around its head.
            emit("✦", count: 2, color: .yellow)
        }
        if justDropped {
            // After being carried: lands, shakes itself off, stays where it was dropped for a while.
            settleDrop()
            set(definition.has(.groom) ? .groom : .sit, for: .random(in: 2.5...4.5))
            return
        }
        if activity == .visit {
            // Landed on the user's window: turns to it and sits next to it.
            lookAtPointerIfNear()
            PetBrain.petted(&needs, seconds: 0.4)
            set(.sit, for: .random(in: 7...14))
            return
        }
        set(definition.has(.land) ? .land : .sit, for: definition.has(.land) ? 0.25 : 1.2)
    }

    /// If the window beneath it moved, go along with it; if it closed, fall.
    func followGround() {
        let ground = groundBelow(x: x, y: y + 24)
        if ground > y + 0.5 {
            y = ground
        } else if ground < y - 2 {
            airborne = true
            vy = 0
            walkTarget = nil
            pendingWall = nil
        }
    }

    /// Direction of travel (on screen). The mirroring of the drawing is computed in `render` based on the pose.
    func face(_ right: Bool) {
        facingRight = right
    }

    /// Plays the special move twice (at least a second and a half).
    func performTrick() {
        let animation = definition.animation(for: .trick).1
        set(.trick, for: max(1.5, animation.duration * 2))
    }

    func set(_ action: PetAction, for seconds: TimeInterval) {
        setAction(action)
        busyUntil = .now.addingTimeInterval(seconds)
    }

    func setAction(_ new: PetAction) {
        guard new != action else { return }
        action = new
        actionStart = .now
    }

    func emit(_ text: String, count: Int, color: Color, rise: CGFloat = 34) {
        let now = Date.now
        lastParticle = now
        for index in 0..<count {
            show(Particle(text: text, born: now.addingTimeInterval(Double(index) * 0.12),
                          dx: CGFloat.random(in: -14...14), color: color, rise: rise))
        }
    }

    /// Records the marker (experiments look at it) and plays it in the view.
    func show(_ particle: Particle) {
        particles.append(particle)
        view?.emit(particle.text, color: NSColor(particle.color), dx: particle.dx,
                   delay: max(particle.born.timeIntervalSinceNow, 0), lifetime: particle.lifetime, rise: particle.rise)
    }

    // MARK: - Free roaming (spider)

    /// The whole screen (including menu bar and Dock); pulled inward so the body doesn't stick out.
    func crawlArea(around point: CGPoint) -> CGRect {
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.screens.first { $0.frame.contains(CGPoint(x: x, y: y)) } ?? NSScreen.main ?? NSScreen.screens[0]
        let inset = max(size.width, size.height) * 0.45
        return screen.frame.insetBy(dx: inset, dy: inset)
    }

    func crawlStep(_ dt: TimeInterval, _ now: Date) {
        // While being petted: turn to the pointer, hearts appear. (In tag, the pointer touching it is being tagged, not petting.)
        if hovering, tag == nil {
            crawlTarget = nil
            let mouse = pointer
            if floats { face(mouse.x > x) } else { turn(toward: atan2(mouse.y - y, mouse.x - x), rate: 5, dt) }
            setAction(.love)
            if now.timeIntervalSince(lastParticle) > 0.55 { emit("♥", count: 1, color: .pink) }
            beingPetted(now)
            return
        }
        if pettedAt != nil { pettingEnded() }
        if isUserIdle {
            crawlTarget = nil
            napping = false
            if !wasSleeping { awaySince = now }
            if action != .sleep && action != .lie { set(.lie, for: 3) }
            if action == .lie && now >= busyUntil { setAction(.sleep) }
            if action == .sleep && now.timeIntervalSince(lastParticle) > 2.6 { emit(["z", "z", "Z"].randomElement()!, count: 1, color: .white) }
            wasSleeping = true
            return
        }
        if wasSleeping {
            wasSleeping = false
            activity = nil
            set(.groom, for: 1.2)
            if let awaySince, now.timeIntervalSince(awaySince) > 240 { greet() }
            awaySince = nil
            return
        }
        let playing = raidThink(now) || encounterThink(now) || tagThink(now) || playStep(now)
        if !playing, napStep(now) {
            crawlTarget = nil
            return
        }
        if !playing, settings.petChasesCursor, !dragging {
            let mouse = pointer
            let distance = hypot(mouse.x - x, mouse.y - y)
            if distance > 90 {
                crawlTarget = mouse
                running = distance > 320
            } else if crawlTarget != nil, running {
                crawlTarget = nil
            }
        }
        if crawlTarget == nil, now.timeIntervalSince(actionStart) > 1.2, avoided(CGPoint(x: x, y: y)) {
            // Moves away from where the user lifted it.
            let area = crawlArea(around: CGPoint(x: x, y: y))
            crawlTarget = pick {
                let angle = CGFloat.random(in: 0..<(2 * .pi)), distance = CGFloat.random(in: 200...480)
                return self.clamped(CGPoint(x: self.x + cos(angle) * distance, y: self.y + sin(angle) * distance), to: area)
            } avoiding: { $0 }
            busyUntil = now
            running = true
            pauseUntil = .distantPast
            Self.log.debug("crawling out of the avoided place")
        }
        if crawlTarget == nil {
            guard !playing, now >= busyUntil else { return }
            decide(now)
        }
        guard let target = crawlTarget else { return }
        if now < pauseUntil {
            setAction(.idle)
            return
        }
        let dx = target.x - x, dy = target.y - y
        let distance = hypot(dx, dy)
        let speed = (running ? definition.runSpeed : definition.walkSpeed) * settings.petSize
        let step = speed * CGFloat(dt)
        if distance <= max(step, 4) {
            crawlTarget = nil
            running = false
            arrived()
            return
        }
        // Turns smoothly toward the target; slows down in a sharp turn, wobbles slightly.
        let wobble = running ? 0 : CGFloat(sin(now.timeIntervalSinceReferenceDate * 3.1)) * 0.25
        if distance < 30 {
            // Right at the target: don't circle around it with a smooth turn, head straight for it.
            heading = atan2(dy, dx)
        } else {
            turn(toward: atan2(dy, dx) + wobble, rate: running ? 9 : 4.5, dt)
        }
        let alignment = cos(angleDifference(atan2(dy, dx), heading))
        let pace = max(0.12, alignment)
        x += cos(heading) * step * pace
        y += sin(heading) * step * pace
        travelled += step * pace
        // A gliding pet doesn't rotate; it only turns its face to the side it is going (doesn't wobble when heading straight).
        if floats, abs(cos(heading)) > 0.3 { face(cos(heading) > 0) }
        let area = crawlArea(around: target)
        if !area.contains(CGPoint(x: x, y: y)) {
            x = min(max(x, area.minX), area.maxX)
            y = min(max(y, area.minY), area.maxY)
        }
        // A gliding pet doesn't walk: if it has a flying drawing, it moves with that.
        setAction(floats && definition.has(.fly) ? .fly : (running ? .run : .walk))
        // Now and then it stops for a moment midway.
        if !running, Double.random(in: 0..<1) < dt * 0.35 {
            pauseUntil = now.addingTimeInterval(.random(in: 0.25...0.9))
        }
    }

    func edgeTarget(in area: CGRect) -> CGPoint {
        freshenSurfaces()
        if Bool.random(), let window = windows.prefix(6).randomElement() {
            let rect = window.rect
            let point = Bool.random()
                ? CGPoint(x: .random(in: rect.minX...rect.maxX), y: Bool.random() ? rect.minY : rect.maxY)
                : CGPoint(x: Bool.random() ? rect.minX : rect.maxX, y: .random(in: rect.minY...rect.maxY))
            return clamped(point, to: area)
        }
        let edges = [
            CGPoint(x: area.minX, y: y), CGPoint(x: area.maxX, y: y),
            CGPoint(x: x, y: area.minY), CGPoint(x: x, y: area.maxY),
        ]
        var point = edges.min { hypot($0.x - x, $0.y - y) < hypot($1.x - x, $1.y - y) }!
        // Arrive sliding a little along the edge.
        if point.x == area.minX || point.x == area.maxX { point.y += .random(in: -200...200) } else { point.x += .random(in: -200...200) }
        return clamped(point, to: area)
    }

    /// Runs away from a point (mouse, notification).
    func scurry(from point: CGPoint) {
        var angle = atan2(y - point.y, x - point.x)
        if hypot(y - point.y, x - point.x) < 1 { angle = .random(in: 0..<(2 * .pi)) }
        angle += .random(in: -0.5...0.5)
        let distance = CGFloat.random(in: 160...300)
        crawlTarget = clamped(CGPoint(x: x + cos(angle) * distance, y: y + sin(angle) * distance),
                              to: crawlArea(around: CGPoint(x: x, y: y)))
        running = true
        pauseUntil = .distantPast
        busyUntil = .now
    }

    func clamped(_ point: CGPoint, to area: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, area.minX), area.maxX), y: min(max(point.y, area.minY), area.maxY))
    }

    func turn(toward angle: CGFloat, rate: CGFloat, _ dt: TimeInterval) {
        let difference = angleDifference(angle, heading)
        let limit = rate * CGFloat(dt)
        heading += min(max(difference, -limit), limit)
        heading = atan2(sin(heading), cos(heading))
    }

    /// a − b, in the range −π…π.
    func angleDifference(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        atan2(sin(a - b), cos(a - b))
    }

    // MARK: - Climbing, ceiling, hanging

    /// Pick an edge it can reach by walking (the side of a window or the edge of the screen) and go there.
    func approachWall() -> Bool {
        guard canClimb else { return false }
        freshenSurfaces()
        let area = groundSpan()
        let half = size.width / 2
        var options: [(wall: Wall, standX: CGFloat)] = []
        for wall in walls {
            let standX = wall.onRight ? wall.x - half - 1 : wall.x + half + 1
            let grabAt = max(y, wall.bottom) + wallHalf * 2
            guard standX >= area.lowerBound - 12, standX <= area.upperBound + 12, abs(standX - x) < 1200,
                  wall.bottom <= y + 140, wall.top > grabAt + size.height + 40,
                  wallVisible(wall, at: grabAt), !avoided(CGPoint(x: standX, y: y + size.height / 2)) else { continue }
            options.append((wall, min(max(standX, area.lowerBound), area.upperBound)))
        }
        guard let choice = options.randomElement() else { return false }
        arrival = .sit
        Self.log.debug("heading to edge \(choice.wall.key, privacy: .public)")
        running = abs(choice.standX - x) > 500
        if abs(choice.standX - x) < 2 {
            grab(choice.wall)
        } else {
            walkTarget = choice.standX
            pendingWall = choice.wall
        }
        return true
    }

    /// Reached the foot of the edge: cling; if the window's bottom edge is above the ground, jump and cling.
    func grab(_ wall: Wall) {
        let half = wallHalf
        let center = max(y + half + 2, wall.bottom + half + 4)
        guard center + half < wall.top, wallVisible(wall, at: center) else { set(.sit, for: 2); return }
        if center - (y + half) < 8 {
            startClimbing(wall, up: true, center: center)
        } else {
            face(wall.onRight)
            hopTo(CGPoint(x: x, y: center - half), height: 24, duration: 0.4, grab: wall)
        }
    }

    func startClimbing(_ wall: Wall, up: Bool, center: CGFloat) {
        Self.log.debug("climbing \(wall.key, privacy: .public) \(up ? "up" : "down", privacy: .public) y=\(Int(center))")
        pose = .wall
        cling = wall
        climbingUp = up
        x = wall.x
        y = center
        walkTarget = nil
        pendingWall = nil
        airborne = false
        leap = nil
        setAction(.climb)
    }

    func climbStep(_ dt: TimeInterval, _ now: Date) {
        // If the window moved, go with it; if it closed or another window came in front, fall.
        guard let key = cling?.key, let wall = walls.first(where: { $0.key == key }), wallVisible(wall, at: y) else {
            letGo()
            return
        }
        cling = wall
        x = wall.x
        if hovering {
            // While being petted it pauses climbing.
            if now.timeIntervalSince(lastParticle) > 0.7 { emit("♥", count: 1, color: .pink) }
            return
        }
        setAction(.climb)
        let half = wallHalf
        // A quadruped climbs nimbly; a biped is heavier.
        let climbed = definition.walkSpeed * settings.petSize * (definition.climbsUpright ? 1.3 : 1.6) * CGFloat(dt)
        y += (climbingUp ? 1 : -1) * climbed
        travelled += climbed
        if climbingUp {
            if y + half >= wall.top { reachTop(wall) }
            // Now and then it gives up and climbs back down.
            else if Double.random(in: 0..<1) < dt * 0.012 { climbingUp = false }
        } else {
            let body = bodyRect
            let floor = groundBelow(x: body.midX, y: y)
            if y - half <= floor {
                pose = .upright
                cling = nil
                x = body.midX
                y = floor
                land()
            } else if y - half < wall.bottom - 2 {
                // The edge ended high above the ground: jump.
                letGo()
            }
        }
    }

    /// Reached the top: move onto the window's top or, if it touches the menu bar, cling to the ceiling.
    func reachTop(_ wall: Wall) {
        if wall.toCeiling {
            // Only quadrupeds walk on the ceiling; the others climb back down.
            if canCeiling { enterCeiling(from: wall) } else { climbingUp = false }
            return
        }
        let half = size.width / 2
        let targetX = wall.onRight ? wall.x + half + 4 : wall.x - half - 4
        guard abs(groundBelow(x: targetX, y: wall.top + 1) - wall.top) < 2 else {
            // The top edge is behind another window: climb back down.
            climbingUp = false
            return
        }
        Self.log.debug("climbed onto the top of the window \(wall.key, privacy: .public)")
        toUpright()
        hopTo(CGPoint(x: targetX, y: wall.top), height: 22, duration: 0.4)
    }

    func enterCeiling(from wall: Wall) {
        Self.log.debug("moved onto the ceiling \(wall.key, privacy: .public)")
        let half = size.width / 2
        hangFromCeiling(at: wall.onRight ? wall.x - half - 2 : wall.x + half + 2, notch: nil)
    }

    /// Clings upside down under the menu bar and walks somewhere; then lets go and falls.
    func hangFromCeiling(at startX: CGFloat, notch: CGRect?) {
        let frame = screenFrame
        let half = size.width / 2
        pose = .ceiling
        cling = nil
        airborne = false
        leap = nil
        vx = 0
        vy = 0
        x = min(max(startX, frame.minX + half + 2), frame.maxX - half - 2)
        y = frame.maxY
        // Don't go under the notch in the middle: stay in the half it is in.
        let band = max(170, (notch?.width ?? 0) / 2 + half + 10)
        let range = x < frame.midX
            ? (frame.minX + half + 4)...max(frame.midX - band, frame.minX + half + 5)
            : min(frame.midX + band, frame.maxX - half - 5)...(frame.maxX - half - 4)
        guard range.contains(x) else {
            // Right next to the notch: nothing to cling to, falls from beneath it.
            pose = .upright
            y = frame.maxY - size.height
            airborne = true
            setAction(.fall)
            return
        }
        walkTarget = pick { CGFloat.random(in: range) } avoiding: { CGPoint(x: $0, y: frame.maxY - half) }
        running = false
        busyUntil = .now
        setAction(.walk)
    }

    func ceilingStep(_ dt: TimeInterval, _ now: Date) {
        y = screenFrame.maxY
        if hovering {
            if now.timeIntervalSince(lastParticle) > 0.7 { emit("♥", count: 1, color: .pink) }
            return
        }
        guard let target = walkTarget else {
            if now >= busyUntil { letGo() }
            return
        }
        let step = definition.walkSpeed * settings.petSize * CGFloat(dt)
        face(target > x)
        setAction(.walk)
        if abs(target - x) <= step {
            x = target
            walkTarget = nil
            set(.idle, for: .random(in: 1...3))
        } else {
            x += target > x ? step : -step
            travelled += step
        }
    }

    /// Hangs from a window's corner by its front paws; a moment later it either climbs back or lets go.
    func startHanging(_ wall: Wall) {
        Self.log.debug("hanging from the corner \(wall.key, privacy: .public)")
        pose = .hang
        cling = wall
        face(!facingRight)
        x = wall.onRight ? wall.x - size.width * 0.3 : wall.x + size.width * 0.3
        y = wall.top
        set(.hang, for: .random(in: 2.5...5))
    }

    func hangStep(_ now: Date) {
        guard let key = cling?.key, let wall = walls.first(where: { $0.key == key }) else {
            letGo()
            return
        }
        cling = wall
        x = wall.onRight ? wall.x - size.width * 0.3 : wall.x + size.width * 0.3
        y = wall.top
        // Doesn't let go while being petted.
        if hovering { busyUntil = max(busyUntil, now.addingTimeInterval(0.6)); return }
        guard now >= busyUntil else { return }
        let targetX = wall.onRight ? wall.x + size.width / 2 + 4 : wall.x - size.width / 2 - 4
        if Bool.random(), abs(groundBelow(x: targetX, y: wall.top + 1) - wall.top) < 2 {
            toUpright()
            hopTo(CGPoint(x: targetX, y: wall.top), height: 18, duration: 0.4)
        } else {
            letGo()
        }
    }

    /// Turns the pose back to standing; the middle of the body stays in place.
    func toUpright() {
        guard pose != .upright else { return }
        let body = bodyRect
        pose = .upright
        cling = nil
        x = body.midX
        y = body.midY - size.height / 2 + definition.footInset * scale
    }

    /// Lets go of where it clings and falls.
    func letGo() {
        Self.log.debug("let go (\(String(describing: self.pose), privacy: .public))")
        toUpright()
        airborne = true
        vy = 0
        walkTarget = nil
        pendingWall = nil
        setAction(.fall)
    }

    // MARK: - Ground: the top of the Dock, the edges of windows and the apps' ledges

    /// Reading the window list is expensive (it was most of the pet's own load in the profile). Read often while stepping on a window,
    /// clinging or airborne; rarely while sitting on the ground or sleeping. Right before deciding to jump or climb,
    /// `freshenSurfaces()` brings the current state.
    var surfaceInterval: TimeInterval {
        if dragging || airborne || leap != nil || pose != .upright || hideSpot != nil { return 0.5 }
        if crawls { return 3 }
        return y > screenFrame.minY + 1 ? 0.8 : 6
    }

    func freshenSurfaces() {
        if Date.now.timeIntervalSince(windowsRead) > 1 { refreshWindows(.now, force: true) }
    }

    func refreshWindows(_ now: Date, force: Bool = false) {
        guard force || now.timeIntervalSince(windowsRead) > surfaceInterval else { return }
        windowsRead = now
        guard settings.petClimbsWindows else {
            windows = []
            baseLedges = []
            seenLines = []
            ledges = []
            walls = []
            appLines = [:]
            return
        }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first?.frame else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        windows = list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != own,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = bounds["Width"], let height = bounds["Height"], width >= 160, height >= 90 else { return nil }
            // CoreGraphics: top-left origin → AppKit: bottom-left.
            let top = primary.maxY - (bounds["Y"] ?? 0)
            return Window(id: info[kCGWindowNumber as String] as? Int ?? 0, pid: pid,
                          rect: CGRect(x: bounds["X"] ?? 0, y: top - height, width: width, height: height))
        }
        rebuildSurfaces()
        scanAppLines(now)
        // If a window moved, opened or closed, the ledges on it may have changed too.
        var hasher = Hasher()
        for window in windows {
            hasher.combine(window.id)
            hasher.combine(window.rect.minX)
            hasher.combine(window.rect.minY)
            hasher.combine(window.rect.width)
            hasher.combine(window.rect.height)
        }
        let signature = hasher.finalize()
        if signature != windowSignature {
            windowSignature = signature
            sceneChanged = now
        }
    }

    /// Derives ground (top edges, app ledges) and walls (side edges, screen edges) from windows.
    func rebuildSurfaces() {
        let frame = screenFrame
        var ledges: [Ledge] = []
        var walls: [Wall] = [
            Wall(key: "screenL", x: frame.minX, onRight: false, bottom: frame.minY, top: frame.maxY, toCeiling: true, owner: .max),
            Wall(key: "screenR", x: frame.maxX, onRight: true, bottom: frame.minY, top: frame.maxY, toCeiling: true, owner: .max),
        ]
        for (index, window) in windows.enumerated() {
            let rect = window.rect
            if rect.maxY < frame.maxY - 30, rect.maxY > frame.minY + 20 {
                ledges.append(Ledge(minX: rect.minX, maxX: rect.maxX, y: rect.maxY, owner: index))
            }
            let top = min(rect.maxY, frame.maxY), bottom = max(rect.minY, frame.minY)
            guard top - bottom > 80 else { continue }
            let toCeiling = rect.maxY >= frame.maxY - 30
            // There must be room for the pet outside the edge.
            if rect.minX - wallDepth > frame.minX + 2 {
                walls.append(Wall(key: "\(window.id)L", x: rect.minX, onRight: true, bottom: bottom, top: top, toCeiling: toCeiling, owner: index))
            }
            if rect.maxX + wallDepth < frame.maxX - 2 {
                walls.append(Wall(key: "\(window.id)R", x: rect.maxX, onRight: false, bottom: bottom, top: top, toCeiling: toCeiling, owner: index))
            }
        }
        if settings.petUsesAppLines {
            for (pid, scan) in appLines {
                // A window moved after the scan: the ledges shift along with the window.
                guard let index = windows.firstIndex(where: {
                    $0.pid == pid && abs($0.rect.width - scan.window.width) < 3 && abs($0.rect.height - scan.window.height) < 3
                }) else {
                    appLines[pid] = nil
                    continue
                }
                let rect = windows[index].rect
                let dx = rect.minX - scan.window.minX, dy = rect.maxY - scan.window.maxY
                for line in scan.lines where line.y + dy < frame.maxY - 30 {
                    ledges.append(Ledge(minX: line.minX + dx, maxX: line.maxX + dx, y: line.y + dy, owner: index))
                }
            }
        }
        baseLedges = ledges
        self.ledges = ledges + seenLines
        self.walls = walls
    }

    /// Scans the front app's window in the background: when the window changes or every 12 seconds.
    func scanAppLines(_ now: Date) {
        guard settings.petUsesAppLines, !crawls else {
            appLines = [:]
            return
        }
        guard !scanning, let app = NSWorkspace.shared.frontmostApplication,
              let front = windows.first(where: { $0.pid == app.processIdentifier }) else { return }
        let pid = app.processIdentifier
        let key = "\(pid) \(front.id) \(Int(front.rect.width))x\(Int(front.rect.height))"
        // Toolbars rarely change; if the window is the same, refresh rarely.
        guard key != scanKey || now.timeIntervalSince(scanned) > 12, AXIsProcessTrusted() else { return }
        scanKey = key
        scanned = now
        scanning = true
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        Task.detached(priority: .utility) {
            let result = PetLedgeScanner.scan(pid: pid, primaryHeight: primaryHeight)
            await MainActor.run { DesktopPet.shared.finishScan(pid: pid, result) }
        }
    }

    func finishScan(pid: pid_t, _ result: PetLedgeScanner.Result?) {
        scanning = false
        appLines[pid] = result
        rebuildSurfaces()
    }

    // MARK: - Seeing: ledges on the screen

    var standingOnSeenLine: Bool {
        pose == .upright && !airborne && leap == nil
            && seenLines.contains { $0.minX + 6 <= x && x <= $0.maxX - 6 && abs($0.y - y) < 1 }
    }

    var visionEnabled: Bool {
        guard settings.petSeesLines, settings.petClimbsWindows, !crawls else { return false }
        if Date.now.timeIntervalSince(permissionChecked) > 5 {
            permissionChecked = .now
            visionPermission = PetVision.hasPermission
        }
        return visionPermission
    }

    /// If the last look was recent and made from here, the ledges are still valid.
    func seenLinesFresh(_ now: Date) -> Bool {
        now.timeIntervalSince(lastLook) < 4 && sceneChanged <= lastLook
            && abs(lookOrigin.x - x) < 120 && abs(lookOrigin.y - y) < 40
    }

    /// Looks at the screen only when needed: before jumping (`think`) and while on a seen ledge
    /// if the screen may have changed (scrolling, a click, a window moving). Doesn't look when sitting or sleeping.
    /// Every look lights macOS's screen recording indicator for a few seconds; hence rarely.
    func lookIfNeeded(_ now: Date) {
        syncEventMonitor()
        guard !looking, standingOnSeenLine, !dragging, !hiding, visionEnabled else { return }
        // Wait until scrolling ends, don't look back to back. Verify now and then even if no event comes.
        let since = now.timeIntervalSince(lastLook)
        let changed = sceneChanged > lastLook && now.timeIntervalSince(sceneChanged) > 0.35 && since > 2.5
        if changed || since > 30 { look(now) }
    }

    func look(_ now: Date) {
        guard !looking, pose == .upright, !dragging, !hiding else { return }
        // As far as it can jump: ~450 points to each side, ~500 up.
        let area = CGRect(x: x - 450, y: y - 80, width: 900, height: 580).intersection(screenFrame)
        guard !area.isEmpty, let screen = PetVision.Screen.containing(area) else {
            climbAfterLook = false
            return
        }
        looking = true
        lastLook = now
        lookOrigin = CGPoint(x: x, y: y)
        Task.detached(priority: .utility) {
            let look = await PetVision.shared.look(at: area, on: screen)
            await MainActor.run { DesktopPet.shared.finishLook(look) }
        }
    }

    /// Keeps only the time of scrolls and clicks (doesn't look at where they were).
    func syncEventMonitor() {
        let wanted = settings.petSeesLines && settings.petClimbsWindows && panel != nil
        if wanted, eventMonitor == nil {
            eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseUp]) { _ in
                MainActor.assumeIsolated { DesktopPet.shared.sceneChanged = .now }
            }
        } else if !wanted, let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
            seenLines = []
            ledges = baseLedges
        }
    }

    func finishLook(_ look: PetVision.Look?) {
        looking = false
        let jump = climbAfterLook
        climbAfterLook = false
        defer {
            // If the look was for jumping: if still free, pick one of the new ledges.
            if jump, pose == .upright, !airborne, leap == nil, !dragging, !hovering, walkTarget == nil, !hiding {
                if !climb() { wander() }
            }
        }
        guard let look, settings.petSeesLines, settings.petClimbsWindows else { return }
        let wasOnSeen = standingOnSeenLine
        let frame = screenFrame
        // Old ledges in places not looked at are dropped too: the ones far away have gone stale anyway.
        seenLines = look.lines.compactMap { line in
            guard line.y > frame.minY + 4, line.y < frame.maxY - 30, line.maxX - line.minX >= size.width + 10 else { return nil }
            return Ledge(minX: line.minX, maxX: line.maxX, y: line.y, owner: 0, seen: true)
        }
        ledges = baseLedges + seenLines
        Self.log.debug("looked: \(look.lines.count) lines, \(Int(look.milliseconds)) ms")
        // If the page scrolled, scroll along with the ledge it stands on; if the ledge is gone entirely, followGround drops it.
        if wasOnSeen, abs(groundBelow(x: x, y: y + 1) - y) > 1,
           let moved = seenLines.filter({ $0.minX + 6 <= x && x <= $0.maxX - 6 && abs($0.y - y) < 80 })
               .min(by: { abs($0.y - y) < abs($1.y - y) }) {
            y = moved.y
        }
    }

    /// Does a window in front cover this point of the ledge.
    func isVisible(x: CGFloat, ledge: Ledge) -> Bool {
        let point = CGPoint(x: x, y: ledge.y + 3)
        return !windows.prefix(ledge.owner).contains { $0.rect.contains(point) }
    }

    /// Is this height of the edge visible (no other window has come in front of it).
    func wallVisible(_ wall: Wall, at y: CGFloat) -> Bool {
        guard wall.owner < windows.count else { return true }
        let point = CGPoint(x: wall.onRight ? wall.x + 2 : wall.x - 2, y: y)
        return !windows.prefix(wall.owner).contains { $0.rect.contains(point) }
    }

    /// The highest standable surface under the point (x, y).
    func groundBelow(x: CGFloat, y: CGFloat) -> CGFloat {
        var best = screenFrame.minY
        for ledge in ledges where ledge.minX + 6 <= x && x <= ledge.maxX - 6 {
            if ledge.y <= y, ledge.y > best, isVisible(x: x, ledge: ledge) { best = ledge.y }
        }
        return best
    }

    /// The range on the surface it stands on that can be walked.
    func groundSpan() -> ClosedRange<CGFloat> {
        let frame = screenFrame
        let half = size.width / 2
        var low = x, high = x
        while low - 8 > frame.minX + half, abs(groundBelow(x: low - 8, y: y + 1) - y) < 1 { low -= 8 }
        while high + 8 < frame.maxX - half, abs(groundBelow(x: high + 8, y: y + 1) - y) < 1 { high += 8 }
        return low...max(high, low + 1)
    }

    // MARK: - Test

    /// `--pet-crawl-test <folder> [pet]`: roams the pet on screen for ~25 s; records position, heading and motion,
    /// takes pictures of its surroundings a few times (with the app's screen recording permission). The selected pet is restored afterwards.
    static func crawlTest(output: URL, petID: String) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let pet = DesktopPet.shared
        let previous = AppSettings.shared.petID
        AppSettings.shared.petID = petID
        pet.ignoresIdle = true
        pet.start()
        var log = "pet: \(pet.definition.name), free-roaming: \(pet.crawls)\n"
        let begin = Date.now
        var shots = 0
        while Date.now.timeIntervalSince(begin) < 25 {
            RunLoop.main.run(until: .now.addingTimeInterval(0.5))
            let degrees = Int(pet.heading * 180 / .pi)
            log += String(format: "%5.1f s  x %6.0f  y %6.0f  dir %4d°  %@  target %@\n",
                          Date.now.timeIntervalSince(begin), pet.x, pet.y, degrees, pet.action.rawValue,
                          pet.crawlTarget.map { String(format: "(%.0f, %.0f)", $0.x, $0.y) } ?? "-")
            if Int(Date.now.timeIntervalSince(begin) * 2) % 10 == 3, shots < 5 {
                shots += 1
                let rect = pet.bodyRect.insetBy(dx: -70, dy: -70)
                var done = false
                let url = output.appendingPathComponent("an-\(shots).png")
                let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) } ?? NSScreen.main!
                let frame = screen.frame, displayID = screen.displayID
                Task {
                    if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                       let display = content.displays.first(where: { $0.displayID == displayID }) {
                        let config = SCStreamConfiguration()
                        config.sourceRect = CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
                        config.width = Int(rect.width * 2)
                        config.height = Int(rect.height * 2)
                        if let image = try? await SCScreenshotManager.captureImage(
                            contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config) {
                            _ = PetImporter.writePNG(image, to: url)
                        }
                    }
                    done = true
                }
                while !done { RunLoop.main.run(until: .now.addingTimeInterval(0.05)) }
            }
        }
        AppSettings.shared.petID = previous
        pet.stop()
        try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
    }

    /// `--pet-drag-test <folder> [pet]`: with real mouse events (with the app's Accessibility permission) it
    /// holds, carries and throws the pet; drops it on the notch, the Dock, the screen edge and the menu bar; tests the avoidance memory.
    /// Writes positions and results to `log.txt`, a few moments to PNG. The mouse returns to its old place at the end.
    /// Doesn't touch the user's avoidance memory. Quit the running app first (so two notches don't overlap).
    static func dragTest(output: URL, petID: String) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let pet = DesktopPet.shared
        let settings = AppSettings.shared
        let previousID = settings.petID, previousAvoid = settings.petAvoidsSpots
        let previousMouse = NSEvent.mouseLocation
        settings.petID = petID
        settings.petAvoidsSpots = true
        pet.ignoresIdle = true
        pet.keepsSpotsInMemory = true
        pet.avoidSpots = []
        NotchManager.shared.start()
        pet.start()
        var log = "pet: \(pet.definition.name), free-roaming: \(pet.crawls), flies: \(pet.definition.flies), climbs: \(pet.canClimb)\n"
        let begin = Date.now
        func note(_ label: String) {
            log += String(format: "%5.2f  %@  x %5.0f y %5.0f  %@ %@%@ swing %3.0f vx %5.0f  panel center %5.0f (body %5.0f)\n",
                          Date.now.timeIntervalSince(begin), label, pet.x, pet.y, String(describing: pet.pose), pet.action.rawValue,
                          pet.airborne ? " (havada)" : "", pet.swing, pet.vx, pet.panel?.frame.midY ?? 0, pet.bodyRect.midY)
        }
        func watch(_ seconds: TimeInterval, _ label: String) {
            let until = Date.now.addingTimeInterval(seconds)
            while Date.now < until {
                pump(0.1)
                note(label)
            }
        }
        func center() -> CGPoint { CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY) }
        /// Hold with the mouse, carry step by step, wait if asked, release.
        func carry(to target: CGPoint, duration: TimeInterval, steps: Int = 24, hold: TimeInterval = 0.3, shot: String? = nil) {
            post(.mouseMoved, at: center())
            pump(0.35)
            let start = center()
            log += "  captures the mouse when over it: \(pet.panel?.ignoresMouseEvents == false)\n"
            post(.leftMouseDown, at: start)
            pump(0.05)
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                post(.leftMouseDragged, at: CGPoint(x: start.x + (target.x - start.x) * t, y: start.y + (target.y - start.y) * t))
                pump(duration / Double(steps))
            }
            log += "  being carried: \(pet.dragging)\n"
            if hold > 0 {
                pump(hold)
                note("held")
            }
            if let shot { capture(pet.bodyRect.insetBy(dx: -70, dy: -70), to: output.appendingPathComponent(shot)) }
            post(.leftMouseUp, at: target)
            pump(0.03)
        }
        func place(at point: CGPoint) {
            pet.toUpright()
            pet.x = point.x
            pet.y = pet.crawls ? point.y : pet.groundBelow(x: point.x, y: point.y + 1)
            pet.airborne = false
            pet.leap = nil
            pet.walkTarget = nil
            pet.crawlTarget = nil
            pet.set(.sit, for: 3)
            pump(0.4)
        }

        pump(2.5)
        let frame = pet.screenFrame
        note("start")

        // 1. While far away, clicks pass through to the apps below.
        post(.mouseMoved, at: CGPoint(x: min(max(pet.x + 420, frame.minX + 20), frame.maxX - 20), y: frame.midY + 200))
        pump(0.4)
        log += "1. when far away, clicks pass to the window below: \(pet.panel?.ignoresMouseEvents == true)\n"

        // 2. Carry slowly and drop: it swings, falls, lands, shakes itself off. The place it was picked up is remembered.
        place(at: CGPoint(x: frame.midX - 300, y: frame.minY + 200))
        let first = center()
        log += "2. slow carry\n"
        carry(to: CGPoint(x: first.x + 260, y: min(first.y + 340, frame.maxY - 120)), duration: 0.7, hold: 0.5, shot: "1-tutuluyor.png")
        watch(2.4, "dropped")
        capture(pet.bodyRect.insetBy(dx: -70, dy: -70), to: output.appendingPathComponent("2-indi.png"))
        log += "  remembered places: \(pet.avoidSpots.map { "(\(Int($0.x)), \(Int($0.y))) ×\($0.count) r\(Int($0.radius))" })\n"

        // 3. Lift from the same place a second time: it learns (✓), the area grows.
        place(at: CGPoint(x: first.x, y: first.y))
        log += "3. second time from the same place\n"
        carry(to: CGPoint(x: first.x + 380, y: first.y + 160), duration: 0.5, hold: 0.2)
        let learned = pet.learnedSpot || pet.particles.contains { $0.text == "✓" }
        watch(1.6, "dropped")
        log += "  learned: \(learned || pet.particles.contains { $0.text == "✓" }), remembered: \(pet.avoidSpots.map { "×\($0.count) r\(Int($0.radius))" })\n"

        // 4. Do the choices avoid the avoided place.
        var inside = 0, total = 0
        place(at: CGPoint(x: first.x + 420, y: first.y))
        for _ in 0..<300 {
            if pet.crawls {
                pet.crawlTarget = nil
                pet.forcedActivity = .wander
                pet.decide(.now)
                if let target = pet.crawlTarget { total += 1; if pet.avoided(target) { inside += 1 } }
            } else {
                pet.walkTarget = nil
                pet.wander()
                if let target = pet.walkTarget { total += 1; if pet.avoided(CGPoint(x: target, y: pet.standingCenter.y)) { inside += 1 } }
            }
        }
        pet.walkTarget = nil
        pet.crawlTarget = nil
        log += "4. of 300 picks \(total) targets, falling in the avoided place: \(inside)\n"

        // 5. Put it in the middle of the avoided place: it gets up and leaves.
        place(at: CGPoint(x: first.x, y: first.y))
        log += "5. in the middle of the avoided place\n"
        var leftAt: TimeInterval?
        let placed = Date.now
        while Date.now.timeIntervalSince(placed) < 7 {
            pump(0.25)
            note("in avoided place")
            if leftAt == nil, !pet.avoided(pet.crawls ? CGPoint(x: pet.x, y: pet.y) : pet.standingCenter) {
                leftAt = Date.now.timeIntervalSince(placed)
                break
            }
        }
        log += "  left: \(leftAt.map { String(format: "after %.1f s", $0) } ?? "NO")\n"

        // 6. Throw: fling it fast to the right.
        place(at: CGPoint(x: frame.midX - 100, y: frame.minY + 300))
        log += "6. throw\n"
        let throwFrom = center()
        carry(to: CGPoint(x: throwFrom.x + 260, y: throwFrom.y + 140), duration: 0.09, steps: 6, hold: 0)
        note("thrown")
        watch(2.2, "flying")

        // 7. Drop on the notch.
        if let notch = pet.notchRect(near: CGPoint(x: frame.midX, y: frame.maxY)) {
            place(at: CGPoint(x: frame.midX - 260, y: frame.minY + 200))
            log += "7. drop on the notch (notch \(Int(notch.minX))…\(Int(notch.maxX)), \(Int(notch.minY))…\(Int(notch.maxY)))\n"
            carry(to: CGPoint(x: notch.midX + 20, y: notch.midY), duration: 0.6, hold: 0.4)
            log += "  notch did not open while carrying: \(NotchManager.shared.controllers.values.allSatisfy { !$0.viewModel.isOpen })\n"
            watch(0.25, "flung off the notch")
            capture(CGRect(x: notch.midX - 260, y: frame.maxY - 260, width: 520, height: 300), to: output.appendingPathComponent("3-centik.png"))
            watch(1.4, "flung off the notch")
        } else {
            log += "7. notch not found\n"
        }

        // 8. Drop on the Dock.
        place(at: CGPoint(x: frame.midX + 200, y: frame.minY + 150))
        log += "8. drop on the Dock (top of Dock y \(Int(frame.minY)))\n"
        carry(to: CGPoint(x: frame.midX + 200, y: max(frame.minY - 30, 8)), duration: 0.5, hold: 0.3)
        watch(1.0, "Dock")

        // 9. Drop on the screen's right edge and 10. on the menu bar.
        place(at: CGPoint(x: frame.maxX - 300, y: frame.minY + 200))
        log += "9. drop at the foot of the right edge\n"
        carry(to: CGPoint(x: frame.maxX - 6, y: frame.minY + 380), duration: 0.6, hold: 0.4)
        watch(0.8, "edge")
        place(at: CGPoint(x: frame.minX + 340, y: frame.minY + 200))
        log += "10. drop on the menu bar\n"
        carry(to: CGPoint(x: frame.minX + 300, y: frame.maxY + 12), duration: 0.6, hold: 0.4)
        watch(0.5, "ceiling")
        capture(CGRect(x: frame.minX + 100, y: frame.maxY - 200, width: 500, height: 240), to: output.appendingPathComponent("4-tavan.png"))

        post(.mouseMoved, at: previousMouse)
        pump(0.2)
        settings.petID = previousID
        settings.petAvoidsSpots = previousAvoid
        pet.stop()
        try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
    }

    /// Waits while dispatching events to the windows (so mouse events reach the pet).
    static func pump(_ seconds: TimeInterval) {
        let until = Date.now.addingTimeInterval(seconds)
        while Date.now < until {
            if let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    static func post(_ type: CGEventType, at point: CGPoint) {
        let primary = NSScreen.screens.first?.frame.height ?? 0
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: point.x, y: primary - point.y),
                mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    /// Image of a part of the screen (with the app's screen recording permission).
    static func capture(_ rect: CGRect, to url: URL) {
        // In an invisible experiment there's nothing on screen to look at.
        guard !PetPanel.unseen else { return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) ?? NSScreen.main else { return }
        let frame = screen.frame, displayID = screen.displayID, scale = screen.backingScaleFactor
        let rect = rect.intersection(frame)
        var done = false
        Task {
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
               let display = content.displays.first(where: { $0.displayID == displayID }) {
                let config = SCStreamConfiguration()
                config.sourceRect = CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
                config.width = Int(rect.width * scale)
                config.height = Int(rect.height * scale)
                if let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config) {
                    _ = PetImporter.writePNG(image, to: url)
                }
            }
            done = true
        }
        let deadline = Date.now.addingTimeInterval(3)
        while !done, Date.now < deadline { pump(0.05) }
    }

    /// `--pet-bench`: holds the pet in certain states; in each state `measure(label, seconds)` is called.
    static func benchmark(_ measure: (String, TimeInterval) -> Void) {
        let pet = DesktopPet.shared
        let settings = AppSettings.shared
        let previousVision = settings.petSeesLines
        settings.petSeesLines = false
        pet.ignoresIdle = true
        pet.keepsSpotsInMemory = true
        pet.start()
        PetBench.pump(2.5)
        let name = pet.definition.name
        pet.walkTarget = nil
        pet.set(.sleep, for: 60)
        measure("pet sleeping (\(name))", 6)
        pet.set(.sit, for: 60)
        measure("pet sitting", 6)
        let frame = pet.screenFrame
        var right = pet.x < frame.midX
        let until = Date.now.addingTimeInterval(8)
        let cpu = ProcessInfo.processInfo.systemUptime
        _ = cpu
        // While walking and running: on reaching the target turn to the other end.
        for fast in [false, true] {
            pet.busyUntil = until.addingTimeInterval(30)
            pet.running = fast
            pet.walkTarget = right ? frame.maxX - 200 : frame.minX + 200
            let timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let pet = DesktopPet.shared
                    pet.busyUntil = .now.addingTimeInterval(10)
                    pet.running = fast
                    if pet.walkTarget == nil, pet.leap == nil, !pet.airborne {
                        right.toggle()
                        pet.walkTarget = right ? frame.maxX - 200 : frame.minX + 200
                    }
                }
            }
            measure(fast ? "pet running" : "pet walking", 7)
            timer.invalidate()
        }
        settings.petSeesLines = previousVision
        pet.stop()
    }

    /// `--pet-lab <folder> [pet]`: puts the pet in certain states and gathers the images of its layers in a single
    /// picture (to inspect the drawing layer by eye). Doesn't look at the screen: works while the screen is locked too.
    static func lab(output: URL, petID: String?) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let pet = DesktopPet.shared
        let settings = AppSettings.shared
        let previous = settings.petID
        if let petID { settings.petID = petID }
        pet.ignoresIdle = true
        pet.keepsSpotsInMemory = true
        pet.pointerOverride = CGPoint(x: -5000, y: -5000)
        pet.start()
        var log = "pet: \(pet.definition.name)\n"
        var shots: [(String, CGImage)] = []
        func shot(_ name: String) {
            log += String(format: "%@: x %.0f y %.0f %@ squash %.2f lean %.1f flip %.2f speed %.0f\n", name, pet.x, pet.y,
                          pet.action.rawValue, pet.squash, pet.lean, pet.flip, pet.speed)
            if let image = pet.view?.snapshot(background: CGColor(gray: 0.86, alpha: 1)) { shots.append((name, image)) }
        }
        pump(1.5)
        let frame = pet.screenFrame
        pet.walkTarget = nil
        pet.x = frame.midX
        pet.set(.sit, for: 30)
        pump(0.6)
        shot("sitting")
        pet.busyUntil = .now.addingTimeInterval(30)
        pet.walkTarget = pet.x + 600
        pump(1.2)
        shot("walking")
        pet.running = true
        pump(0.8)
        shot("running")
        pet.walkTarget = pet.x - 600
        pump(0.07)
        shot("turning")
        pump(0.6)
        shot("turned")
        pet.walkTarget = nil
        pet.running = false
        pet.hopTo(CGPoint(x: pet.x + 120, y: pet.y), height: 110, duration: 0.8)
        pump(0.05)
        shot("crouched")
        pump(0.2)
        shot("rising")
        pump(0.17)
        shot("peak")
        pump(0.36)
        shot("landed")
        pump(0.08)
        shot("recovering")
        pump(0.6)
        pet.walkTarget = nil
        pet.set(.love, for: 30)
        pet.emit("♥", count: 3, color: .pink)
        pump(0.5)
        shot("hearts")
        pet.land(impact: 1400)
        pump(0.1)
        shot("hard landing")
        pet.walkTarget = nil
        pet.set(.sleep, for: 30)
        pump(0.8)
        shot("sleeping")
        settings.petID = previous
        pet.pointerOverride = nil
        pet.stop()
        try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        writeSheet(shots, to: output.appendingPathComponent("lab.png"))
    }

    /// Lays out the images side by side with their names (six per row).
    static func writeSheet(_ shots: [(String, CGImage)], to url: URL, perRow: Int = 6) {
        guard let first = shots.first else { return }
        let cellWidth = first.1.width, cellHeight = first.1.height, label = 30
        let columns = min(shots.count, perRow), rows = (shots.count + perRow - 1) / perRow
        guard let context = CGContext(data: nil, width: columns * cellWidth, height: rows * (cellHeight + label), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        for (index, item) in shots.enumerated() {
            let column = index % perRow, row = index / perRow
            let origin = CGPoint(x: column * cellWidth, y: context.height - (row + 1) * (cellHeight + label))
            context.draw(item.1, in: CGRect(x: Int(origin.x), y: Int(origin.y), width: item.1.width, height: item.1.height))
            let text = NSAttributedString(string: item.0, attributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.black])
            context.textPosition = CGPoint(x: origin.x + 8, y: origin.y + CGFloat(cellHeight) + 6)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        if let image = context.makeImage() { _ = PetImporter.writePNG(image, to: url) }
    }

    // MARK: - Preview

    /// For showing the motions in the gallery in settings.
    func preview(_ action: PetAction, of definition: PetDefinition, at time: Double) -> CGImage {
        definition.animation(for: action).1.frame(at: time)
    }
}
