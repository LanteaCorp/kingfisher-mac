import SwiftUI

@main
struct KingfisherServerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(server: ServerService.shared)
        } label: {
            if NSImage(named: Brand.menuBarIcon) != nil {
                Image(Brand.menuBarIcon).renderingMode(.template)
            } else {
                Image(systemName: "server.rack")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var terminationReplied = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let autoStart = UserDefaults.standard.object(forKey: SettingsKey.autoStartServer) as? Bool ?? true
        if autoStart { ServerService.shared.start() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await ServerService.shared.stop()
            reply()
        }
        Task {
            try? await Task.sleep(for: .seconds(40))
            reply()
        }
        return .terminateLater
    }

    private func reply() {
        guard !terminationReplied else { return }
        terminationReplied = true
        ServerService.shared.killNow()
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}
