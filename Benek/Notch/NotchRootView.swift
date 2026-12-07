import SwiftUI

struct NotchRootView: View {
    let vm: NotchViewModel
    @Namespace private var namespace

    var body: some View {
        VStack(spacing: 0) {
            NotchContainer(vm: vm, namespace: namespace)
            Spacer(minLength: 0)
        }
        .padding(.top, vm.geometry.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
                // App icons can be HDR; keep the notch looking the same on every display.
        .allowedDynamicRange(.standard)
    }
}

private struct NotchContainer: View {
    let vm: NotchViewModel
    let namespace: Namespace.ID
    @State private var dropTargeted = false

    private var shape: IslandShape {
        IslandShape(style: vm.geometry.style, earRadius: vm.earRadius, cornerRadius: vm.cornerRadius)
    }

    var body: some View {
        let size = vm.shapeSize
        ZStack(alignment: .top) {
            if vm.isOpen {
                OpenNotchView(vm: vm, namespace: namespace)
                    .transition(.notchContent)
            } else {
                CompactNotchView(vm: vm, namespace: namespace)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background {
            NotchBackground(shape: shape, material: vm.settings.material, darkness: vm.settings.glassDarkness, isOpen: vm.isOpen)
            if vm.isDropTargeted || dropTargeted {
                shape.stroke(Color.accentColor.opacity(0.9), lineWidth: 1.5)
            }
        }
        .clipShape(shape)
        .overlay(alignment: .top) {
            NotchOutlineView(shape: shape, vm: vm)
        }
        .overlay {
            if !vm.isOpen, vm.settings.progressOutline, vm.activities.current == .media {
                ProgressOutline(shape: shape)
                    .transition(.opacity)
            }
        }
        .shadow(color: .black.opacity(!vm.settings.shadowEnabled ? 0 : (vm.isOpen ? 0.55 : (vm.isHovering ? 0.3 : 0))),
                radius: vm.isOpen ? 22 : 8, y: vm.isOpen ? 10 : 2)
        .opacity(vm.isIdleHidden ? 0 : 1)
        .scaleEffect(vm.isIdleHidden ? 0.85 : 1, anchor: .top)
        .contentShape(shape)
        .onTapGesture {
            if !vm.isOpen { vm.open() }
        }
        .if(!PreviewRenderer.isRendering) { view in
            view
                .onDrop(of: ShelfStore.acceptedTypes, isTargeted: $dropTargeted) { providers in
                    ShelfStore.shared.add(providers: providers)
                    vm.tab = .shelf
                    vm.endFileDrag()
                    return true
                }
                .contextMenu {
                    Button("Clean Keyboard (60 sec)") { KeyboardCleaner.shared.start() }
                    Button("Settings…") { SettingsWindowController.shared.show() }
                    Divider()
                    Button("Quit Benek") { NSApp.terminate(nil) }
                }
        }
        .overlay(alignment: .topTrailing) {
                        // Duo: the second activity in a separate bubble on the right.
            if let secondary = vm.activities.secondary, vm.bubbleWidth > 0 {
                DuoBubble(vm: vm, activity: secondary, namespace: namespace)
                    .offset(x: vm.bubbleWidth + NotchViewModel.bubbleGap)
                    .transition(.scale(scale: 0.2, anchor: .leading).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            if !vm.isOpen {
                PrivacyDots()
                    .offset(x: 12 + (vm.bubbleWidth > 0 ? vm.bubbleWidth + NotchViewModel.bubbleGap : 0))
            }
        }
        .animation(.notchOpen, value: vm.isOpen)
        .animation(.notchActivity, value: vm.closedSize)
        .animation(.notchActivity, value: vm.bubbleWidth)
    }
}

private struct DuoBubble: View {
    let vm: NotchViewModel
    let activity: LiveActivity
    let namespace: Namespace.ID

    var body: some View {
        let height = vm.geometry.closedBody.height
        let shape = IslandShape(style: vm.geometry.style, earRadius: vm.geometry.closedEar,
                                cornerRadius: height / 2)
        SecondaryBubbleContent(activity: activity, size: height - 9, namespace: namespace)
            .id(activity.kindKey)
            .transition(.blurFade)
            .frame(width: vm.bubbleWidth, height: height)
            .padding(.horizontal, 0)
            .background(NotchBackground(shape: shape, material: vm.settings.material, darkness: vm.settings.glassDarkness,
                                        isOpen: false))
            .clipShape(shape)
            .overlay { NotchRim(shape: shape, material: vm.settings.material, isOpen: false) }
            .contentShape(shape)
            .onTapGesture { vm.activities.promoteSecondary() }
            .help("Bring to Front")
    }
}

// MARK: - Transitions

private struct BlurFade: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: active ? 10 : 0)
            .opacity(active ? 0 : 1)
            .scaleEffect(active ? 0.94 : 1, anchor: .top)
    }
}

extension AnyTransition {
    static var notchContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurFade(active: true), identity: BlurFade(active: false))
                .animation(.spring(response: 0.4, dampingFraction: 0.85).delay(0.06)),
            removal: .modifier(active: BlurFade(active: true), identity: BlurFade(active: false))
                .animation(.easeOut(duration: 0.14))
        )
    }

    static var blurFade: AnyTransition {
        .modifier(active: BlurFade(active: true), identity: BlurFade(active: false))
    }
}

/// Indicator for camera (green) and microphone (orange) in use.
private struct PrivacyDots: View {
    @State private var privacy = PrivacyMonitor.shared

    var body: some View {
        HStack(spacing: 3) {
            if privacy.cameraInUse {
                Circle().fill(.green).frame(width: 6, height: 6)
                    .transition(.scale.combined(with: .opacity))
            }
            if privacy.microphoneInUse {
                Circle().fill(.orange).frame(width: 6, height: 6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 2)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: privacy.cameraInUse)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: privacy.microphoneInUse)
        .allowsHitTesting(false)
    }
}

/// The notch fill: black, Liquid Glass or frosted glass.
/// In both, the middle is darker than the edges: the edges show the glass refraction and colors, the area behind the text stays calm.
private struct NotchBackground: View {
    let shape: IslandShape
    let material: NotchMaterial
        /// 0 light, 1 dark.
    let darkness: Double
        /// The closed notch is thin, so the dark layer in the middle does not fit in the edges; the glass is kept slightly darker.
    let isOpen: Bool

    var body: some View {
        switch material {
        case .black:
            shape.fill(.black)
        case .glass:
            if #available(macOS 26.0, *), !PreviewRenderer.isRendering {
                                // The glass's own blur leaves the text behind readable; with frosted glass laid under it,
                                // the refraction at the edges stays and the middle calms down.
                ZStack {
                    VisualEffectBackground().clipShape(shape)
                    Color.clear
                        .glassEffect(.regular.tint(.black.opacity((isOpen ? 0.2 : 0.4) + 0.45 * darkness)), in: shape)
                                        // The glass tint changes darkness little; the slider is mainly felt through this layer.
                    shape.fill(.black.opacity((isOpen ? 0 : 0.18) + 0.32 * darkness))
                    CenterScrim(shape: shape, opacity: 0.08 + 0.35 * darkness, inset: isOpen ? 10 : 3)
                }
            } else {
                shape.fill(.black.opacity(0.85))
            }
        case .frosted:
            if PreviewRenderer.isRendering {
                shape.fill(Color(white: 0.12).opacity(0.92))
            } else {
                ZStack {
                    VisualEffectBackground()
                                        // Dark at the top blending into the menu bar, lighter at the bottom.
                    LinearGradient(colors: [.black.opacity(0.22 + 0.45 * darkness), .black.opacity(0.04 + 0.3 * darkness)],
                                   startPoint: .top, endPoint: .bottom)
                    CenterScrim(shape: shape, opacity: 0.06 + 0.2 * darkness, inset: isOpen ? 10 : 3)
                }
                .clipShape(shape)
            }
        }
    }
}

/// A softened dark layer pulled in from the edges.
private struct CenterScrim: View {
    let shape: IslandShape
    let opacity: Double
    let inset: CGFloat

    var body: some View {
        shape.fill(.black.opacity(opacity))
            .padding(inset)
            .blur(radius: inset * 1.2)
            .clipShape(shape)
            .allowsHitTesting(false)
    }
}

/// Light on the frosted glass edge: bright at the top corner, dim in the middle, a slight reflection at the bottom.
/// Not added to Liquid Glass because it draws its own edge light.
private struct NotchRim: View {
    let shape: IslandShape
    let material: NotchMaterial
    let isOpen: Bool

    var body: some View {
        if material == .frosted {
            shape.stroke(LinearGradient(stops: [.init(color: .white.opacity(isOpen ? 0.28 : 0.22), location: 0),
                                                .init(color: .white.opacity(0.05), location: 0.45),
                                                .init(color: .white.opacity(isOpen ? 0.14 : 0.1), location: 1)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing),
                         lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct NotchOutlineView: View {
    let shape: IslandShape
    let vm: NotchViewModel

    var body: some View {
        switch vm.settings.outline {
        case .none:
            if vm.settings.material == .frosted {
                NotchRim(shape: shape, material: .frosted, isOpen: vm.isOpen)
            } else if vm.geometry.style == .island || vm.settings.material != .black {
                shape.stroke(.white.opacity(vm.isOpen ? 0.08 : 0.05), lineWidth: 1)
            }
        case .subtle:
            shape.stroke(.white.opacity(vm.isOpen ? 0.16 : 0.12), lineWidth: 1)
        case .accent:
            shape.stroke(MediaController.shared.accent.opacity(0.75), lineWidth: 1.2)
        }
    }
}

/// Song progress along the edge of the notch while closed.
private struct ProgressOutline: View {
    let shape: IslandShape
    private let media = MediaController.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let progress = media.duration > 0 ? media.elapsed(at: context.date) / media.duration : 0
            shape
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(media.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .animation(.linear(duration: 1), value: progress)
        }
        .allowsHitTesting(false)
    }
}
