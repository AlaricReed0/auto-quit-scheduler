import AppKit
import AutoQuitCore
import SwiftUI

let runningAppsManager = RunningAppsManager()

@main
struct AutoQuitApp: App {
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
        TimelineView(.periodic(from: .now, by: manager.countdowns.isEmpty ? 60 : 1)) { context in
            HStack(spacing: 4) {
                if let url = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "svg"),
                   let nsImage = NSImage(contentsOf: url) {
                    let icon: NSImage = {
                        $0.size = NSSize(width: 18, height: 18)
                        $0.isTemplate = true
                        return $0
                    }(nsImage)
                    Image(nsImage: icon)
                } else {
                    Image(systemName: "timer")
                }

                if let nearest = manager.countdowns.values.min(by: { $0.targetDate < $1.targetDate }) {
                    let rem = max(0, Int(nearest.targetDate.timeIntervalSince(context.date)))
                    Text(IdleTime.short(rem))
                        .font(.caption2)
                        .monospacedDigit()
                }
            }
        }
    }
}
