import SwiftUI

/// System tab: sections with live values on the left, the selected section's details on the right.
struct SystemStatsPage: View {
    @State private var stats = SystemStats.shared

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 1) {
                ForEach(SystemStats.Section.allCases) { section in
                    SectionRow(section: section, selected: stats.section == section) {
                        stats.section = section
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 150)

            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)

            ZStack {
                switch stats.section {
                case .cpu: CPUDetail()
                case .memory: MemoryDetail()
                case .network: NetworkDetail()
                case .disk: DiskDetail()
                case .apps: AppsDetail()
                case .sound: SoundDetail()
                case .display: DisplayDetail()
                }
            }
            .id(stats.section)
            .transition(.blurFade)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: stats.section)
        .onAppear { stats.setPageVisible(true) }
        .onDisappear { stats.setPageVisible(false) }
    }
}

// MARK: - Formatting

private enum Format {
    static func percent(_ value: Double) -> String { percent(Int((value * 100).rounded())) }
    static func percent(_ value: Int) -> String { String(format: String(localized: "%lld%%"), value) }
    static func memory(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }
    static func file(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
    static func rate(_ value: Double) -> String { String(format: String(localized: "%@/s"), file(Int64(value))) }
    static func uptime(_ interval: TimeInterval) -> String {
        let minutes = Int(interval) / 60
        let days = minutes / 1440
        let hours = minutes % 1440 / 60
        if days > 0 { return String(localized: "\(days)d \(hours)h") }
        return hours > 0 ? String(localized: "\(hours)h \(minutes % 60)m") : String(localized: "\(minutes)m")
    }
}

private extension SystemStats.Section {
    var title: String {
        switch self {
        case .cpu: String(localized: "CPU")
        case .memory: String(localized: "Memory")
        case .network: String(localized: "Network")
        case .disk: String(localized: "Disk")
        case .apps: String(localized: "Apps")
        case .sound: String(localized: "Sound")
        case .display: String(localized: "Display")
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        case .apps: "square.grid.2x2"
        case .sound: "speaker.wave.2"
        case .display: "sun.max"
        }
    }

    var tint: Color {
        switch self {
        case .cpu: .blue
        case .memory: .teal
        case .network: .green
        case .disk: .orange
        case .apps: .pink
        case .sound: .purple
        case .display: .yellow
        }
    }
}

// MARK: - Sidebar

private struct SectionRow: View {
    let section: SystemStats.Section
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    private let stats = SystemStats.shared

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: section.symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(selected ? section.tint : .white.opacity(0.6))
                    .frame(width: 16)
                // The section name comes first; if space is tight, the value on the right shrinks (like German "Netzwerk").
                Text(section.title).lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
                Spacer(minLength: 2)
                Text(value)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.85 : 0.6))
            .padding(.horizontal, 6)
            .frame(height: 19)
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(selected ? 0.14 : (hovering ? 0.07 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.25), value: value)
    }

    private var value: String {
        switch section {
        case .cpu: Format.percent(stats.cpu)
        case .memory: Format.percent(stats.memoryFraction)
        case .network: "↓ " + Format.rate(stats.download)
        case .disk: Format.file(stats.diskFree)
        case .apps: AppUsageHistory.shared.ranking(since: .now.addingTimeInterval(-3600), limit: 1).first?.name
            ?? stats.apps.first?.name ?? ""
        case .sound: AppAudioMixer.shared.playingCount > 0 ? String(localized: "\(AppAudioMixer.shared.playingCount) playing") : ""
        case .display: ExternalBrightness.shared.displayUnderMouse.map { Format.percent($0.level) } ?? ""
        }
    }

    private var valueTint: Color {
        switch section {
        case .cpu where stats.cpu > 0.85: .orange
        case .memory where stats.pressure == .critical: .red
        case .memory where stats.pressure == .warning: .yellow
        case .disk where stats.diskTotal > 0 && Double(stats.diskFree) / Double(stats.diskTotal) < 0.1: .red
        default: .white.opacity(0.5)
        }
    }
}

// MARK: - Processor

private struct CPUDetail: View {
    private let stats = SystemStats.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                BigValue(value: Format.percent(stats.cpu),
                         caption: String(localized: "system.cpu.caption", defaultValue: "CPU"), tint: .blue)
                InfoLine(label: String(localized: "User"), value: Format.percent(stats.cpuUser), dot: .blue)
                InfoLine(label: String(localized: "System"), value: Format.percent(stats.cpuSystem), dot: .blue.opacity(0.5))
                if let gpu = stats.gpu {
                    InfoLine(label: "GPU", value: Format.percent(gpu), dot: .purple)
                }
                InfoLine(label: String(localized: "Uptime"), value: Format.uptime(stats.uptime))
            }
            .frame(width: 128, alignment: .leading)

            VStack(spacing: 6) {
                ZStack {
                    Sparkline(values: stats.cpuHistory, scale: 1, tint: .blue)
                    if stats.gpu != nil {
                        Sparkline(values: stats.gpuHistory, scale: 1, tint: .purple, filled: false)
                    }
                }
                .frame(maxHeight: .infinity)
                .background(GraphBackground())
                CoreBars(cores: stats.cores)
                    .frame(height: 30)
                if !stats.loadAverage.isEmpty {
                    Text("Load average \(stats.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: "  "))")
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.4))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }
}

private struct CoreBars: View {
    let cores: [Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(cores.enumerated()), id: \.offset) { _, load in
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(load > 0.85 ? Color.orange : .blue)
                            .frame(height: max(2, proxy.size.height * load))
                    }
                }
                .background(RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.07)))
                .animation(.easeOut(duration: 0.4), value: load)
            }
        }
        .help("Usage per core")
    }
}

// MARK: - Memory

private struct MemoryDetail: View {
    private let stats = SystemStats.shared

    var body: some View {
        let memory = stats.memory
        let total = Double(max(stats.memoryTotal, 1))
        let parts: [(String, UInt64, Color)] = [
            (String(localized: "App"), memory.app, .teal),
            (String(localized: "Wired"), memory.wired, .orange),
            (String(localized: "Compressed"), memory.compressed, .purple),
            (String(localized: "Cached"), memory.cached, .white.opacity(0.35)),
        ]
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                BigValue(value: Format.memory(memory.used),
                         caption: String(localized: "of \(Format.memory(stats.memoryTotal)) used"), tint: .teal)
                Spacer()
                PressureBadge(pressure: stats.pressure)
            }
            GeometryReader { proxy in
                HStack(spacing: 1.5) {
                    ForEach(parts, id: \.0) { part in
                        Rectangle()
                            .fill(part.2)
                            .frame(width: max(0, proxy.size.width * Double(part.1) / total - 1.5))
                    }
                    Spacer(minLength: 0)
                }
                .background(.white.opacity(0.08))
                .clipShape(Capsule())
            }
            .frame(height: 9)
            .animation(.easeOut(duration: 0.4), value: memory)

            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                GridRow {
                    InfoLine(label: parts[0].0, value: Format.memory(parts[0].1), dot: parts[0].2)
                    InfoLine(label: parts[1].0, value: Format.memory(parts[1].1), dot: parts[1].2)
                    InfoLine(label: String(localized: "Free"), value: Format.memory(memory.free), dot: .white.opacity(0.12))
                }
                GridRow {
                    InfoLine(label: parts[2].0, value: Format.memory(parts[2].1), dot: parts[2].2)
                    InfoLine(label: parts[3].0, value: Format.memory(parts[3].1), dot: parts[3].2)
                    InfoLine(label: String(localized: "Swap"), value: Format.memory(memory.swap),
                             dot: memory.swap > 2 << 30 ? .yellow : .white.opacity(0.12))
                }
            }
            Sparkline(values: stats.memoryHistory, scale: 1, tint: .teal)
                .frame(maxHeight: .infinity)
                .background(GraphBackground())
        }
    }
}

private struct PressureBadge: View {
    let pressure: SystemStats.Pressure

    var body: some View {
        let (text, color): (String, Color) = switch pressure {
        case .normal: (String(localized: "Normal pressure"), .green)
        case .warning: (String(localized: "High pressure"), .yellow)
        case .critical: (String(localized: "Critical pressure"), .red)
        }
        Label(text, systemImage: "gauge.with.dots.needle.33percent")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(color.opacity(0.15)))
            .help("Memory pressure: how hard macOS is working to find free memory")
    }
}

// MARK: - Network

private struct NetworkDetail: View {
    private let stats = SystemStats.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                BigValue(value: "↓ " + Format.rate(stats.download), caption: nil, tint: .green)
                Text("↑ " + Format.rate(stats.upload))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.cyan)
                    .monospacedDigit()
                    .padding(.bottom, 2)
                if let kind = stats.interfaceKind, let name = stats.interfaceName {
                    InfoLine(label: kind, value: name)
                }
                if let address = stats.localAddress {
                    InfoLine(label: String(localized: "Local IP"), value: address)
                        .textSelection(.enabled)
                } else {
                    InfoLine(label: String(localized: "Connection"), value: String(localized: "none"))
                }
            }
            .frame(width: 150, alignment: .leading)

            VStack(spacing: 6) {
                let scale = max((stats.downloadHistory + stats.uploadHistory).max() ?? 0, 100_000)
                ZStack {
                    Sparkline(values: stats.downloadHistory, scale: scale, tint: .green)
                    Sparkline(values: stats.uploadHistory, scale: scale, tint: .cyan, filled: false)
                }
                .frame(maxHeight: .infinity)
                .background(GraphBackground())
                HStack {
                    Text("Since startup")
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    Text(verbatim: "↓ \(Format.file(Int64(stats.totalIn)))   ↑ \(Format.file(Int64(stats.totalOut)))")
                        .foregroundStyle(.white.opacity(0.65))
                        .monospacedDigit()
                }
                .font(.system(size: 9.5, weight: .medium))
            }
        }
    }
}

// MARK: - Disk

private struct DiskDetail: View {
    private let stats = SystemStats.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                InfoLine(label: String(localized: "Read"), value: Format.rate(stats.diskRead), dot: .orange)
                InfoLine(label: String(localized: "Write"), value: Format.rate(stats.diskWrite), dot: .red)
                Spacer()
            }
            VerticalScroll {
                VStack(spacing: 4) {
                    ForEach(stats.volumes) { volume in
                        VolumeRow(volume: volume)
                    }
                }
            }
        }
    }
}

private struct VolumeRow: View {
    let volume: SystemStats.Volume
    @State private var hovering = false

    private var used: Double { volume.total > 0 ? Double(volume.total - volume.free) / Double(volume.total) : 0 }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: volume.id.path))
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(volume.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text("\(Format.file(volume.free)) free of \(Format.file(volume.total))")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.5))
                }
                .lineLimit(1)
                GeometryReader { proxy in
                    Capsule().fill(.white.opacity(0.1))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(used > 0.9 ? Color.red : .orange)
                                .frame(width: proxy.size.width * used)
                        }
                }
                .frame(height: 5)
            }
            if volume.ejectable {
                RowIconButton(symbol: "eject.fill", help: String(localized: "Eject")) { SystemStats.shared.eject(volume) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(hovering ? 0.09 : 0.06)))
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([volume.id]) }
            if volume.ejectable { Button("Eject") { SystemStats.shared.eject(volume) } }
        }
    }
}

// MARK: - Apps

private struct AppsDetail: View {
    @State private var stats = SystemStats.shared
    @State private var history = AppUsageHistory.shared
    /// nil: right now; otherwise the period the ranking covers.
    @AppStorage("systemAppsPeriod") private var period: UsagePeriod = .hour

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                ForEach(UsagePeriod.allCases) { item in
                    SortChip(title: item.title, selected: period == item) { period = item }
                }
                Spacer(minLength: 6)
                if period == .now {
                    SortChip(title: String(localized: "CPU"), selected: stats.appSort == .cpu) { stats.appSort = .cpu }
                    SortChip(title: String(localized: "Memory"), selected: stats.appSort == .memory) { stats.appSort = .memory }
                } else {
                    Text("Share of energy · CPU time")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.35))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            if period == .now {
                if stats.apps.isEmpty {
                    placeholder(String(localized: "Measuring…"))
                } else {
                    VerticalScroll {
                        LazyVStack(spacing: 2) {
                            ForEach(stats.apps) { usage in
                                AppRow(usage: usage, sort: stats.appSort)
                            }
                        }
                        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: stats.apps.map(\.id))
                    }
                }
            } else {
                let start = period.start
                let ranking = history.ranking(since: start)
                if ranking.isEmpty {
                    placeholder(String(localized: "Apps are measured once a minute. Check back in a few minutes."))
                } else {
                    UsageChart(values: history.timeline(since: start, slots: 48), start: start)
                    VerticalScroll {
                        LazyVStack(spacing: 2) {
                            let top = ranking.first.map { max($0.energyShare, 0.001) } ?? 1
                            ForEach(ranking) { total in
                                UsageRow(total: total, relative: total.energyShare / top)
                            }
                        }
                    }
                }
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.4))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum UsagePeriod: String, CaseIterable, Identifiable {
    case now, hour, today
    var id: String { rawValue }

    var title: String {
        switch self {
        case .now: String(localized: "Now")
        case .hour: String(localized: "Last hour")
        case .today: String(localized: "Today")
        }
    }

    var start: Date {
        switch self {
        case .now, .hour: .now.addingTimeInterval(-3600)
        case .today: Calendar.current.startOfDay(for: .now)
        }
    }
}

/// Total CPU use of all apps over the period, as thin columns; empty slots (Mac asleep, not measured yet) stay blank.
private struct UsageChart: View {
    let values: [Double]
    let start: Date

    var body: some View {
        // Scaled to the busiest slot, so quiet periods still show their shape.
        let peak = max(10, (values.max() ?? 0) * 1.08)
        VStack(spacing: 2) {
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(value < 0 ? .white.opacity(0.05) : Color.pink.opacity(0.35 + 0.55 * min(1, value / peak)))
                        .frame(height: value < 0 ? 2 : max(2, 22 * value / peak))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 22, alignment: .bottom)
            HStack {
                Text(start, format: .dateTime.hour().minute())
                Spacer()
                Text("Now")
            }
            .font(.system(size: 8.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.3))
        }
        .help(String(localized: "CPU use of all apps over time"))
    }
}

/// An app's use over the period: share of all apps' energy as a bar, and CPU time.
private struct UsageRow: View {
    let total: AppUsageHistory.Total
    let relative: Double

    private var cpuTime: String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = total.cpuSeconds >= 60 ? [.hours, .minutes] : [.seconds]
        return Duration.seconds(total.cpuSeconds).formatted(.units(allowed: units, width: .abbreviated, maximumUnitCount: 2))
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: total.id))
                .resizable()
                .frame(width: 18, height: 18)
            Text(total.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .frame(width: 110, alignment: .leading)
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.07))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.pink.opacity(0.75)).frame(width: max(3, proxy.size.width * min(1, relative)))
                    }
            }
            .frame(height: 5)
            Text(total.energy > 0 ? String(format: String(localized: "%lld%%"), Int((total.energyShare * 100).rounded())) : "")
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 34, alignment: .trailing)
            Text(cpuTime)
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 66, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.04)))
        .help(String(localized: "\(total.name): \(Int((total.energyShare * 100).rounded()))% of the energy apps used, average CPU \(Int(total.averageCPU.rounded()))% of one core"))
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: total.id)])
            }
        }
    }
}

private struct SortChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(selected ? .white : .white.opacity(0.55))
                .padding(.horizontal, 8)
                .frame(height: 18)
                .background(Capsule().fill(.white.opacity(selected ? 0.16 : 0.06)))
        }
        .buttonStyle(.plain)
    }
}

private struct AppRow: View {
    let usage: SystemStats.AppUsage
    let sort: SystemStats.AppSort
    @State private var hovering = false
    @State private var confirmForce = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: usage.id))
                .resizable()
                .frame(width: 18, height: 18)
            Text(usage.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hovering, SystemStats.shared.runningApplication(for: usage) != nil {
                RowIconButton(symbol: "xmark", help: String(localized: "Quit")) { SystemStats.shared.quit(usage, force: false) }
                Button {
                    if confirmForce {
                        SystemStats.shared.quit(usage, force: true)
                    } else {
                        confirmForce = true
                        Task {
                            try? await Task.sleep(for: .seconds(3))
                            confirmForce = false
                        }
                    }
                } label: {
                    Text(confirmForce ? String(localized: "Are you sure?") : String(localized: "Force Quit"))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(confirmForce ? .white : .red.mix(with: .white, by: 0.3))
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Capsule().fill(confirmForce ? Color.red : .red.opacity(0.18)))
                }
                .buttonStyle(.plain)
                .help("Unsaved changes will be lost")
            }
            Text(String(format: String(localized: "%@%%"),
                        usage.cpu < 10 ? String(format: "%.1f", usage.cpu) : String(Int(usage.cpu.rounded()))))
                .foregroundStyle(sort == .cpu ? (usage.cpu > 90 ? .orange : .white.opacity(0.85)) : .white.opacity(0.45))
                .frame(width: 44, alignment: .trailing)
            Text(Format.memory(usage.memory))
                .foregroundStyle(sort == .memory ? .white.opacity(0.85) : .white.opacity(0.45))
                .frame(width: 62, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(hovering ? 0.08 : 0.04)))
        .onHover { hovering = $0 }
        .contextMenu {
            if SystemStats.shared.runningApplication(for: usage) != nil {
                Button("Quit") { SystemStats.shared.quit(usage, force: false) }
                Button("Force Quit") { SystemStats.shared.quit(usage, force: true) }
                Divider()
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: usage.id)])
            }
        }
    }
}

// MARK: - Shared parts

private struct BigValue: View {
    let value: String
    let caption: String?
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption {
                Text(caption)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(tint.mix(with: .white, by: 0.4).opacity(0.8))
                    .lineLimit(1)
            }
        }
        .animation(.easeOut(duration: 0.3), value: value)
    }
}

private struct InfoLine: View {
    let label: String
    let value: String
    var dot: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let dot {
                Circle().fill(dot).frame(width: 6, height: 6)
            }
            Text(label)
                .foregroundStyle(.white.opacity(0.45))
            Spacer(minLength: 4)
            Text(value)
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
    }
}

private struct RowIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 18, height: 18)
                .background(Circle().fill(.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct GraphBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.white.opacity(0.04))
            .overlay {
                VStack(spacing: 0) {
                    ForEach(0..<3) { _ in
                        Spacer()
                        Rectangle().fill(.white.opacity(0.05)).frame(height: 0.5)
                    }
                    Spacer()
                }
            }
    }
}

/// Filled line chart; left to right, old → new.
struct Sparkline: View {
    let values: [Double]
    let scale: Double
    let tint: Color
    var filled = true

    var body: some View {
        GeometryReader { proxy in
            let points = points(in: proxy.size)
            if points.count > 1 {
                ZStack {
                    if filled {
                        Path { path in
                            path.move(to: CGPoint(x: points[0].x, y: proxy.size.height))
                            points.forEach { path.addLine(to: $0) }
                            path.addLine(to: CGPoint(x: points[points.count - 1].x, y: proxy.size.height))
                            path.closeSubpath()
                        }
                        .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)],
                                             startPoint: .top, endPoint: .bottom))
                    }
                    Path { path in
                        path.move(to: points[0])
                        points.dropFirst().forEach { path.addLine(to: $0) }
                    }
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard scale > 0 else { return [] }
        let step = size.width / CGFloat(SystemStats.historyLength - 1)
        // The newest value should sit on the right edge.
        let start = CGFloat(SystemStats.historyLength - values.count) * step
        return values.enumerated().map { index, value in
            let ratio = min(max(value / scale, 0), 1)
            return CGPoint(x: start + CGFloat(index) * step, y: size.height - 2 - CGFloat(ratio) * (size.height - 6))
        }
    }
}

// MARK: - Closed notch indicator

struct CompactCPUMeter: View {
    @State private var stats = SystemStats.shared

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "cpu")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(stats.cpu > 0.85 ? .orange : .blue.mix(with: .white, by: 0.3))
            Text(Format.percent(stats.cpu))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .contentTransition(.numericText())
        }
        .animation(.easeOut(duration: 0.3), value: stats.cpu)
    }
}

struct CompactNetworkMeter: View {
    @State private var stats = SystemStats.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: -1) {
            Text("↓ " + Format.rate(stats.download))
                .foregroundStyle(.green.mix(with: .white, by: 0.35))
            Text("↑ " + Format.rate(stats.upload))
                .foregroundStyle(.cyan.mix(with: .white, by: 0.35))
        }
        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
    }
}

// MARK: - Display

private struct DisplayDetail: View {
    @State private var brightness = ExternalBrightness.shared
    @State private var builtIn: Double?

    var body: some View {
        VerticalScroll {
            VStack(alignment: .leading, spacing: 10) {
                if let level = builtIn, let display = DisplayBrightness.builtInDisplay {
                    BrightnessRow(name: String(localized: "Built-in Display"), detail: nil, level: level) { value in
                        builtIn = value
                        DisplayBrightness.setBrightness(Float(value), of: display)
                    }
                }
                ForEach(brightness.displays) { display in
                    BrightnessRow(name: display.name, detail: detail(display), level: display.level) { value in
                        brightness.setLevel(value, for: display.id)
                    }
                }
                if builtIn == nil && brightness.displays.isEmpty && DisplayBrightness.builtInDisplay == nil {
                    Text(AppSettings.shared.externalBrightness
                         ? String(localized: "No display with adjustable brightness found")
                         : String(localized: "Turn on external display brightness in Settings › Sound & Brightness"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            }
        }
        .onAppear {
            if let display = DisplayBrightness.builtInDisplay, let level = DisplayBrightness.brightness(of: display) {
                builtIn = Double(level)
            }
        }
    }

    private func detail(_ display: ExternalBrightness.Display) -> String {
        switch display.method {
        case .ddc: display.readable ? String(localized: "Monitor brightness")
                                    : String(localized: "Monitor brightness · monitor doesn’t report its level")
        case .software: String(localized: "Software dimming")
        }
    }
}

private struct BrightnessRow: View {
    let name: String
    let detail: String?
    let level: Double
    let set: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                if let detail {
                    Text(detail)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                }
                Spacer()
                ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { preset in
                    Button { set(preset) } label: {
                        Text(verbatim: "\(Int(preset * 100))")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(abs(level - preset) < 0.02 ? 0.95 : 0.55))
                            .frame(width: 26, height: 17)
                            .background(Capsule().fill(.white.opacity(abs(level - preset) < 0.02 ? 0.18 : 0.07)))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "sun.min.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                BrightnessBar(level: level, set: set)
                Image(systemName: "sun.max.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                Text(Format.percent(level))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 36, alignment: .trailing)
            }
        }
    }
}

private struct BrightnessBar: View {
    let level: Double
    let set: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [.yellow.opacity(0.65), .yellow.mix(with: .white, by: 0.35)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, proxy.size.width * level))
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    set(min(max(value.location.x / proxy.size.width, 0), 1))
                })
        }
        .frame(height: 10)
        .animation(.easeOut(duration: 0.15), value: level)
    }
}
