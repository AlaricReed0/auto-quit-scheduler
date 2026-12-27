import AppKit
import IOKit
import IOKit.pwr_mgt
import os
import ServiceManagement
import SwiftUI
import UserNotifications

public final class RunningAppsManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published public var runningApps: [NSRunningApplication: Date] = [:]
    @Published public var lastFrontmostApp: NSRunningApplication?
    @Published public var menuBarCountdownText: String?

    @AppStorage("hoursUntilClose") public var hoursUntilClose: Int = AppDefaults.hoursUntilClose
    @AppStorage("forceQuit") public var forceQuit: Bool = false
    @AppStorage("skipBusyApps") public var skipBusyApps: Bool = true
    @AppStorage("warnBeforeQuit") public var warnBeforeQuit: Bool = true
    @AppStorage("showMenuBarApps") public var showMenuBarApps: Bool = true {
        didSet { refreshRunningApps(at: Date()) }
    }

    @Published public var toggleStatus: [String: Bool] = [:] {
        didSet { saveToggleStatus() }
    }
    @Published public var perAppHours: [String: Int] = [:] {
        didSet { savePerAppHours() }
    }
    @Published public var countdowns: [String: CountdownRule] = [:] {
        didSet { saveCountdowns() }
    }
    @Published public var schedules: [ScheduleRule] = [] {
        didSet { saveSchedules() }
    }
    @Published public var hiddenApps: [String: String] = [:] {
        didSet { saveHiddenApps() }
    }

    @AppStorage("com.AutoQuit.toggleStatus") private var toggleStatusData: Data = Data()
    @AppStorage("com.AutoQuit.perAppHours") private var perAppHoursData: Data = Data()
    @AppStorage("com.AutoQuit.countdowns") private var countdownsData: Data = Data()
    @AppStorage("com.AutoQuit.schedules") private var schedulesData: Data = Data()
    @AppStorage("com.AutoQuit.hiddenApps") private var hiddenAppsData: Data = Data()
    @AppStorage("com.AutoQuit.lastActiveDates") private var lastActiveDatesData: Data = Data()

    private var persistedLastActive: [String: Date] = [:]
    private var lastActiveDirty = false

    private var timer: Timer?
    private var deactivateToken: NSObjectProtocol?
    private var activateToken: NSObjectProtocol?
    private var terminateToken: NSObjectProtocol?
    private var lastChecked = Date.distantPast

    private var warnedIdleAt: [pid_t: Date] = [:]
    private var notificationAuthChecked = false
    private var notificationsDenied = false

    private static let warningCategory = "AUTOQUIT_WARNING"
    private static let actionSnooze10m = "SNOOZE_10M"
    private static let actionCancelOnce = "CANCEL_ONCE"
    private static let actionQuitNow = "QUIT_NOW"

    private let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.local.AutoQuitScheduler",
        category: "RunningAppsManager"
    )

    private var hasAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public override init() {
        super.init()
        syncAllPersistedState()
        addCurrentRunningApps()
        if let front = NSWorkspace.shared.frontmostApplication, !isBlockedApp(front) {
            lastFrontmostApp = front
        }

        let center = NSWorkspace.shared.notificationCenter
        deactivateToken = center.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            if !self.isBlockedApp(app) {
                self.recordActive(app, at: Date())
            }
        }

        activateToken = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            if !self.isBlockedApp(app) {
                if app.activationPolicy == .regular {
                    self.lastFrontmostApp = app
                }
                self.recordActive(app, at: Date())
            }
        }

        terminateToken = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.saveLastActiveDatesIfNeeded()
        }

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let hasOpenWindow = NSApplication.shared.windows.contains { $0.isKeyWindow || $0.isMainWindow }
            let hasActiveCountdowns = !self.countdowns.isEmpty
            let hasPendingIdleWarn = !self.warnedIdleAt.isEmpty
            let checkInterval: TimeInterval = (hasOpenWindow || hasActiveCountdowns || hasPendingIdleWarn) ? 1.0 : 15.0

            if Date().timeIntervalSince(self.lastChecked) >= checkInterval {
                self.tick()
            }
        }
    }

    deinit {
        timer?.invalidate()
        let center = NSWorkspace.shared.notificationCenter
        if let deactivateToken { center.removeObserver(deactivateToken) }
        if let activateToken { center.removeObserver(activateToken) }
        if let terminateToken { NotificationCenter.default.removeObserver(terminateToken) }
    }

    // MARK: - Persistence

    private func syncAllPersistedState() {
        if !toggleStatusData.isEmpty,
           let decoded = try? JSONDecoder().decode([String: Bool].self, from: toggleStatusData) {
            toggleStatus = decoded
        }
        if !perAppHoursData.isEmpty,
           let decoded = try? JSONDecoder().decode([String: Int].self, from: perAppHoursData) {
            perAppHours = decoded
        }
        if !countdownsData.isEmpty,
           let decoded = try? JSONDecoder().decode([String: CountdownRule].self, from: countdownsData) {
            countdowns = decoded
        }
        if !schedulesData.isEmpty,
           let decoded = try? JSONDecoder().decode([ScheduleRule].self, from: schedulesData) {
            schedules = decoded
        }
        if !hiddenAppsData.isEmpty,
           let decoded = try? JSONDecoder().decode([String: String].self, from: hiddenAppsData) {
            hiddenApps = decoded
        }
        if !lastActiveDatesData.isEmpty,
           let decoded = try? JSONDecoder().decode([String: Date].self, from: lastActiveDatesData) {
            persistedLastActive = decoded
        }
    }

    private func saveToggleStatus() {
        if let data = try? JSONEncoder().encode(toggleStatus) { toggleStatusData = data }
    }

    private func savePerAppHours() {
        if let data = try? JSONEncoder().encode(perAppHours) { perAppHoursData = data }
    }

    private func saveCountdowns() {
        if let data = try? JSONEncoder().encode(countdowns) { countdownsData = data }
    }

    private func saveSchedules() {
        if let data = try? JSONEncoder().encode(schedules) { schedulesData = data }
    }

    private func saveHiddenApps() {
        if let data = try? JSONEncoder().encode(hiddenApps) { hiddenAppsData = data }
    }

    private func recordActive(_ app: NSRunningApplication, at date: Date) {
        runningApps[app] = date
        let key = app.toggleKey
        if !key.isEmpty {
            persistedLastActive[key] = date
            lastActiveDirty = true
        }
    }

    private func saveLastActiveDatesIfNeeded() {
        guard lastActiveDirty else { return }
        if let data = try? JSONEncoder().encode(persistedLastActive) {
            lastActiveDatesData = data
            lastActiveDirty = false
        }
    }

    public func resetIdleTimer(for app: NSRunningApplication) {
        recordActive(app, at: Date())
        warnedIdleAt[app.processIdentifier] = nil
        saveLastActiveDatesIfNeeded()
    }

    public func hideApp(_ app: NSRunningApplication) {
        let key = app.toggleKey
        guard !key.isEmpty else { return }
        hiddenApps[key] = app.localizedName ?? key
        countdowns.removeValue(forKey: key)
        runningApps[app] = nil
        warnedIdleAt[app.processIdentifier] = nil
        persistedLastActive.removeValue(forKey: key)
        lastActiveDirty = true
        saveLastActiveDatesIfNeeded()
        refreshRunningApps(at: Date())
    }

    public func unhideApp(key: String) {
        hiddenApps.removeValue(forKey: key)
        refreshRunningApps(at: Date())
    }

    // MARK: - Public Controls

    public func effectiveHours(for app: NSRunningApplication) -> Int {
        QuitDecision.effectiveHours(perApp: perAppHours, key: app.toggleKey, global: hoursUntilClose)
    }

    public func willAutoQuit(_ app: NSRunningApplication) -> Bool {
        if let explicit = toggleStatus[app.toggleKey] ?? toggleStatus[app.localizedName ?? ""] {
            return explicit
        }
        // Third-party menu bar (.accessory) apps are excluded by default so background utilities are never auto-killed unexpectedly.
        return app.activationPolicy != .accessory
    }

    public func isExcludedFromIdle(_ app: NSRunningApplication) -> Bool {
        !willAutoQuit(app)
    }

    public func skipScheduleToday(id: UUID) {
        guard let idx = schedules.firstIndex(where: { $0.id == id }) else { return }
        schedules[idx].lastHandledDayKey = ScheduleEngine.dayKey(for: Date())
        schedules[idx].snoozedUntil = nil
        schedules[idx].warnedForDayKey = nil
    }

    public func sendTestNotification(completion: @escaping (String) -> Void) {
        guard hasAppBundle else {
            completion("当前未以 .app 方式运行，无法发送系统通知")
            return
        }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.notificationAuthChecked = true
                if let error {
                    completion("授权失败：\(error.localizedDescription)")
                    return
                }
                guard granted else {
                    self?.notificationsDenied = true
                    completion("通知权限未开启，请前往「系统设置 -> 通知 -> AutoQuit Scheduler」允许通知")
                    return
                }
                self?.notificationsDenied = false
                let content = UNMutableNotificationContent()
                content.title = "AutoQuit Scheduler 测试通知"
                content.body = "通知权限正常！实际关闭前 60 秒您将看到此提醒（支持推迟 10 分钟 / 取消本次）。"
                content.sound = .default
                content.categoryIdentifier = Self.warningCategory
                let req = UNNotificationRequest(identifier: "TEST-\(UUID().uuidString)", content: content, trigger: nil)
                center.add(req) { addErr in
                    DispatchQueue.main.async {
                        if let addErr {
                            completion("发送失败：\(addErr.localizedDescription)")
                        } else {
                            completion("已发送测试通知，请查看右上角横幅")
                        }
                    }
                }
            }
        }
    }

    public func startCountdown(for app: NSRunningApplication, minutes: Int) {
        let key = app.toggleKey
        guard !key.isEmpty, minutes > 0 else { return }
        let seconds = TimeInterval(minutes * 60)
        let rule = CountdownRule(
            toggleKey: key,
            appName: app.localizedName ?? key,
            targetDate: Date().addingTimeInterval(seconds),
            totalSeconds: seconds,
            warned: false
        )
        countdowns[key] = rule
        log.notice("Started \(minutes)m countdown for \(rule.appName, privacy: .public)")
    }

    public func cancelCountdown(forKey key: String) {
        countdowns.removeValue(forKey: key)
    }

    public func snoozeCountdown(forKey key: String, extraSeconds: TimeInterval = AppDefaults.snoozeSeconds) {
        guard var rule = countdowns[key] else { return }
        let base = max(Date(), rule.targetDate)
        rule.targetDate = base.addingTimeInterval(extraSeconds)
        rule.warned = false
        countdowns[key] = rule
    }

    public func addSchedule(_ rule: ScheduleRule) {
        schedules.append(rule)
    }

    public func updateSchedule(_ rule: ScheduleRule) {
        if let idx = schedules.firstIndex(where: { $0.id == rule.id }) {
            schedules[idx] = rule
        }
    }

    public func deleteSchedule(id: UUID) {
        schedules.removeAll { $0.id == id }
    }

    public func availableAppsToSchedule() -> [TargetAppRef] {
        var map: [String: TargetAppRef] = [:]

        for app in runningApps.keys where !isBlockedApp(app) {
            let key = app.toggleKey
            if !key.isEmpty {
                map[key] = TargetAppRef(toggleKey: key, displayName: app.localizedName ?? key)
            }
        }

        let fm = FileManager.default
        let appDirs = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        for dir in appDirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for url in items where url.pathExtension == "app" {
                guard let bundle = Bundle(url: url),
                      let bundleID = bundle.bundleIdentifier
                else { continue }
                if bundleID == Bundle.main.bundleIdentifier { continue }
                if hiddenApps[bundleID] != nil { continue }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                if map[bundleID] == nil {
                    map[bundleID] = TargetAppRef(toggleKey: bundleID, displayName: name)
                }
            }
        }

        return map.values.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    // MARK: - Core Engine Tick

    public func tick() {
        let now = Date()
        lastChecked = now

        refreshRunningApps(at: now)
        evaluateCountdowns(at: now)
        evaluateSchedules(at: now)
        evaluateIdleApps(at: now)
        saveLastActiveDatesIfNeeded()

        if let nearest = countdowns.values.min(by: { $0.targetDate < $1.targetDate }) {
            let rem = max(0, Int(nearest.targetDate.timeIntervalSince(now)))
            menuBarCountdownText = IdleTime.short(rem)
        } else {
            menuBarCountdownText = nil
        }
    }

    private func isBlockedApp(_ app: NSRunningApplication) -> Bool {
        AppFilter.isBlocked(
            bundleIdentifier: app.bundleIdentifier,
            bundlePath: app.bundleURL?.path,
            activationPolicy: app.activationPolicy,
            currentAppBundleIdentifier: Bundle.main.bundleIdentifier,
            showMenuBarApps: showMenuBarApps,
            hiddenBundleIDs: Set(hiddenApps.keys)
        )
    }

    private func addCurrentRunningApps() {
        let now = Date()
        for app in NSWorkspace.shared.runningApplications where !isBlockedApp(app) && runningApps[app] == nil {
            let key = app.toggleKey
            let resolved = QuitDecision.initialLastActive(
                savedDate: key.isEmpty ? nil : persistedLastActive[key],
                launchDate: app.launchDate,
                now: now
            )
            runningApps[app] = resolved
            if !key.isEmpty, persistedLastActive[key] != resolved {
                persistedLastActive[key] = resolved
                lastActiveDirty = true
            }
        }
    }

    private func refreshRunningApps(at now: Date) {
        let workspace = NSWorkspace.shared
        let running = Set(workspace.runningApplications)
        runningApps = runningApps.filter { running.contains($0.key) }

        let runningPIDs = Set(running.map(\.processIdentifier))
        warnedIdleAt = warnedIdleAt.filter { runningPIDs.contains($0.key) }

        // Prune countdowns and stale persisted idle timestamps for apps that are no longer running.
        let runningKeys = Set(running.map(\.toggleKey))
        for key in Array(countdowns.keys) where !runningKeys.contains(key) {
            countdowns.removeValue(forKey: key)
        }
        for key in Array(persistedLastActive.keys) where !runningKeys.contains(key) {
            persistedLastActive.removeValue(forKey: key)
            lastActiveDirty = true
        }

        for app in runningApps.keys.filter({ isBlockedApp($0) }) {
            runningApps[app] = nil
        }

        if let activeApp = workspace.frontmostApplication, !isBlockedApp(activeApp) {
            recordActive(activeApp, at: now)
            if activeApp.activationPolicy == .regular {
                lastFrontmostApp = activeApp
            }
        }

        addCurrentRunningApps()
    }

    private func busyPIDs() -> Set<pid_t> {
        var assertionsRef: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&assertionsRef) == kIOReturnSuccess,
              let byProcess = assertionsRef?.takeRetainedValue() as? [Int: [[String: Any]]]
        else { return [] }
        let busyTypes: Set<String> = [
            kIOPMAssertionTypePreventUserIdleSystemSleep,
            kIOPMAssertionTypePreventSystemSleep,
            kIOPMAssertionTypePreventUserIdleDisplaySleep
        ]
        return Set(byProcess.compactMap { pid, list in
            list.contains { ($0[kIOPMAssertionTypeKey] as? String).map(busyTypes.contains) ?? false }
                ? pid_t(pid) : nil
        })
    }

    private func performQuit(_ app: NSRunningApplication, reason: QuitReason) -> Bool {
        let ok = forceQuit ? app.forceTerminate() : app.terminate()
        if ok {
            runningApps[app] = nil
            warnedIdleAt[app.processIdentifier] = nil
            log.notice("Quit \(app.localizedName ?? "?", privacy: .public) [\(reason.rawValue, privacy: .public)]")
        } else {
            log.error("Quit FAILED for \(app.localizedName ?? "?", privacy: .public) [\(reason.rawValue, privacy: .public)]")
        }
        return ok
    }

    // MARK: - Countdown Evaluation

    private func evaluateCountdowns(at now: Date) {
        for (key, var rule) in countdowns {
            guard let app = runningApps.keys.first(where: { $0.toggleKey == key }) else {
                countdowns.removeValue(forKey: key)
                continue
            }
            let action = ScheduleEngine.evaluate(countdown: rule, at: now, warnBeforeQuit: warnBeforeQuit && !notificationsDenied)
            switch action {
            case .none:
                break
            case .warn:
                rule.warned = true
                countdowns[key] = rule
                sendWarningNotification(
                    appName: rule.appName,
                    toggleKey: key,
                    pid: app.processIdentifier,
                    reason: .countdown,
                    ruleID: nil
                )
            case .execute:
                if performQuit(app, reason: .countdown) {
                    countdowns.removeValue(forKey: key)
                }
            }
        }
    }

    // MARK: - Schedule Evaluation

    private func evaluateSchedules(at now: Date) {
        for index in schedules.indices {
            var rule = schedules[index]
            let action = ScheduleEngine.evaluate(rule: rule, at: now, warnBeforeQuit: warnBeforeQuit && !notificationsDenied)
            switch action {
            case .none:
                break
            case .warn(let dayKey):
                let targetKeys = Set(rule.targetApps.map(\.toggleKey))
                let matchingApps = runningApps.keys.filter { targetKeys.contains($0.toggleKey) }
                if matchingApps.isEmpty {
                    // None of the target apps are running; mark handled if past, or skip warning.
                    continue
                }
                rule.warnedForDayKey = dayKey
                schedules[index] = rule
                let names = matchingApps.compactMap(\.localizedName).joined(separator: "、")
                sendWarningNotification(
                    appName: names.isEmpty ? rule.displayTitle : names,
                    toggleKey: rule.targetApps.first?.toggleKey ?? "",
                    pid: matchingApps.first?.processIdentifier ?? -1,
                    reason: .schedule,
                    ruleID: rule.id
                )
            case .execute(let dayKey):
                let targetKeys = Set(rule.targetApps.map(\.toggleKey))
                let matchingApps = runningApps.keys.filter { targetKeys.contains($0.toggleKey) }
                for app in matchingApps {
                    _ = performQuit(app, reason: .schedule)
                }
                rule.lastHandledDayKey = dayKey
                rule.snoozedUntil = nil
                rule.warnedForDayKey = nil
                schedules[index] = rule
            }
        }
    }

    // MARK: - Idle Evaluation

    private func evaluateIdleApps(at now: Date) {
        let busy = skipBusyApps ? busyPIDs() : []
        let tracked = runningApps
        for (app, startDate) in tracked {
            let pid = app.processIdentifier
            // Skip idle quit if an explicit countdown is already managing this app.
            if countdowns[app.toggleKey] != nil {
                warnedIdleAt[pid] = nil
                continue
            }

            let idle = now.timeIntervalSince(startDate)
            let threshold = effectiveHours(for: app)
            guard QuitDecision.shouldQuit(
                idle: idle,
                thresholdHours: threshold,
                isFinishedLaunching: app.isFinishedLaunching,
                optedOut: !willAutoQuit(app)
            ) else {
                warnedIdleAt[pid] = nil
                continue
            }

            if skipBusyApps && busy.contains(pid) {
                continue
            }

            if warnBeforeQuit && !notificationsDenied {
                if let warned = warnedIdleAt[pid] {
                    if now.timeIntervalSince(warned) < AppDefaults.warningGraceSeconds {
                        continue
                    }
                } else {
                    warnedIdleAt[pid] = now
                    sendWarningNotification(
                        appName: app.localizedName ?? "应用",
                        toggleKey: app.toggleKey,
                        pid: pid,
                        reason: .idle,
                        ruleID: nil
                    )
                    continue
                }
            }

            _ = performQuit(app, reason: .idle)
        }
    }

    // MARK: - UserNotifications

    public func registerNotifications() {
        guard hasAppBundle else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let snooze = UNNotificationAction(
            identifier: Self.actionSnooze10m,
            title: "推迟 10 分钟",
            options: []
        )
        let cancelOnce = UNNotificationAction(
            identifier: Self.actionCancelOnce,
            title: "取消本次",
            options: []
        )
        let quitNow = UNNotificationAction(
            identifier: Self.actionQuitNow,
            title: "立即关闭",
            options: [.destructive]
        )

        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.warningCategory,
                actions: [snooze, cancelOnce, quitNow],
                intentIdentifiers: [],
                options: []
            )
        ])
    }

    private func sendWarningNotification(
        appName: String,
        toggleKey: String,
        pid: pid_t,
        reason: QuitReason,
        ruleID: UUID?
    ) {
        guard hasAppBundle else { return }
        let content = UNMutableNotificationContent()
        content.title = "即将关闭 \(appName)"
        content.body = "将在 60 秒后退出（\(reason.displayTitle)）。"
        content.sound = .default
        content.categoryIdentifier = Self.warningCategory
        var info: [String: Any] = [
            "toggleKey": toggleKey,
            "pid": Int(pid),
            "reason": reason.rawValue
        ]
        if let ruleID {
            info["ruleID"] = ruleID.uuidString
        }
        content.userInfo = info

        let identifier = "\(reason.rawValue)-\(ruleID?.uuidString ?? toggleKey)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()

        if notificationAuthChecked {
            center.add(request)
            return
        }

        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.notificationAuthChecked = true
                if let error {
                    self?.log.error("Notification auth error: \(error.localizedDescription, privacy: .public)")
                }
                if granted {
                    center.add(request)
                } else {
                    self?.notificationsDenied = true
                }
            }
        }
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let pid = pid_t(info["pid"] as? Int ?? -1)
        let toggleKey = info["toggleKey"] as? String ?? ""
        let reason = QuitReason(rawValue: info["reason"] as? String ?? "") ?? .idle
        let ruleID = (info["ruleID"] as? String).flatMap(UUID.init(uuidString:))

        DispatchQueue.main.async { [weak self] in
            guard let self else { completionHandler(); return }
            let app = self.runningApps.keys.first {
                ($0.processIdentifier == pid && pid > 0) || (!toggleKey.isEmpty && $0.toggleKey == toggleKey)
            }

            switch response.actionIdentifier {
            case Self.actionQuitNow:
                switch reason {
                case .idle, .countdown:
                    if let app { _ = self.performQuit(app, reason: reason) }
                    if reason == .countdown { self.countdowns.removeValue(forKey: toggleKey) }
                case .schedule:
                    if let ruleID, let idx = self.schedules.firstIndex(where: { $0.id == ruleID }) {
                        let targetKeys = Set(self.schedules[idx].targetApps.map(\.toggleKey))
                        for running in self.runningApps.keys where targetKeys.contains(running.toggleKey) {
                            _ = self.performQuit(running, reason: .schedule)
                        }
                        self.schedules[idx].lastHandledDayKey = ScheduleEngine.dayKey(for: Date())
                        self.schedules[idx].snoozedUntil = nil
                        self.schedules[idx].warnedForDayKey = nil
                    }
                }

            case Self.actionSnooze10m:
                switch reason {
                case .countdown:
                    self.snoozeCountdown(forKey: toggleKey, extraSeconds: AppDefaults.snoozeSeconds)
                case .schedule:
                    if let ruleID, let idx = self.schedules.firstIndex(where: { $0.id == ruleID }) {
                        self.schedules[idx].snoozedUntil = Date().addingTimeInterval(AppDefaults.snoozeSeconds)
                        self.schedules[idx].warnedForDayKey = nil
                    }
                case .idle:
                    if let app {
                        // Reset idle clock and push back by 10m relative to threshold
                        let threshold = TimeInterval(self.effectiveHours(for: app) * 3600)
                        let newStart = Date().addingTimeInterval(-max(0, threshold - AppDefaults.snoozeSeconds))
                        self.recordActive(app, at: newStart)
                        self.warnedIdleAt[app.processIdentifier] = nil
                    }
                }

            case Self.actionCancelOnce, UNNotificationDefaultActionIdentifier:
                switch reason {
                case .countdown:
                    self.cancelCountdown(forKey: toggleKey)
                case .schedule:
                    if let ruleID, let idx = self.schedules.firstIndex(where: { $0.id == ruleID }) {
                        self.schedules[idx].lastHandledDayKey = ScheduleEngine.dayKey(for: Date())
                        self.schedules[idx].snoozedUntil = nil
                        self.schedules[idx].warnedForDayKey = nil
                    }
                case .idle:
                    if let app {
                        self.recordActive(app, at: Date())
                        self.warnedIdleAt[app.processIdentifier] = nil
                    }
                }

            default:
                break
            }

            completionHandler()
        }
    }
}
