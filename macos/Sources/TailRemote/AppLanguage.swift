import Foundation

@MainActor
final class AppLanguage {
    static let shared = AppLanguage()
    static let didChangeNotification = Notification.Name("TailRemoteAppLanguageDidChange")

    var overrideCode: String? {
        didSet {
            guard overrideCode != oldValue else { return }
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }

    private init() {}

    // The fork ships only zh-Hant and en and always shows zh-Hant; en fills missing keys.
    static let defaultCode = "zh-Hant"

    var resolvedCode: String {
        overrideCode ?? Self.defaultCode
    }

    func t(_ key: String, _ args: [String: String] = [:]) -> String {
        let code = resolvedCode
        let raw = Self.strings[code]?[key] ?? Self.strings["en"]?[key] ?? key
        guard !args.isEmpty else { return raw }
        var out = raw
        for (k, v) in args {
            out = out.replacingOccurrences(of: "{\(k)}", with: v)
        }
        return out
    }

    func relativeTime(from date: Date, now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        if elapsed < 60 { return t("time.justNow") }
        if elapsed < 3600 { return t("time.minAgo", ["n": "\(elapsed / 60)"]) }
        if elapsed < 86400 { return t("time.hourAgo", ["n": "\(elapsed / 3600)"]) }
        return t("time.dayAgo", ["n": "\(elapsed / 86400)"])
    }

    static func t(_ key: String, _ args: [String: String] = [:]) -> String {
        shared.t(key, args)
    }
}
