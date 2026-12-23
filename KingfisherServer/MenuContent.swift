import ServiceManagement
import SwiftUI

struct MenuContent: View {
    @ObservedObject var server: ServerService
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Text(server.statusText)
        Button("Open \(Brand.name)") { NSWorkspace.shared.open(server.webURL) }
            .disabled(server.state != .running)
        Divider()
        if server.canStart {
            if server.backupFailed {
                Button("Retry Backup") { server.start() }
                Button("Start Without Backup") { server.start(skipBackup: true) }
            } else {
                Button("Start Server") { server.start() }
            }
        } else {
            Button("Stop Server") { Task { await server.stop() } }
                .disabled(server.state == .stopping)
        }
        Button("Show Logs") { showLogs() }
        Button("Show Backups") { showBackups() }
        Toggle("Launch at Login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
        Divider()
        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
        Button("Quit \(Brand.name) Server") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func showLogs() {
        if FileManager.default.fileExists(atPath: server.logURL.path) {
            NSWorkspace.shared.open(server.logURL)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([AppPaths.logs])
        }
    }

    private func showBackups() {
        try? AppPaths.makeDirectory(AppPaths.backups, mode: 0o700)
        NSWorkspace.shared.open(AppPaths.backups)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {}
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
