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
            if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg")
                ?? Bundle.module.url(forResource: "MenuBarIcon", withExtension: "svg"),
               let nsImage = NSImage(contentsOf: url) {
                let icon: NSImage = {
                    $0.size = NSSize(width: 18, height: 18)
                    $0.isTemplate = true
                    return $0
                }(nsImage)
                Image(nsImage: icon)
            } else {
                Image(systemName: "square.stack")
            }

            if let text = manager.menuBarCountdownText {
                Text(text)
                    .font(.caption2)
                    .monospacedDigit()
            }
        }
    }
}
