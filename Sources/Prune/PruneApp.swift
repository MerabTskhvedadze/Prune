#if os(macOS)
import AppKit
import PruneUI
import SwiftUI

@MainActor
final class PruneAppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure menu-bar-agent behavior even when launched via `swift run` without Info.plist.
        NSApp.setActivationPolicy(.accessory)
        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.shutdown()
    }
}

@main
struct PruneApp: App {
    @NSApplicationDelegateAdaptor(PruneAppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: appDelegate.controller)
        } label: {
            Label {
                Text("Prune")
            } icon: {
                Image(systemName: menuBarSymbolName)
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarSymbolName: String {
        if !appDelegate.controller.isAccessibilityTrusted {
            return "exclamationmark.triangle"
        }
        return appDelegate.controller.isEnabled ? "scissors" : "pause.circle"
    }
}
#endif
