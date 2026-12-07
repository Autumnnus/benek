import SwiftUI

enum CostFormat {
    static func dollars(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(value >= 100 ? 0 : 2)))
    }

    static func tokens(_ value: Int) -> String {
        let number = Double(value)
        switch number {
        case 1e9...: return String(localized: "\((number / 1e9).formatted(.number.precision(.fractionLength(1))))B")
        case 1e6...: return String(localized: "\((number / 1e6).formatted(.number.precision(.fractionLength(1))))M")
        case 1e3...: return String(localized: "\((number / 1e3).formatted(.number.precision(.fractionLength(0))))K")
        default: return "\(value)"
        }
    }
}

/// AI › Spending: API-equivalent cost by day, model and project.
struct CostDetail: View {
    @State private var service = AICostService.shared

    var body: some View {
        let summary = service.summary
        VerticalScroll {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(AICostService.Range.allCases) { range in
                        Button { service.range = range } label: {
                            Text(range.title)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(service.range == range ? 0.95 : 0.55))
                                .padding(.horizontal, 8)
                                .frame(height: 18)
                                .background(Capsule().fill(.white.opacity(service.range == range ? 0.16 : 0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    if service.scanning {
                        ProgressView().controlSize(.mini)
                        Text(service.lastScan == nil ? String(localized: "Reading logs…") : String(localized: "Updating…"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CostFormat.dollars(summary.cost))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text("API equivalent · \(CostFormat.tokens(summary.tokens)) tokens")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if summary.days.count > 1 {
                            DayBars(days: summary.days)
                                .frame(height: 34)
                                .padding(.top, 4)
                        }
                    }
                    .frame(width: 150, alignment: .leading)

                    Breakdown(title: String(localized: "Models"), lines: Array(summary.models.prefix(4)), total: summary.cost)
                    Breakdown(title: String(localized: "Projects"), lines: Array(summary.projects.prefix(4)), total: summary.cost)
                }

                Text("This isn’t what you pay for your subscription; it’s what the same usage would cost at API list prices. Claude Code and Codex logs are read only on this Mac. Codex prices aren’t known, so only tokens are counted.")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.32))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.easeOut(duration: 0.2), value: service.range)
        .onAppear { service.refreshIfNeeded() }
    }
}

private struct DayBars: View {
    let days: [(day: String, cost: Double)]

    var body: some View {
        let peak = max(days.map(\.cost).max() ?? 0, 0.01)
        HStack(alignment: .bottom, spacing: days.count > 10 ? 1.5 : 3) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, entry in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(index == days.count - 1 ? Color.orange : Color.orange.opacity(0.45))
                    .frame(height: max(2, 34 * entry.cost / peak))
                    .frame(maxWidth: .infinity)
                    .help("\(entry.day): \(CostFormat.dollars(entry.cost))")
            }
        }
    }
}

private struct Breakdown: View {
    let title: String
    let lines: [AICostService.Line]
    let total: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.4))
            if lines.isEmpty {
                Text("No usage")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
            }
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(line.name)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 2)
                        Text(line.priced ? CostFormat.dollars(line.cost) : CostFormat.tokens(line.tokens))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(line.priced ? 0.75 : 0.45))
                    }
                    GeometryReader { proxy in
                        Capsule().fill(.white.opacity(0.08))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Color.orange.opacity(0.7))
                                    .frame(width: max(3, proxy.size.width * (total > 0 && line.priced ? line.cost / total : 0)))
                            }
                    }
                    .frame(height: 3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
