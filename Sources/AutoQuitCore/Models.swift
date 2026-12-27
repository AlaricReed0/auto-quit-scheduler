import AppKit
import Foundation

public enum AppDefaults {
    public static let hoursUntilClose = 8
    public static let warningGraceSeconds: TimeInterval = 60
    public static let snoozeSeconds: TimeInterval = 600
}

public extension NSRunningApplication {
    var toggleKey: String { bundleIdentifier ?? localizedName ?? "" }
}

public enum QuitReason: String, Codable, Sendable {
    case idle
    case countdown
    case schedule

    public var displayTitle: String {
        switch self {
        case .idle: return "闲置超时"
        case .countdown: return "快速倒计时"
        case .schedule: return "定时规则"
        }
    }
}

public struct TargetAppRef: Codable, Hashable, Identifiable, Sendable {
    public var id: String { toggleKey }
    public var toggleKey: String
    public var displayName: String

    public init(toggleKey: String, displayName: String) {
        self.toggleKey = toggleKey
        self.displayName = displayName
    }
}

public struct CountdownRule: Codable, Identifiable, Equatable, Sendable {
    public var id: String { toggleKey }
    public var toggleKey: String
    public var appName: String
    public var targetDate: Date
    public var totalSeconds: TimeInterval
    public var warned: Bool

    public init(toggleKey: String, appName: String, targetDate: Date, totalSeconds: TimeInterval, warned: Bool = false) {
        self.toggleKey = toggleKey
        self.appName = appName
        self.targetDate = targetDate
        self.totalSeconds = totalSeconds
        self.warned = warned
    }

    public func remainingSeconds(at now: Date) -> TimeInterval {
        targetDate.timeIntervalSince(now)
    }
}

public enum ScheduleRepeat: Codable, Hashable, Sendable {
    case daily
    case weekdays
    case weekends
    case custom([Int]) // Calendar weekday: 1 = Sun, 2 = Mon, ..., 7 = Sat

    public var displayLabel: String {
        switch self {
        case .daily:
            return "每天"
        case .weekdays:
            return "工作日 (周一至五)"
        case .weekends:
            return "周末 (周六、日)"
        case .custom(let days):
            let names = [1: "日", 2: "一", 3: "二", 4: "三", 5: "四", 6: "五", 7: "六"]
            let sorted = Set(days).sorted()
            if sorted.isEmpty { return "不重复" }
            return "周" + sorted.compactMap { names[$0] }.joined(separator: "、")
        }
    }

    public func matches(weekday: Int) -> Bool {
        switch self {
        case .daily:
            return true
        case .weekdays:
            return (2...6).contains(weekday)
        case .weekends:
            return weekday == 1 || weekday == 7
        case .custom(let days):
            return days.contains(weekday)
        }
    }
}

public struct ScheduleRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var targetApps: [TargetAppRef]
    public var hour: Int
    public var minute: Int
    public var repeatMode: ScheduleRepeat
    public var isEnabled: Bool
    public var lastHandledDayKey: String?
    public var snoozedUntil: Date?
    public var warnedForDayKey: String?

    public init(
        id: UUID = UUID(),
        name: String = "",
        targetApps: [TargetAppRef],
        hour: Int,
        minute: Int,
        repeatMode: ScheduleRepeat = .daily,
        isEnabled: Bool = true,
        lastHandledDayKey: String? = nil,
        snoozedUntil: Date? = nil,
        warnedForDayKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.targetApps = targetApps
        self.hour = hour
        self.minute = minute
        self.repeatMode = repeatMode
        self.isEnabled = isEnabled
        self.lastHandledDayKey = lastHandledDayKey
        self.snoozedUntil = snoozedUntil
        self.warnedForDayKey = warnedForDayKey
    }

    public var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public var displayTitle: String {
        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        let appNames = targetApps.map(\.displayName).joined(separator: "、")
        return appNames.isEmpty ? "未选择应用" : appNames
    }
}

public enum QuitDecision {
    public static func shouldQuit(idle: TimeInterval, thresholdHours: Int,
                                  isFinishedLaunching: Bool, optedOut: Bool) -> Bool {
        !optedOut && isFinishedLaunching && idle > Double(thresholdHours * 3600)
    }

    public static func effectiveHours(perApp: [String: Int], key: String, global: Int) -> Int {
        perApp[key] ?? global
    }

    /// Resolves the initial `lastActive` timestamp when tracking a running app after app launch/re-attach.
    /// Preserves `savedDate` only if it belongs to the current process instance (`savedDate >= launchDate - 2s`).
    public static func initialLastActive(savedDate: Date?, launchDate: Date?, now: Date) -> Date {
        guard let savedDate, savedDate <= now else { return now }
        if let launchDate, savedDate < launchDate.addingTimeInterval(-2) {
            return now
        }
        return savedDate
    }
}

public enum IdleTime {
    private static func format(_ seconds: Int, width: Duration.UnitsFormatStyle.UnitWidth,
                               locale: Locale) -> String {
        let s = max(0, seconds)
        if s < 60 {
            return Duration.seconds(s).formatted(
                .units(allowed: [.seconds], width: width, zeroValueUnits: .show(length: 1))
                    .locale(locale))
        }
        let wholeMinutes = (s / 60) * 60
        return Duration.seconds(wholeMinutes).formatted(
            .units(allowed: [.hours, .minutes], width: width).locale(locale))
    }

    public static func short(_ seconds: Int, locale: Locale = .autoupdatingCurrent) -> String {
        format(seconds, width: .narrow, locale: locale)
    }

    public static func verbose(_ seconds: Int, locale: Locale = .autoupdatingCurrent) -> String {
        format(seconds, width: .wide, locale: locale)
    }
}

public enum AppFilter {
    public static let systemExcludedBundleIDs: Set<String> = [
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.dock",
        "com.apple.finder",
        "com.apple.coreautha",
        "com.apple.Spotlight",
        "com.apple.notificationcenterui",
        "com.apple.Siri"
    ]

    /// Returns true if the bundle path is nested inside another `.app` bundle (e.g. `.../Foo.app/Contents/.../Helper.app`).
    public static func isNestedAppBundle(path: String) -> Bool {
        let components = URL(fileURLWithPath: path).pathComponents
        guard components.count > 1 else { return false }
        return components.dropLast().contains { $0.hasSuffix(".app") }
    }

    /// Returns true if the app is a top-level `.app` under `/Applications` or `~/Applications`.
    public static func isTopLevelUserApp(path: String, userApplicationsPath: String) -> Bool {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
        return parent == "/Applications" || parent == userApplicationsPath
    }

    public static func isBlocked(
        bundleIdentifier: String?,
        bundlePath: String?,
        activationPolicy: NSApplication.ActivationPolicy,
        currentAppBundleIdentifier: String?,
        showMenuBarApps: Bool,
        hiddenBundleIDs: Set<String>,
        userApplicationsPath: String = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
    ) -> Bool {
        let bundleID = bundleIdentifier ?? ""
        if let currentAppBundleIdentifier, bundleID == currentAppBundleIdentifier {
            return true
        }
        if systemExcludedBundleIDs.contains(bundleID) {
            return true
        }
        if !bundleID.isEmpty && hiddenBundleIDs.contains(bundleID) {
            return true
        }
        if let path = bundlePath {
            if path.hasPrefix("/System/Library/") {
                return true
            }
            if isNestedAppBundle(path: path) {
                return true
            }
        }
        if activationPolicy == .regular {
            return false
        }
        if showMenuBarApps && activationPolicy == .accessory {
            if bundleID.hasPrefix("com.apple.") {
                return true
            }
            if let path = bundlePath, isTopLevelUserApp(path: path, userApplicationsPath: userApplicationsPath) {
                return false
            }
        }
        return true
    }
}
