import SwiftUI

/// AI tab: providers on the left, overview rings or the selected provider's windows on the right.
struct AIUsagePage: View {
    @State private var service = AIUsageService.shared

    var body: some View {
        let accounts = service.listedAccounts
        HStack(spacing: 12) {
            VerticalScroll {
                VStack(spacing: 2) {
                    OverviewRow(selected: service.selected == nil) { service.selected = nil }
                    CostRow(selected: service.selected == AICostService.selectionID) {
                        service.selected = AICostService.selectionID
                    }
                    ForEach(accounts) { account in
                        AccountRow(account: account, selected: service.selected == account.id) {
                            service.selected = account.id
                        }
                    }
                }
            }
            .frame(width: 162)

            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)

            ZStack {
                if service.selected == AICostService.selectionID {
                    CostDetail()
                } else if accounts.isEmpty {
                    EmptyAIState()
                } else if let selected = service.account(service.selected) {
                    ProviderDetail(account: selected)
                } else {
                    OverviewGrid(accounts: accounts)
                }
            }
            .id(service.selected ?? "overview")
            .transition(.blurFade)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: service.selected)
        .onAppear { service.setPageVisible(true) }
        .onDisappear { service.setPageVisible(false) }
    }
}

// MARK: - Shared

/// Color by usage level: provider color → orange → red.
func usageColor(_ used: Double, tint: Color) -> Color {
    used >= 0.95 ? .red : (used >= 0.8 ? .orange : tint)
}

/// "%62" / "62%": the position of the percent sign varies by language.
func usagePercent(_ used: Double) -> String {
    String(format: String(localized: "%lld%%"), Int((used * 100).rounded()))
}

func resetText(_ date: Date?, short: Bool = false) -> String? {
    guard let date else { return nil }
    let seconds = max(0, date.timeIntervalSinceNow)
    let minutes = Int(seconds / 60)
    let days = minutes / 1440, hours = minutes % 1440 / 60, mins = minutes % 60
    let span = days > 0 ? String(localized: "\(days) d \(hours) h")
        : (hours > 0 ? String(localized: "\(hours) h \(mins) min") : String(localized: "\(max(mins, 1)) min"))
    return short ? span : String(localized: "Resets in \(span)")
}

struct ProviderBadge: View {
    let provider: AIProvider
    var size: CGFloat = 18

    var body: some View {
        Text(provider.monogram)
            .font(.system(size: size * (provider.monogram.count > 1 ? 0.36 : 0.52), weight: .heavy, design: .rounded))
            .foregroundStyle(provider == .codex ? Color.black : .white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28).fill(provider.tint.gradient))
    }
}

// MARK: - Sidebar

private struct OverviewRow: View {
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "circle.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18)
                Text("Overview")
                Spacer(minLength: 0)
            }
            .sidebarRowStyle(selected: selected, hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct CostRow: View {
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @State private var cost = AICostService.shared

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "dollarsign.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18)
                Text("Spending")
                Spacer(minLength: 0)
                if cost.lastScan != nil {
                    Text(CostFormat.dollars(cost.summary.cost))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .sidebarRowStyle(selected: selected, hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct AccountRow: View {
    let account: AIAccount
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    private let service = AIUsageService.shared
    private var provider: AIProvider { account.provider }

    var body: some View {
        let subtitle = service.subtitle(for: account)
        Button(action: action) {
            HStack(spacing: 7) {
                ProviderBadge(provider: provider)
                VStack(alignment: .leading, spacing: 0) {
                    Text(provider.name).lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 2)
                trailing
            }
            .sidebarRowStyle(selected: selected, hovering: hovering, height: subtitle == nil ? 24 : 32)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var trailing: some View {
        if service.refreshing.contains(account.id) && service.usages[account.id] == nil {
            ProgressView().controlSize(.mini)
        } else if let usage = service.usages[account.id] {
            if let primary = usage.primary, usage.balance == nil || provider != .openrouter {
                Text(usagePercent(primary.used))
                    .foregroundStyle(usageColor(primary.used, tint: .white.opacity(0.55)))
            } else if let balance = usage.balance {
                Text(balance).foregroundStyle(.white.opacity(0.55))
            }
        } else if service.errors[account.id] != nil {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange.opacity(0.8))
        }
    }
}

private extension View {
    func sidebarRowStyle(selected: Bool, hovering: Bool, height: CGFloat = 24) -> some View {
        self
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.85 : 0.6))
            .padding(.horizontal, 6)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(selected ? 0.14 : (hovering ? 0.07 : 0))))
            .contentShape(Rectangle())
    }
}

// MARK: - Overview

private struct OverviewGrid: View {
    let accounts: [AIAccount]

    var body: some View {
        HorizontalScroll {
            HStack(alignment: .top, spacing: 8) {
                ForEach(accounts) { account in
                    OverviewCard(account: account)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// When drawing previews, a plain stack instead of a scroll view (like VerticalScroll).
private struct HorizontalScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if PreviewRenderer.isRendering {
            // Drawn in an overlay so overflowing cards do not stretch the layout.
            Color.clear
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 0) { content }.fixedSize()
                }
                .clipped()
        } else {
            ScrollView(.horizontal, showsIndicators: false) { content }
        }
    }
}

private struct OverviewCard: View {
    let account: AIAccount
    @State private var hovering = false
    private let service = AIUsageService.shared
    private var provider: AIProvider { account.provider }

    var body: some View {
        let usage = service.usages[account.id]
        let subtitle = service.subtitle(for: account)
        Button { service.selected = account.id } label: {
            VStack(spacing: 5) {
                ZStack {
                    if let usage, !usage.windows.isEmpty {
                        let first = usage.windows[0]
                        Ring(value: first.used, color: usageColor(first.used, tint: provider.tint), width: 5)
                        if usage.windows.count > 1 {
                            let second = usage.windows[1]
                            Ring(value: second.used, color: usageColor(second.used, tint: provider.tint).opacity(0.7), width: 4)
                                .padding(8)
                        }
                        VStack(spacing: -1) {
                            Text(usagePercent(usage.primary?.used ?? 0))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            ProviderBadge(provider: provider, size: 11)
                        }
                    } else if let balance = usage?.balance {
                        Circle().strokeBorder(provider.tint.opacity(0.4), lineWidth: 5)
                        Text(balance)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.6)
                            .padding(8)
                    } else {
                        Circle().strokeBorder(.white.opacity(0.1), lineWidth: 5)
                        if service.refreshing.contains(account.id) {
                            ProgressView().controlSize(.small)
                        } else {
                            ProviderBadge(provider: provider, size: 20)
                        }
                    }
                }
                .frame(width: 64, height: 64)
                VStack(spacing: 0) {
                    Text(provider.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                            .truncationMode(.middle)
                    }
                }
                .lineLimit(1)
                Text(caption(usage))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(service.errors[account.id] != nil && usage == nil ? .orange.opacity(0.8) : .white.opacity(0.45))
                    .lineLimit(1)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .frame(width: 100)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(hovering ? 0.09 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.4), value: usage)
    }

    private func caption(_ usage: ProviderUsage?) -> String {
        if let usage {
            if let reset = usage.windows.first?.resetsAt, let text = resetText(reset, short: true) { return "↻ \(text)" }
            if usage.balance != nil { return String(localized: "Remaining balance") }
            return usage.plan ?? ""
        }
        return service.errors[account.id].map {
            $0 == .notConfigured ? String(localized: "Not connected")
                : ($0 == .needsPermission ? String(localized: "Needs permission")
                   : (provider == .antigravity ? String(localized: "Not running") : String(localized: "Needs refresh")))
        } ?? String(localized: "Loading…")
    }
}

/// No permission dialog is opened in the background; permission is requested only when the user asks.
private struct KeychainPermissionNote: View {
    let grant: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill").foregroundStyle(.orange)
            Text("Reading your Claude session needs keychain access. In the window that appears, choose “Always Allow”.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            PillButton(title: String(localized: "Allow"), tint: .white, text: .black, action: grant)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9).fill(.orange.opacity(0.1)))
    }
}

private struct Ring: View {
    let value: Double
    let color: Color
    let width: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.09), lineWidth: width)
            Circle()
                .trim(from: 0, to: max(0.005, min(value, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Provider details

private struct ProviderDetail: View {
    let account: AIAccount
    @State private var service = AIUsageService.shared
    private var provider: AIProvider { account.provider }

    var body: some View {
        let usage = service.usages[account.id]
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                ProviderBadge(provider: provider, size: 22)
                VStack(alignment: .leading, spacing: -1) {
                    Text(provider.name)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    if let email = usage?.account {
                        Text(email)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if let plan = usage?.plan {
                    Text(plan)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(provider.tint.mix(with: .white, by: 0.3))
                        .padding(.horizontal, 7)
                        .frame(height: 17)
                        .background(Capsule().fill(provider.tint.opacity(0.18)))
                }
                Spacer()
                if let usage {
                    Text(updatedText(usage))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                }
                IconButton(symbol: "arrow.clockwise", help: String(localized: "Refresh now"), spinning: service.refreshing.contains(account.id)) {
                    service.refresh(account)
                }
                IconButton(symbol: "arrow.up.forward", help: String(localized: "Open usage page")) {
                    NSWorkspace.shared.open(provider.dashboard)
                }
            }

            if service.errors[account.id] == .needsPermission {
                KeychainPermissionNote { service.refresh(account) }
            }
            if let error = service.errors[account.id], usage == nil {
                if error != .needsPermission {
                    Label(error == .notConfigured ? provider.setupHint : error.message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange.mix(with: .white, by: 0.3))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if let usage {
                if let error = service.errors[account.id], error != .needsPermission {
                    Text("Last refresh failed: \(error.message)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.orange.opacity(0.8))
                }
                if let balance = usage.balance {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(balance)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        if let detail = usage.balanceDetail {
                            Text(detail)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                }
                VerticalScroll {
                    VStack(spacing: 7) {
                        ForEach(usage.windows) { window in
                            WindowRow(window: window, tint: provider.tint)
                        }
                    }
                }
            } else {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func updatedText(_ usage: ProviderUsage) -> String {
        let age = usage.updatedAt.formatted(.relative(presentation: .named))
        return usage.source.map { "\($0) · \(age)" } ?? age
    }
}

private struct WindowRow: View {
    let window: UsageWindow
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text(usagePercent(window.used))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(usageColor(window.used, tint: .white))
                Spacer()
                if let reset = resetText(window.resetsAt) {
                    Text(reset)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .monospacedDigit()
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LinearGradient(colors: [usageColor(window.used, tint: tint).opacity(0.7),
                                                          usageColor(window.used, tint: tint)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, proxy.size.width * min(window.used, 1)))
                    }
            }
            .frame(height: 7)
        }
        .animation(.easeOut(duration: 0.4), value: window.used)
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    var spinning = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(spinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: spinning)
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct EmptyAIState: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.3))
            Text("No AI accounts connected")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            Text("Accounts appear here when you sign in to Claude Code, Codex, Gemini CLI, or Antigravity. Add providers that use an API key in Settings.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.35))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Closed notch

struct CompactAIMeter: View {
    @State private var service = AIUsageService.shared

    var body: some View {
        if let (provider, window) = service.meterWindow {
            ZStack {
                Ring(value: window.used, color: usageColor(window.used, tint: provider.tint), width: 2.6)
                Text(provider.monogram.prefix(1))
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(width: 18, height: 18)
        } else {
            Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
        }
    }
}

struct CompactAIMeterText: View {
    @State private var service = AIUsageService.shared

    var body: some View {
        if let (_, window) = service.meterWindow {
            VStack(alignment: .trailing, spacing: -1) {
                Text(usagePercent(window.used))
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(usageColor(window.used, tint: .white))
                if let reset = resetText(window.resetsAt, short: true) {
                    Text("↻ \(reset)")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .monospacedDigit()
            .lineLimit(1)
        }
    }
}

extension AIUsageService {
    /// Window to show on the closed notch: the fullest window of the selected provider (of the fullest account, if it has several).
    var meterWindow: (AIProvider, UsageWindow)? {
        let preferred = AIProvider(rawValue: AppSettings.shared.aiMeterProvider)
        let ranked = listedAccounts.compactMap { account in usages[account.id]?.primary.map { (account.provider, $0) } }
        return ranked.filter { $0.0 == preferred }.max { $0.1.used < $1.1.used } ?? ranked.first
    }
}
