import AppKit
import AutoQuitCore
import ServiceManagement
import SwiftUI

class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static var current: SettingsWindowController?

    convenience init(rootView: SettingsView) {
        let cap = (NSScreen.main?.frame.height ?? 800) * 0.78
        let ideal = NSHostingController(
            rootView: rootView.frame(width: 500).fixedSize(horizontal: false, vertical: true)
        ).sizeThatFits(in: CGSize(width: 500, height: CGFloat.greatestFiniteMagnitude)).height + 36
        let hostingController = NSHostingController(rootView: rootView.frame(width: 500, height: min(ideal, cap)))
        let window = NSWindow(contentViewController: hostingController)
        window.title = "设置"
        self.init(window: window)
        window.delegate = self
        SettingsWindowController.current = self
    }

    static func show(manager: RunningAppsManager) {
        NSApp.setActivationPolicy(.regular)
        let controller = current ?? SettingsWindowController(rootView: SettingsView(manager: manager))
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    deinit {
        SettingsWindowController.current = nil
    }
}

struct SettingsView: View {
    @ObservedObject var manager: RunningAppsManager
    @AppStorage("hoursUntilClose") private var hoursUntilClose = AppDefaults.hoursUntilClose
    @AppStorage("forceQuit") private var forceQuit = false
    @AppStorage("skipBusyApps") private var skipBusyApps = true
    @AppStorage("warnBeforeQuit") private var warnBeforeQuit = true
    @AppStorage("showMenuBarApps") private var showMenuBarApps = true
    @State private var testNotificationStatus: String?
    @State private var isCheckingUpdate = false
    @State private var updateStatusText: String?
    @State private var updateDownloadURL: URL?

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var appBuildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        VStack(spacing: 0) {
            hero
            Form {
                Section("常规") {
                    LaunchAtLoginToggle()
                    Toggle("显示第三方菜单栏应用（默认已排除，需手动开启或设倒计时）", isOn: $showMenuBarApps)
                }

                Section {
                    Stepper("闲置超过 \(hoursUntilClose) 小时后自动退出",
                            value: $hoursUntilClose, in: 1 ... 72)
                } header: {
                    Text("全局闲置阈值")
                } footer: {
                    Text("可在菜单栏列表中为单个应用单独覆盖闲置时长，或启动快速倒计时。")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Section {
                    Toggle("忙碌时不退出（播放音视频、下载、防休眠中）", isOn: $skipBusyApps)
                    Toggle("退出前 60 秒发送交互通知（支持推迟 10 分钟 / 取消）", isOn: $warnBeforeQuit)
                    HStack {
                        Button("发送测试通知 / 检查权限") {
                            manager.sendTestNotification { msg in
                                testNotificationStatus = msg
                            }
                        }
                        if let status = testNotificationStatus {
                            Spacer()
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } header: {
                    Text("保护与提醒")
                }

                Section {
                    Toggle("强制退出（不保存未存储文档）", isOn: $forceQuit)
                } header: {
                    Text("退出方式")
                } footer: {
                    Text(forceQuit
                        ? "已开启强制退出：将直接结束进程并丢弃未保存内容，请谨慎使用。"
                        : "默认优雅退出：等同于 Command + Q，若有未保存文档会由应用弹窗询问。")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Section {
                    if manager.hiddenApps.isEmpty {
                        Text("暂无已隐藏应用。可在主列表右键点击某应用并选择“从列表中隐藏”。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(manager.hiddenApps.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }, id: \.key) { key, name in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(name)
                                    if name != key {
                                        Text(key)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button("恢复显示") {
                                    manager.unhideApp(key: key)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                } header: {
                    Text("已隐藏应用")
                } footer: {
                    Text("隐藏后该应用不会出现在运行中列表、快速倒计时或定时规则可选列表中。")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
        }
    }

    private var hero: some View {
        HStack(spacing: 14) {
            if let url = Bundle.main.url(forResource: "AppLogo", withExtension: "png")
                ?? Bundle.module.url(forResource: "AppLogo", withExtension: "png"),
               let nsImage = NSImage(contentsOf: url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
            } else {
                Image(systemName: "timer.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("AutoQuit Scheduler")
                    .font(.title2)
                    .fontWeight(.semibold)
                Text("版本 \(appVersion) (\(appBuildNumber))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                Button(isCheckingUpdate ? "检查中..." : "检查更新") {
                    isCheckingUpdate = true
                    updateStatusText = nil
                    updateDownloadURL = nil
                    UpdateChecker.checkLatestRelease(currentVersion: appVersion) { result in
                        isCheckingUpdate = false
                        switch result {
                        case .upToDate(let current):
                            updateStatusText = "已是最新 (v\(current))"
                        case .updateAvailable(_, let latest, let url):
                            updateStatusText = "发现新版本 \(latest)"
                            updateDownloadURL = url
                        case .noReleasePublished(let current):
                            updateStatusText = "当前 v\(current)（暂无新 Release）"
                        case .failed(let msg):
                            updateStatusText = msg
                        }
                    }
                }
                .disabled(isCheckingUpdate)
                .controlSize(.small)

                if let status = updateStatusText {
                    HStack(spacing: 6) {
                        Text(status)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if let url = updateDownloadURL {
                            Button("前往下载") {
                                NSWorkspace.shared.open(url)
                            }
                            .font(.caption2)
                            .buttonStyle(.link)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }
}

struct LaunchAtLoginToggle: View {
    @State private var isEnabled = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("开机自动启动", isOn: Binding(
            get: { isEnabled },
            set: { newValue in
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    isEnabled = newValue
                } catch {
                    isEnabled = SMAppService.mainApp.status == .enabled
                }
            }
        ))
    }
}
