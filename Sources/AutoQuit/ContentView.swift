import AppKit
import AutoQuitCore
import SwiftUI

struct ContentView: View {
    @ObservedObject private var manager: RunningAppsManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: PopoverTab = .apps
    @State private var quickTargetKey: String = ""
    @State private var customMinutesText: String = "45"
    @State private var showCustomMinutes: Bool = false
    @State private var showExcludedApps: Bool = false
    @State private var confirmCloseAll: Bool = false

    enum PopoverTab: String, CaseIterable, Identifiable {
        case apps = "运行中"
        case schedules = "定时规则"
        var id: String { rawValue }
    }

    init(manager: RunningAppsManager) {
        self.manager = manager
    }

    private func remainingSeconds(for app: NSRunningApplication, at now: Date) -> TimeInterval {
        if let cd = manager.countdowns[app.toggleKey] {
            return cd.remainingSeconds(at: now)
        }
        let lastActive = manager.runningApps[app] ?? now
        return TimeInterval(manager.effectiveHours(for: app) * 3600) - now.timeIntervalSince(lastActive)
    }

    private func monitoredApps(at now: Date) -> [NSRunningApplication] {
        manager.runningApps.keys
            .filter { manager.countdowns[$0.toggleKey] != nil || manager.willAutoQuit($0) }
            .sorted {
                let r1 = remainingSeconds(for: $0, at: now)
                let r2 = remainingSeconds(for: $1, at: now)
                if abs(r1 - r2) > 5 {
                    return r1 < r2
                }
                return ($0.localizedName ?? "") < ($1.localizedName ?? "")
            }
    }

    private var excludedApps: [NSRunningApplication] {
        manager.runningApps.keys
            .filter { manager.countdowns[$0.toggleKey] == nil && !manager.willAutoQuit($0) }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private var pickerApps: [NSRunningApplication] {
        var seenKeys = Set<String>()
        return (monitoredApps(at: Date()) + excludedApps).filter { app in
            let key = app.toggleKey
            guard !key.isEmpty else { return false }
            return seenKeys.insert(key).inserted
        }
    }

    private var quickTargetApp: NSRunningApplication? {
        let all = pickerApps
        if !quickTargetKey.isEmpty,
           let matched = all.first(where: { $0.toggleKey == quickTargetKey }) {
            return matched
        }
        if let front = manager.lastFrontmostApp,
           manager.runningApps[front] != nil,
           manager.willAutoQuit(front) {
            return front
        }
        if let firstMonitored = monitoredApps(at: Date()).first {
            return firstMonitored
        }
        if let front = manager.lastFrontmostApp, manager.runningApps[front] != nil {
            return front
        }
        return all.first
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                ForEach(PopoverTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            Divider()

            if selectedTab == .apps {
                quickCountdownBar
                Divider()
                if manager.runningApps.isEmpty {
                    EmptyTrackingView()
                } else {
                    appList
                }
            } else {
                SchedulesTabView(manager: manager)
            }

            Divider()
            footer
        }
        .frame(width: 430)
    }

    private var quickCountdownBar: some View {
        let options = pickerApps
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .foregroundStyle(Color.accentColor)
                Text("快速倒计时关闭：")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)

                if options.isEmpty {
                    Text("无运行中的应用")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("", selection: Binding(
                        get: { quickTargetApp?.toggleKey ?? "" },
                        set: { quickTargetKey = $0 }
                    )) {
                        ForEach(options, id: \.toggleKey) { app in
                            let suffix = manager.willAutoQuit(app) ? "" : "（已排除）"
                            Text("\(app.localizedName ?? "未知应用")\(suffix)").tag(app.toggleKey)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let target = quickTargetApp {
                HStack(spacing: 6) {
                    ForEach([15, 30, 60], id: \.self) { mins in
                        Button("\(mins)分钟") {
                            manager.startCountdown(for: target, minutes: mins)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button("自定义") {
                        showCustomMinutes.toggle()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if manager.countdowns[target.toggleKey] != nil {
                        Spacer()
                        Button("取消") {
                            manager.cancelCountdown(forKey: target.toggleKey)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.red)
                    }
                }

                if showCustomMinutes {
                    HStack(spacing: 6) {
                        TextField("分钟数", text: $customMinutesText)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 70)
                            .onSubmit {
                                if let mins = Int(customMinutesText.trimmingCharacters(in: .whitespaces)), mins > 0 {
                                    manager.startCountdown(for: target, minutes: mins)
                                    showCustomMinutes = false
                                }
                            }
                        Text("分钟后关闭")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("开始") {
                            if let mins = Int(customMinutesText.trimmingCharacters(in: .whitespaces)), mins > 0 {
                                manager.startCountdown(for: target, minutes: mins)
                                showCustomMinutes = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.025))
    }

    private var appList: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let monitored = monitoredApps(at: context.date)
            let excluded = excludedApps
            let visibleRowCount = monitored.count + (excluded.isEmpty ? 0 : 1 + (showExcludedApps ? excluded.count : 0))

            let list = VStack(spacing: 2) {
                if monitored.isEmpty {
                    Text("当前没有处于监控中的应用（均已排除）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 10)
                } else {
                    ForEach(monitored, id: \.self) { app in
                        AppRow(
                            app: app,
                            lastActive: manager.runningApps[app] ?? context.date,
                            now: context.date,
                            manager: manager
                        )
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }

                if !excluded.isEmpty {
                    Divider()
                        .padding(.vertical, 4)

                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            showExcludedApps.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showExcludedApps ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("已排除 (\(excluded.count))")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showExcludedApps {
                        ForEach(excluded, id: \.self) { app in
                            AppRow(
                                app: app,
                                lastActive: manager.runningApps[app] ?? context.date,
                                now: context.date,
                                manager: manager
                            )
                        }
                    }
                }
            }
            .padding(8)
            .animation(
                reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85),
                value: monitored.map(\.processIdentifier)
            )

            let maxHeight = (NSScreen.main?.frame.height ?? 800) * 0.55
            let contentHeight = CGFloat(max(visibleRowCount, 1)) * 42 + 24
            if contentHeight > maxHeight {
                ScrollView { list }.frame(height: maxHeight)
            } else {
                list
            }
        }
    }

    private var footer: some View {
        let monitoredCount = manager.runningApps.keys.filter { manager.willAutoQuit($0) }.count
        return VStack(spacing: 4) {
            if confirmCloseAll {
                HStack(spacing: 8) {
                    Text("确认优雅退出 \(monitoredCount) 个监控中的应用？")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Spacer()
                    Button("确认") {
                        closeSelected(force: false)
                        confirmCloseAll = false
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    Button("取消") {
                        confirmCloseAll = false
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.08)))
            } else {
                MenuCommandButton(title: "关闭所有监控中的应用 (\(monitoredCount))", systemImage: "xmark.circle") {
                    confirmCloseAll = true
                }
                .disabled(monitoredCount == 0)
            }

            MenuCommandButton(title: "设置", systemImage: "gearshape") {
                SettingsWindowController.show(manager: manager)
            }
            MenuCommandButton(title: "退出 AutoQuit Scheduler", systemImage: "power") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(8)
    }

    private func closeSelected(force: Bool) {
        for app in Array(manager.runningApps.keys) where manager.willAutoQuit(app) {
            manager.cancelCountdown(forKey: app.toggleKey)
            _ = force ? app.forceTerminate() : app.terminate()
        }
    }
}

private struct MenuCommandButton: View {
    let title: String
    let systemImage: String
    var iconColor: Color? = nil
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                if let iconColor {
                    Image(systemName: systemImage).foregroundStyle(iconColor)
                } else {
                    Image(systemName: systemImage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isHovering ? Color.white : Color.primary)
        .background {
            if isHovering {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .selectedContentBackgroundColor))
            }
        }
        .onHover { hovering in
            guard !reduceMotion else { isHovering = hovering; return }
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
    }
}

private struct EmptyTrackingView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "moon.zzz")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 72, height: 72)
                .background(.regularMaterial, in: Circle())
            VStack(spacing: 4) {
                Text("暂无可追踪的运行中应用")
                    .font(.headline)
                Text("打开其他应用后，它们会显示在这里并开始计时。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
    }
}

private struct AutoQuitToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SwitchBody(configuration: configuration)
    }

    private struct SwitchBody: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            let on = configuration.isOn
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule()
                        .fill(on ? AnyShapeStyle(Color.accentColor.gradient)
                            : AnyShapeStyle(Color.primary.opacity(0.16)))
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.22), radius: 1.5, y: 0.5)
                        .padding(2)
                        .scaleEffect(hovering ? 1.08 : 1)
                }
                .frame(width: 32, height: 18)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: on)
            .onHover { hovering = $0 }
        }
    }
}

struct AppRow: View {
    let app: NSRunningApplication
    let lastActive: Date
    let now: Date
    @ObservedObject var manager: RunningAppsManager
    @AppStorage("hoursUntilClose") private var hoursUntilClose = AppDefaults.hoursUntilClose
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayName: String {
        app.localizedName ?? "未知应用"
    }

    private var willQuit: Bool { manager.willAutoQuit(app) }
    private var activeCountdown: CountdownRule? { manager.countdowns[app.toggleKey] }
    private var isMenuBarAccessory: Bool { app.activationPolicy == .accessory }

    private var idleSecondsLeft: Int {
        max(0, manager.effectiveHours(for: app) * 3600 - Int(now.timeIntervalSince(lastActive)))
    }

    private var shouldQuitCheckbox: Binding<Bool> {
        Binding(
            get: { manager.willAutoQuit(app) },
            set: { manager.toggleStatus[app.toggleKey] = $0 }
        )
    }

    private var timeoutBinding: Binding<Int> {
        Binding(
            get: { manager.perAppHours[app.toggleKey] ?? 0 },
            set: { manager.perAppHours[app.toggleKey] = $0 == 0 ? nil : $0 }
        )
    }

    private var statusColor: Color {
        if let cd = activeCountdown {
            let rem = cd.remainingSeconds(at: now)
            if rem <= 60 { return .red }
            if rem <= 300 { return .orange }
            return .accentColor
        }
        guard willQuit else { return .secondary }
        if idleSecondsLeft <= 300 { return .red }
        if idleSecondsLeft <= 3600 { return .orange }
        return .secondary
    }

    private var statusText: String {
        if let cd = activeCountdown {
            let rem = max(0, Int(cd.remainingSeconds(at: now)))
            return "定时 \(IdleTime.short(rem))"
        }
        return willQuit ? IdleTime.short(idleSecondsLeft) : "已排除"
    }

    var body: some View {
        HStack(spacing: 8) {
            Toggle("", isOn: shouldQuitCheckbox)
                .labelsHidden()
                .toggleStyle(AutoQuitToggleStyle())
                .help(willQuit ? "点击取消 \(displayName) 的闲置自动退出" : "点击启用 \(displayName) 的闲置自动退出")

            if let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                    .opacity(willQuit || activeCountdown != nil ? 1 : 0.5)
            }

            HStack(spacing: 4) {
                Text(displayName)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(willQuit || activeCountdown != nil ? .primary : .secondary)
                if isMenuBarAccessory {
                    Text("菜单栏")
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.secondary.opacity(0.15)))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                Section("快速倒计时关闭") {
                    Button("15 分钟后关闭") { manager.startCountdown(for: app, minutes: 15) }
                    Button("30 分钟后关闭") { manager.startCountdown(for: app, minutes: 30) }
                    Button("60 分钟后关闭") { manager.startCountdown(for: app, minutes: 60) }
                    if activeCountdown != nil {
                        Button("推迟 10 分钟") { manager.snoozeCountdown(forKey: app.toggleKey) }
                        Button("取消倒计时", role: .destructive) { manager.cancelCountdown(forKey: app.toggleKey) }
                    }
                }
                Divider()
                Picker("闲置退出时长", selection: timeoutBinding) {
                    Text("使用全局默认 (\(hoursUntilClose)h)").tag(0)
                    ForEach([1, 2, 4, 8, 12, 24, 48], id: \.self) { Text("\($0) 小时").tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                CountdownPill(text: statusText, color: statusColor)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: statusColor)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("设置快速倒计时或闲置退出时间")

            Button {
                if activeCountdown != nil {
                    manager.cancelCountdown(forKey: app.toggleKey)
                } else {
                    manager.resetIdleTimer(for: app)
                }
            } label: {
                Image(systemName: activeCountdown != nil ? "xmark.circle.fill" : "arrow.uturn.backward")
            }
            .buttonStyle(.borderless)
            .disabled(!willQuit && activeCountdown == nil)
            .help(activeCountdown != nil ? "取消当前倒计时" : "重置闲置计时")

            Button {
                manager.cancelCountdown(forKey: app.toggleKey)
                app.terminate()
            } label: {
                Image(systemName: "xmark.circle")
            }
            .buttonStyle(.borderless)
            .help("立即优雅退出 \(displayName)")

            Button {
                manager.cancelCountdown(forKey: app.toggleKey)
                app.forceTerminate()
            } label: {
                Image(systemName: "xmark.octagon")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .help("强制退出 \(displayName)（不保存更改）")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background {
            if isHovering {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(0.06))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            guard !reduceMotion else { isHovering = hovering; return }
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .contextMenu {
            Button {
                manager.hideApp(app)
            } label: {
                Label("从列表中隐藏", systemImage: "eye.slash")
            }
        }
    }
}

private struct CountdownPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption)
            .fontWeight(.medium)
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}
