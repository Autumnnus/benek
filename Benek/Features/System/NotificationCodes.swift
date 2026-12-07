import AppKit
import SwiftUI

/// Finds the one-time code in a notification (SMS/email verification, 2FA). Only searches if the text has a hint such as "kod", "şifre",
/// "verification"; amounts, years and numbers like phone numbers are filtered out.
/// The hints are independent of the app's language: whatever language the notification arrives in, it is recognized in all supported languages.
enum CodeDetector {
    private static var cache: [Int64: String?] = [:]

    static func code(for item: NotificationMirror.Item) -> String? {
        if let cached = cache[item.id] { return cached }
        let found = code(in: [item.title, item.subtitle, item.body].joined(separator: "\n"))
        if cache.count > 200 { cache.removeAll() }
        cache[item.id] = found
        return found
    }

    /// Searched in the text with accents stripped (Turkish, English, German, French, Spanish).
    private static let hint = try! NSRegularExpression(pattern:
        #"\b(kod|code|dogrulama|verif|otp|sifre|parola|passw|pin\b|passcode|onay|2fa|giris|login|sign[- ]?in|token|guvenlik|security|one[- ]time|tek kullanimlik|authenticat|kimlik|codigo|codice|bestatigung|kennwort|anmeld|sicherheit|einmal|mot de passe|connexion|identifi|securite|usage unique|contrasena|clave|acceso|seguridad|un solo uso)"#,
        options: [.caseInsensitive])

    /// Japanese and Chinese: words are not separated by spaces and stripping accents breaks the kana ("コード" → "コート"),
    /// so they are checked in the original text, without word-boundary search.
    private static let ideographicHint = try! NSRegularExpression(pattern:
        #"(認証|確認コード|コード|ワンタイム|パスコード|暗証番号|ログイン|パスワード|验证码|验证|校验码|动态码|密码|登录|认证|驗證碼|驗證)"#)

    /// Characters that must not come right before or after the code: Latin letter, digit or underscore.
    /// In Japanese and Chinese the code sits directly attached to the text ("验证码是123456，"), so those letters count as boundaries.
    private static let patterns: [NSRegularExpression] = [
        // 123 456 / 123-456
        try! NSRegularExpression(pattern: #"(?<![\p{Latin}\d_+]|\d[.,:/ -])(\d{3})[ -](\d{3})(?![\p{Latin}\d_%]|[.,:/ -]\d)"#),
        // G-123456, 4–8 digits
        try! NSRegularExpression(pattern: #"(?<![\p{Latin}\d_+]|\d[.,:/])(?:[A-Z]{1,4}-)?(\d{4,8})(?![\p{Latin}\d_%]|[.,:/ -]\d)"#),
        // K7P2QX (mixed digits and uppercase letters)
        try! NSRegularExpression(pattern: #"(?<![\p{Latin}\d_])(?=[A-Z0-9]*\d)(?=[A-Z0-9]*[A-Z])([A-Z0-9]{5,8})(?![\p{Latin}\d_])"#),
    ]

    static func code(in text: String) -> String? {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
        let hints = hint.matches(in: folded, range: NSRange(folded.startIndex..., in: folded)).map(\.range.location)
            + ideographicHint.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range.location)
        guard !hints.isEmpty else { return nil }
        let source = text as NSString
        let range = NSRange(location: 0, length: source.length)

        for pattern in patterns {
            var best: (code: String, distance: Int)?
            for match in pattern.matches(in: text, range: range) {
                var digits = ""
                for group in 1..<match.numberOfRanges where match.range(at: group).location != NSNotFound {
                    digits += source.substring(with: match.range(at: group))
                }
                guard plausible(digits, around: match.range, in: source) else { continue }
                let distance = hints.map { abs($0 - match.range.location) }.min() ?? .max
                if best == nil || distance < best!.distance { best = (digits, distance) }
            }
            if let best { return best.code }
        }
        return nil
    }

    private static func plausible(_ code: String, around range: NSRange, in text: NSString) -> Bool {
        if code.count == 4, let year = Int(code), (1900...2099).contains(year) { return false }
        // Amounts: "1250 TL", "₺1250", "$40", "1250,00", "1250円", "1250元".
        let before = text.substring(with: NSRange(location: max(0, range.location - 2), length: min(2, range.location)))
        let afterStart = range.location + range.length
        let after = text.substring(with: NSRange(location: afterStart, length: min(4, text.length - afterStart))).lowercased()
        if before.contains(where: { "₺$€£¥￥".contains($0) }) { return false }
        if ["tl", "try", "usd", "eur", "₺", "$", "€", "円", "元", "¥", " tl", " ₺", " try", " usd", " eur", " $", " €", " 円", " 元"]
            .contains(where: { after.hasPrefix($0) }) { return false }
        return true
    }
}

/// Puts the code on the clipboard. Clipboard managers (ours included) do not record an item marked secret in history;
/// if the clipboard is still the same after two minutes, it is cleared.
enum SecureCopy {
    static func copy(_ text: String, concealed: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var types: [NSPasteboard.PasteboardType] = [.string]
        if concealed {
            types += [NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
                      NSPasteboard.PasteboardType("org.nspasteboard.TransientType")]
        }
        pasteboard.declareTypes(types, owner: nil)
        pasteboard.setString(text, forType: .string)
        for type in types.dropFirst() { pasteboard.setString("", forType: type) }
        guard concealed else { return }
        let count = pasteboard.changeCount
        Task {
            try? await Task.sleep(for: .seconds(120))
            if NSPasteboard.general.changeCount == count { NSPasteboard.general.clearContents() }
        }
    }
}

/// "482 913 ⧉" button; copies on press and shows a brief confirmation.
struct CodeCopyButton: View {
    let code: String
    var copied = false
    var compact = false
    @State private var didCopy = false
    @State private var hovering = false

    var body: some View {
        Button {
            SecureCopy.copy(code, concealed: true)
            Haptics.tap(.alignment)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { didCopy = true }
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                withAnimation(.easeOut(duration: 0.2)) { didCopy = false }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: didCopy || copied ? "checkmark" : "doc.on.doc.fill")
                    .font(.system(size: compact ? 8.5 : 9, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                Text(Self.spaced(code))
                    .font(.system(size: compact ? 11 : 12, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(.black)
            .padding(.horizontal, compact ? 7 : 9)
            .frame(height: compact ? 19 : 22)
            .background(Capsule().fill((didCopy || copied ? Color.green.mix(with: .white, by: 0.25) : .white).opacity(hovering ? 1 : 0.9)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(didCopy || copied ? String(localized: "Copied to clipboard") : String(localized: "Copy Code"))
    }

    /// 482913 → "482 913" (easy to read; the copied text has no spaces).
    static func spaced(_ code: String) -> String {
        guard code.count == 6 || code.count == 8, code.allSatisfy(\.isNumber) else { return code }
        let middle = code.index(code.startIndex, offsetBy: code.count / 2)
        return code[..<middle] + " " + code[middle...]
    }
}
