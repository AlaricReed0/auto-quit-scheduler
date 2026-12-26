import AppKit
import AutoQuitCore
import SwiftUI

let runningAppsManager = RunningAppsManager()

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            SettingsWindowController.show(manager: runningAppsManager)
        }
        return true
    }
}

@main
struct AutoQuitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        runningAppsManager.registerNotifications()
    }

    var body: some Scene {
        MenuBarExtra {
            ContentView(manager: runningAppsManager)
        } label: {
            MenuBarLabelView(manager: runningAppsManager)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabelView: View {
    @ObservedObject var manager: RunningAppsManager

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: manager.menuBarCountdownText == nil ? "timer" : "timer.circle.fill")
            if let text = manager.menuBarCountdownText {
                Text(text)
                    .font(.caption2)
                    .monospacedDigit()
            }
        }
    }
}
