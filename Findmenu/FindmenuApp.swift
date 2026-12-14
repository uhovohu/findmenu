import ServiceManagement
import SwiftUI
import UserNotifications

@main
struct FindmenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = ConfigStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra("Findmenu", systemImage: "contextualmenu.and.cursorarrow") {
            Button("设置…") {
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            }
            Divider()
            Button("退出 Findmenu") {
                NSApp.terminate(nil)
            }
        }
        Window("Findmenu 设置", id: "settings") {
            SettingsView(store: store)
        }
        .defaultSize(width: 680, height: 460)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        if !UserDefaults.standard.bool(forKey: "registeredLoginItem") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "registeredLoginItem")
        }
        guard !FileManager.default.fileExists(atPath: Config.file.path) else { return }
        do {
            try Config.installDefaults(overwrite: false)
        } catch {
            Task { await notify("初始化失败", error.localizedDescription) }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for request in urls.compactMap(Request.parse) {
            Task {
                do {
                    let config = try Config.read()
                    guard let entries = config.menus[request.group.rawValue], entries.indices.contains(request.index),
                          entries[request.index].enabled else { throw ConfigError() }
                    try await perform(entries[request.index], request, config)
                } catch {
                    await notify("操作失败", error.localizedDescription)
                }
            }
        }
    }

    private func perform(_ entry: Config.Item, _ request: Request, _ config: Config) async throws {
        let action = entry.action
        let urls = request.urls
        let workspace = NSWorkspace.shared
        switch action.type {
        case .airDrop:
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
                throw CocoaError(.featureUnsupported)
            }
            NSApp.activate(ignoringOtherApps: true)
            service.perform(withItems: urls)
        case .cut:
            try JSONEncoder().encode(urls.map(\.path)).write(to: Config.cutFile, options: .atomic)
        case .paste:
            let record = try Data(contentsOf: Config.cutFile)
            let paths = try JSONDecoder().decode([String].self, from: record)
            let sources = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
            try await transfer(sources, to: urls[0], move: true)
            if try Data(contentsOf: Config.cutFile) == record {
                try FileManager.default.removeItem(at: Config.cutFile)
            }
        case .openApp:
            guard let app = config.apps.first(where: { $0.id == action.app }) else { throw ConfigError() }
            let application = URL(fileURLWithPath: app.path)
            if app.withTarget {
                try await workspace.open(urls, withApplicationAt: application, configuration: .init())
            } else {
                try await workspace.openApplication(at: application, configuration: .init())
            }
        case .newFile:
            guard let index = request.fileIndex, config.newFiles.indices.contains(index) else { throw ConfigError() }
            let directory = request.group == .container ? urls[0] : urls[0].deletingLastPathComponent()
            let created = try await config.newFiles[index].create(in: directory)
            workspace.activateFileViewerSelecting([created])
        case .goTo, .moveTo, .copyTo:
            guard let folder = config.folders.first(where: { $0.id == action.folder }) else { throw ConfigError() }
            let destination = URL(fileURLWithPath: folder.path, isDirectory: true)
            if action.type == .goTo {
                guard workspace.open(destination) else { throw CocoaError(.fileReadUnknown) }
            } else {
                try await transfer(urls, to: destination, move: action.type == .moveTo)
            }
        case .runCommand:
            guard let command = config.command(for: action, urls: urls) else { throw ConfigError() }
            if command.confirm {
                let alert = NSAlert()
                alert.messageText = "确定执行「\(entry.title)」？"
                alert.informativeText = command.command
                alert.addButton(withTitle: "执行")
                alert.addButton(withTitle: "取消")
                NSApp.activate(ignoringOtherApps: true)
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try await command.run(urls)
            if command.notify { await notify(entry.title, "执行完成") }
        }
    }

    private func notify(_ title: String, _ body: String) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
