import AppKit
import SwiftUI

/// Things in a notification that can be acted on with one click, next to the one-time code: a video call to join,
/// a link, a date to put in the calendar, an address for Maps, a parcel tracking number.
/// Dates, links and addresses come from the system's data detectors, which understand every supported language;
/// tracking numbers need a hint word, in all supported languages, like one-time codes.
enum NotificationAction: Hashable {
    case join(URL)
    case link(URL)
    case date(Date)
    case address(String)
    case tracking(String)

    private static var cache: [Int64: [NotificationAction]] = [:]
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue
        | NSTextCheckingResult.CheckingType.date.rawValue | NSTextCheckingResult.CheckingType.address.rawValue)

    static func actions(for item: NotificationMirror.Item) -> [NotificationAction] {
        if let cached = cache[item.id] { return cached }
        let found = actions(in: [item.title, item.subtitle, item.body].filter { !$0.isEmpty }.joined(separator: "\n"),
                            code: CodeDetector.code(for: item), received: item.date)
        if cache.count > 200 { cache.removeAll() }
        cache[item.id] = found
        return found
    }

    /// At most two, the most useful first.
    static func actions(in text: String, code: String?, received: Date = .now) -> [NotificationAction] {
        var result: [NotificationAction] = []
        if let meeting = CalendarService.meetingURL(in: [text]) { result.append(.join(meeting)) }
        let range = NSRange(text.startIndex..., in: text)
        var link: URL?
        var date: Date?
        var address: String?
        for match in detector?.matches(in: text, range: range) ?? [] {
            switch match.resultType {
            case .link:
                if link == nil, let url = match.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") { link = url }
            case .date:
                // Only a time still ahead, within two months (not the date a message was sent, or a birthday years ago).
                if date == nil, let found = match.date, found > received, found > .now, found < .now.addingTimeInterval(60 * 86400) {
                    date = found
                }
            case .address:
                if address == nil, let range = Range(match.range, in: text) { address = String(text[range]) }
            default: break
            }
        }
        if result.isEmpty, let link { result.append(.link(link)) }
        if let tracking = trackingNumber(in: text, code: code) { result.append(.tracking(tracking)) }
        if let date { result.append(.date(date)) }
        if let address { result.append(.address(address)) }
        return Array(result.prefix(2))
    }

    /// Hint words for a shipment, accents stripped.
    private static let trackingHint = try! NSRegularExpression(pattern:
        #"\b(kargo|takip|gonderi|paket|tracking|track|shipment|shipped|parcel|package|delivery|sendung|paket|lieferung|colis|suivi|livraison|envio|paquete|seguimiento|pedido)"#,
        options: [.caseInsensitive])
    private static let trackingIdeographicHint = try! NSRegularExpression(pattern: #"(追跡|配送|配達|お届け|快递|运单|物流|單號|包裹)"#)
    private static let trackingPattern = try! NSRegularExpression(pattern: #"(?<![\p{Latin}\d_])((?=[A-Z0-9]*\d)[A-Z0-9]{10,24})(?![\p{Latin}\d_])"#)

    static func trackingNumber(in text: String, code: String?) -> String? {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
        let hinted = trackingHint.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) != nil
            || trackingIdeographicHint.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        guard hinted else { return nil }
        for match in trackingPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            let number = String(text[range])
            // Phone numbers and amounts are digits only and shorter; a code was already offered.
            if number == code || (number.allSatisfy(\.isNumber) && number.count < 11) { continue }
            return number
        }
        return nil
    }

    var symbol: String {
        switch self {
        case .join: "video.fill"
        case .link: "safari"
        case .date: "calendar.badge.plus"
        case .address: "map"
        case .tracking: "shippingbox"
        }
    }

    var title: String {
        switch self {
        case .join: String(localized: "Join")
        case .link(let url): url.host().map { $0.replacingOccurrences(of: "www.", with: "") } ?? String(localized: "Open Link")
        case .date(let date): Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        case .address: String(localized: "Maps")
        case .tracking: String(localized: "Tracking Number")
        }
    }

    var help: String {
        switch self {
        case .join: String(localized: "Join the video call")
        case .link(let url): url.absoluteString
        case .date: String(localized: "Add to Calendar")
        case .address(let address): String(localized: "Open “\(address)” in Maps")
        case .tracking(let number): String(localized: "Copy \(number)")
        }
    }

    /// Runs the action; the text to confirm it with briefly, if any.
    @discardableResult
    func perform(title: String) -> String? {
        switch self {
        case .join(let url), .link(let url):
            NSWorkspace.shared.open(url)
            return nil
        case .date(let date):
            if CalendarService.shared.addEvent(title: title, start: date, notes: nil) { return String(localized: "Added") }
            CalendarService.openCalendarApp()
            return nil
        case .address(let address):
            var components = URLComponents(string: "maps://")
            components?.queryItems = [URLQueryItem(name: "q", value: address)]
            if let url = components?.url { NSWorkspace.shared.open(url) }
            return nil
        case .tracking(let number):
            SecureCopy.copy(number, concealed: false)
            return String(localized: "Copied")
        }
    }
}

/// Small buttons for a notification's actions.
struct NotificationActionChips: View {
    let item: NotificationMirror.Item
    var compact = false

    var body: some View {
        let actions = NotificationAction.actions(for: item)
        if !actions.isEmpty {
            HStack(spacing: 4) {
                ForEach(actions, id: \.self) { action in
                    NotificationActionChip(action: action, eventTitle: item.title, compact: compact)
                }
            }
        }
    }
}

private struct NotificationActionChip: View {
    let action: NotificationAction
    let eventTitle: String
    let compact: Bool
    @State private var confirmation: String?
    @State private var hovering = false

    var body: some View {
        Button {
            Haptics.tap(.alignment)
            let text = action.perform(title: eventTitle)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { confirmation = text }
            if text != nil {
                Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.easeOut(duration: 0.2)) { confirmation = nil }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: confirmation == nil ? action.symbol : "checkmark")
                    .font(.system(size: compact ? 8.5 : 9, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                Text(Self.short(confirmation ?? action.title))
                    .font(.system(size: compact ? 10 : 10.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, compact ? 7 : 8)
            .frame(height: compact ? 19 : 22)
            .background(Capsule().fill(confirmation != nil ? Color.green.opacity(0.35) : .white.opacity(hovering ? 0.2 : 0.13)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(action.help)
    }

    private static func short(_ text: String) -> String {
        text.count > 24 ? text.prefix(23) + "…" : text
    }
}
