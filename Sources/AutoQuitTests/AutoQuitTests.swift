import AppKit
import AutoQuitCore
import Foundation

private var passed = 0
private var failed = 0

private func check(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    if condition() {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL [\(file):\(line)] \(message)\n", stderr)
    }
}

private func checkEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ message: String, file: String = #fileID, line: Int = #line) {
    if lhs == rhs {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL [\(file):\(line)] \(message) — got \(lhs), expected \(rhs)\n", stderr)
    }
}

@main
struct AutoQuitTestRunner {
    static func main() {
        testIdleThresholdBoundary()
        testOptOutAndLaunchState()
        testEffectiveHours()
        testIdleTimeFormatting()
        testCountdownLifecycle()
        testScheduleDailyAndDedup()
        testScheduleWeekdays()
        testScheduleSnooze()
        testSkipScheduleToday()
        testUpdateCheckerVersionComparison()
        testAppFilter()
        testInitialLastActivePersistence()

        print("AutoQuitTestRunner: \(passed) passed, \(failed) failed")
        if failed > 0 {
            exit(1)
        }

        if CommandLine.arguments.contains("--e2e-calculator") {
            runLiveCalculatorE2E()
        }
    }

    static func runLiveCalculatorE2E() {
        let calcBundleID = "com.apple.calculator"
        let manager = RunningAppsManager()
        manager.warnBeforeQuit = false
        manager.forceQuit = false

        // 1. Ensure Calculator is running
        if NSRunningApplication.runningApplications(withBundleIdentifier: calcBundleID).isEmpty {
            let url = URL(fileURLWithPath: "/System/Applications/Calculator.app")
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            let sem = DispatchSemaphore(value: 0)
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in sem.signal() }
            _ = sem.wait(timeout: .now() + 5)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        }
        manager.tick()
        guard let calcApp = manager.runningApps.keys.first(where: { $0.bundleIdentifier == calcBundleID }) else {
            fputs("E2E FAIL: Calculator.app not tracked by RunningAppsManager\n", stderr)
            exit(1)
        }

        // 2. Test CountdownRule live graceful quit
        manager.countdowns[calcBundleID] = CountdownRule(
            toggleKey: calcBundleID,
            appName: "Calculator",
            targetDate: Date().addingTimeInterval(-1),
            totalSeconds: 60,
            warned: true
        )
        manager.tick()
        RunLoop.current.run(until: Date().addingTimeInterval(2.0))
        let aliveAfterCountdown = !NSRunningApplication.runningApplications(withBundleIdentifier: calcBundleID).isEmpty
        if aliveAfterCountdown || !calcApp.isTerminated {
            fputs("E2E FAIL: Calculator.app did not quit via CountdownRule\n", stderr)
            exit(1)
        }
        print("E2E PASS [1/2]: CountdownRule gracefully quit Calculator.app")

        // 3. Re-open Calculator and test ScheduleRule live graceful quit
        let sem2 = DispatchSemaphore(value: 0)
        let config2 = NSWorkspace.OpenConfiguration()
        config2.activates = false
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Calculator.app"), configuration: config2) { _, _ in sem2.signal() }
        _ = sem2.wait(timeout: .now() + 5)
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        manager.tick()

        let nowComps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let rule = ScheduleRule(
            name: "E2E Test",
            targetApps: [TargetAppRef(toggleKey: calcBundleID, displayName: "Calculator")],
            hour: nowComps.hour ?? 0,
            minute: nowComps.minute ?? 0,
            repeatMode: .daily,
            isEnabled: true
        )
        manager.schedules = [rule]
        manager.tick()
        RunLoop.current.run(until: Date().addingTimeInterval(2.0))
        let aliveAfterSchedule = !NSRunningApplication.runningApplications(withBundleIdentifier: calcBundleID).isEmpty
        if aliveAfterSchedule {
            fputs("E2E FAIL: Calculator.app did not quit via ScheduleRule\n", stderr)
            exit(1)
        }
        // Clean up test schedule from UserDefaults
        manager.schedules = []
        print("E2E PASS [2/2]: ScheduleRule gracefully quit Calculator.app")
    }

    static func testIdleThresholdBoundary() {
        let hours = 8
        let threshold = Double(hours * 3600)
        check(!QuitDecision.shouldQuit(idle: threshold - 1, thresholdHours: hours, isFinishedLaunching: true, optedOut: false),
              "threshold - 1 should not quit")
        check(!QuitDecision.shouldQuit(idle: threshold, thresholdHours: hours, isFinishedLaunching: true, optedOut: false),
              "exact threshold should not quit (strict >)")
        check(QuitDecision.shouldQuit(idle: threshold + 1, thresholdHours: hours, isFinishedLaunching: true, optedOut: false),
              "threshold + 1 should quit")
    }

    static func testOptOutAndLaunchState() {
        let over = Double(8 * 3600) + 60
        check(!QuitDecision.shouldQuit(idle: over, thresholdHours: 8, isFinishedLaunching: true, optedOut: true),
              "opted-out app must never quit")
        check(!QuitDecision.shouldQuit(idle: over, thresholdHours: 8, isFinishedLaunching: false, optedOut: false),
              "unlaunched app must never quit")
    }

    static func testEffectiveHours() {
        checkEqual(QuitDecision.effectiveHours(perApp: ["com.x": 4], key: "com.x", global: 8), 4, "per-app override")
        checkEqual(QuitDecision.effectiveHours(perApp: [:], key: "com.x", global: 8), 8, "global fallback")
        checkEqual(QuitDecision.effectiveHours(perApp: ["com.y": 4], key: "com.x", global: 8), 8, "other key fallback")
    }

    static func testIdleTimeFormatting() {
        let en = Locale(identifier: "en_US")
        checkEqual(IdleTime.short(0, locale: en), "0s", "short 0s")
        checkEqual(IdleTime.short(59, locale: en), "59s", "short 59s")
        checkEqual(IdleTime.short(60, locale: en), "1m", "short 1m")
        checkEqual(IdleTime.short(3600, locale: en), "1h", "short 1h")
        checkEqual(IdleTime.short(3661, locale: en), "1h 1m", "short 1h 1m")
        checkEqual(IdleTime.short(-100, locale: en), "0s", "short negative")

        checkEqual(IdleTime.verbose(0, locale: en), "0 seconds", "verbose 0s")
        checkEqual(IdleTime.verbose(59, locale: en), "59 seconds", "verbose 59s")
        checkEqual(IdleTime.verbose(60, locale: en), "1 minute", "verbose 1m")
        checkEqual(IdleTime.verbose(3600, locale: en), "1 hour", "verbose 1h")
    }

    static func testCountdownLifecycle() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var rule = CountdownRule(
            toggleKey: "com.apple.Safari",
            appName: "Safari",
            targetDate: base.addingTimeInterval(1800),
            totalSeconds: 1800,
            warned: false
        )

        checkEqual(ScheduleEngine.evaluate(countdown: rule, at: base.addingTimeInterval(1680), warnBeforeQuit: true),
                   .none, "2m before should be none")
        checkEqual(ScheduleEngine.evaluate(countdown: rule, at: base.addingTimeInterval(1750), warnBeforeQuit: true),
                   .warn, "50s before should warn")

        rule.warned = true
        checkEqual(ScheduleEngine.evaluate(countdown: rule, at: base.addingTimeInterval(1760), warnBeforeQuit: true),
                   .none, "already warned should not re-warn")
        checkEqual(ScheduleEngine.evaluate(countdown: rule, at: base.addingTimeInterval(1800), warnBeforeQuit: true),
                   .execute, "at target should execute")
    }

    static func testScheduleDailyAndDedup() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!

        let targetApp = TargetAppRef(toggleKey: "com.apple.Safari", displayName: "Safari")
        var rule = ScheduleRule(
            name: "Nightly",
            targetApps: [targetApp],
            hour: 23,
            minute: 0,
            repeatMode: .daily,
            isEnabled: true
        )

        let beforeWarn = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 22, minute: 58, second: 0))!
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: beforeWarn, warnBeforeQuit: true, calendar: cal), .none, "before warn")

        let warnTime = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 22, minute: 59, second: 15))!
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: warnTime, warnBeforeQuit: true, calendar: cal),
                   .warn(dayKey: "2026-12-26"), "within 60s should warn")

        rule.warnedForDayKey = "2026-12-26"
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: warnTime.addingTimeInterval(10), warnBeforeQuit: true, calendar: cal),
                   .none, "already warned today")

        let execTime = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 23, minute: 0, second: 5))!
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: execTime, warnBeforeQuit: true, calendar: cal),
                   .execute(dayKey: "2026-12-26"), "at 23:00 should execute")

        rule.lastHandledDayKey = "2026-12-26"
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: execTime.addingTimeInterval(30), warnBeforeQuit: true, calendar: cal),
                   .none, "same-day deduplication")
    }

    static func testScheduleWeekdays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!

        let targetApp = TargetAppRef(toggleKey: "com.apple.Safari", displayName: "Safari")
        let rule = ScheduleRule(
            targetApps: [targetApp],
            hour: 18,
            minute: 30,
            repeatMode: .weekdays,
            isEnabled: true
        )

        let saturdayExec = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 18, minute: 30, second: 0))!
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: saturdayExec, warnBeforeQuit: true, calendar: cal), .none, "weekdays skips Saturday")

        let mondayExec = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 18, minute: 30, second: 0))!
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: mondayExec, warnBeforeQuit: true, calendar: cal),
                   .execute(dayKey: "2026-12-28"), "weekdays runs Monday")
    }

    static func testScheduleSnooze() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!

        let targetApp = TargetAppRef(toggleKey: "com.apple.Safari", displayName: "Safari")
        let execTime = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 23, minute: 0, second: 0))!
        let snoozeTarget = execTime.addingTimeInterval(600)

        let rule = ScheduleRule(
            targetApps: [targetApp],
            hour: 23,
            minute: 0,
            repeatMode: .daily,
            isEnabled: true,
            snoozedUntil: snoozeTarget
        )

        checkEqual(ScheduleEngine.evaluate(rule: rule, at: execTime, warnBeforeQuit: true, calendar: cal), .none, "snoozed skips original time")
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: snoozeTarget.addingTimeInterval(-45), warnBeforeQuit: true, calendar: cal),
                   .warn(dayKey: "2026-12-26"), "warns 45s before snooze target")
        checkEqual(ScheduleEngine.evaluate(rule: rule, at: snoozeTarget, warnBeforeQuit: true, calendar: cal),
                   .execute(dayKey: "2026-12-26"), "executes at snooze target")
    }

    static func testSkipScheduleToday() {
        let manager = RunningAppsManager()
        let nowComps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let rule = ScheduleRule(
            name: "SkipTest",
            targetApps: [TargetAppRef(toggleKey: "com.example.App", displayName: "App")],
            hour: nowComps.hour ?? 23,
            minute: nowComps.minute ?? 0,
            repeatMode: .daily,
            isEnabled: true
        )
        manager.schedules = [rule]
        manager.skipScheduleToday(id: rule.id)
        let skipped = manager.schedules.first!
        checkEqual(skipped.lastHandledDayKey, ScheduleEngine.dayKey(for: Date()), "skipScheduleToday marks today handled")
        checkEqual(ScheduleEngine.evaluate(rule: skipped, at: Date(), warnBeforeQuit: true), .none, "skipped rule does not fire today")
        manager.schedules = []
    }

    static func testUpdateCheckerVersionComparison() {
        check(UpdateChecker.isVersion("v1.2.3", newerThan: "1.2.2"), "v1.2.3 > 1.2.2")
        check(UpdateChecker.isVersion("1.3.0", newerThan: "1.2.9"), "1.3.0 > 1.2.9")
        check(!UpdateChecker.isVersion("v1.2.2", newerThan: "1.2.2"), "equal version not newer")
        check(!UpdateChecker.isVersion("1.2.1", newerThan: "1.2.2"), "older version not newer")
        checkEqual(
            UpdateChecker.extractTag(from: URL(string: "https://github.com/AlaricReed0/auto-quit-scheduler/releases/tag/v1.2.3")!),
            "v1.2.3",
            "extractTag parses redirected release tag"
        )
        checkEqual(
            UpdateChecker.extractTag(from: URL(string: "https://github.com/AlaricReed0/auto-quit-scheduler/releases")!),
            nil,
            "extractTag returns nil when no release exists"
        )
    }

    static func testAppFilter() {
        let userApps = "/Users/test/Applications"

        check(AppFilter.isNestedAppBundle(path: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app"),
              "Chrome Helper should be detected as nested")
        check(AppFilter.isNestedAppBundle(path: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx.app/Contents/Frameworks/WeChatAppEx Helper.app"),
              "WeChatAppEx Helper should be detected as nested")
        check(!AppFilter.isNestedAppBundle(path: "/Applications/WeChat.app"),
              "Top-level WeChat.app is not nested")

        // Nested accessory helper under /Applications must be blocked
        check(AppFilter.isBlocked(
            bundleIdentifier: "com.tencent.WeChatAppEx.Helper",
            bundlePath: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx Helper.app",
            activationPolicy: .accessory,
            currentAppBundleIdentifier: "com.local.AutoQuitScheduler",
            showMenuBarApps: true,
            hiddenBundleIDs: [],
            userApplicationsPath: userApps
        ), "Nested helper under /Applications must be blocked")

        // Top-level third-party menu bar app should be allowed when showMenuBarApps = true
        check(!AppFilter.isBlocked(
            bundleIdentifier: "com.runningwithcrayons.Alfred",
            bundlePath: "/Applications/Alfred 5.app",
            activationPolicy: .accessory,
            currentAppBundleIdentifier: "com.local.AutoQuitScheduler",
            showMenuBarApps: true,
            hiddenBundleIDs: [],
            userApplicationsPath: userApps
        ), "Top-level Alfred should be allowed when showMenuBarApps is true")

        // Hidden by user must be blocked even if regular app
        check(AppFilter.isBlocked(
            bundleIdentifier: "com.runningwithcrayons.Alfred",
            bundlePath: "/Applications/Alfred 5.app",
            activationPolicy: .regular,
            currentAppBundleIdentifier: "com.local.AutoQuitScheduler",
            showMenuBarApps: true,
            hiddenBundleIDs: ["com.runningwithcrayons.Alfred"],
            userApplicationsPath: userApps
        ), "User-hidden app must be blocked")

        // /System/Library/ component must be blocked regardless of activationPolicy
        check(AppFilter.isBlocked(
            bundleIdentifier: "com.apple.CalendarNotification",
            bundlePath: "/System/Library/PrivateFrameworks/CalendarNotification.framework/Versions/A/XPCServices/CalNCService.app",
            activationPolicy: .accessory,
            currentAppBundleIdentifier: "com.local.AutoQuitScheduler",
            showMenuBarApps: true,
            hiddenBundleIDs: [],
            userApplicationsPath: userApps
        ), "System/Library component must be blocked")
    }

    static func testInitialLastActivePersistence() {
        let now = Date(timeIntervalSince1970: 1_700_010_000)
        let launch = now.addingTimeInterval(-7200) // launched 2h ago
        let savedSameRun = now.addingTimeInterval(-1800) // active 30m ago (after launch)
        let savedOldRun = now.addingTimeInterval(-10800) // active 3h ago (before launch)
        let futureSaved = now.addingTimeInterval(300)

        checkEqual(QuitDecision.initialLastActive(savedDate: savedSameRun, launchDate: launch, now: now),
                   savedSameRun, "preserves savedDate from same running instance")
        checkEqual(QuitDecision.initialLastActive(savedDate: savedOldRun, launchDate: launch, now: now),
                   now, "resets to now when app relaunched after savedDate")
        checkEqual(QuitDecision.initialLastActive(savedDate: nil, launchDate: launch, now: now),
                   now, "uses now when no savedDate")
        checkEqual(QuitDecision.initialLastActive(savedDate: futureSaved, launchDate: launch, now: now),
                   now, "guards against future savedDate")
    }
}
