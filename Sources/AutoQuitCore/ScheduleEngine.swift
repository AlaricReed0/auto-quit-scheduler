import Foundation

public enum ScheduleAction: Equatable, Sendable {
    case none
    case warn(dayKey: String)
    case execute(dayKey: String)
}

public enum CountdownAction: Equatable, Sendable {
    case none
    case warn
    case execute
}

public enum ScheduleEngine {
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    public static func scheduledDate(on day: Date, hour: Int, minute: Int, calendar: Calendar = .current) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)
    }

    /// Evaluates whether a scheduled rule should warn (within `warningLead` seconds before trigger),
    /// execute (at or within 5 minutes after trigger), or do nothing.
    /// Does not compensate across missed sleep windows > 5 minutes (per user scope: P1-2 excluded).
    public static func evaluate(
        rule: ScheduleRule,
        at now: Date,
        warnBeforeQuit: Bool,
        warningLead: TimeInterval = AppDefaults.warningGraceSeconds,
        calendar: Calendar = .current
    ) -> ScheduleAction {
        guard rule.isEnabled, !rule.targetApps.isEmpty else { return .none }

        let todayKey = dayKey(for: now, calendar: calendar)
        if rule.lastHandledDayKey == todayKey {
            return .none
        }

        // If snoozed, evaluate against the snoozed target date.
        if let snoozedUntil = rule.snoozedUntil {
            let delta = snoozedUntil.timeIntervalSince(now)
            if delta <= 0 && delta >= -300 {
                return .execute(dayKey: todayKey)
            }
            if warnBeforeQuit && delta > 0 && delta <= warningLead && rule.warnedForDayKey != todayKey {
                return .warn(dayKey: todayKey)
            }
            return .none
        }

        let weekday = calendar.component(.weekday, from: now)
        guard rule.repeatMode.matches(weekday: weekday),
              let triggerDate = scheduledDate(on: now, hour: rule.hour, minute: rule.minute, calendar: calendar)
        else {
            return .none
        }

        let delta = triggerDate.timeIntervalSince(now)
        // Execute if now is at or within 5 minutes past triggerDate.
        if delta <= 0 && delta >= -300 {
            return .execute(dayKey: todayKey)
        }

        // Warn 60 seconds before triggerDate.
        if warnBeforeQuit && delta > 0 && delta <= warningLead && rule.warnedForDayKey != todayKey {
            return .warn(dayKey: todayKey)
        }

        return .none
    }

    public static func evaluate(
        countdown: CountdownRule,
        at now: Date,
        warnBeforeQuit: Bool,
        warningLead: TimeInterval = AppDefaults.warningGraceSeconds
    ) -> CountdownAction {
        let remaining = countdown.remainingSeconds(at: now)
        if remaining <= 0 {
            return .execute
        }
        if warnBeforeQuit && remaining <= warningLead && !countdown.warned {
            return .warn
        }
        return .none
    }

    public static func nextTriggerDate(for rule: ScheduleRule, after now: Date, calendar: Calendar = .current) -> Date? {
        guard rule.isEnabled else { return nil }
        if let snoozed = rule.snoozedUntil, snoozed > now {
            return snoozed
        }
        let todayKey = dayKey(for: now, calendar: calendar)
        for offset in 0..<8 {
            guard let candidateDay = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let weekday = calendar.component(.weekday, from: candidateDay)
            guard rule.repeatMode.matches(weekday: weekday),
                  let candidate = scheduledDate(on: candidateDay, hour: rule.hour, minute: rule.minute, calendar: calendar)
            else { continue }
            if offset == 0 && rule.lastHandledDayKey == todayKey {
                continue
            }
            if candidate > now {
                return candidate
            }
        }
        return nil
    }
}
