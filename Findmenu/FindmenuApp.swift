import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement
import UserNotifications

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSMenuDelegate {
    nonisolated static let repositoryURL = URL(string: "https://github.com/uhovohu/findmenu")!

    private var statusItem: NSStatusItem!
    private lazy var statusMenu = makeStatusMenu()
    private lazy var settingsWindow = SettingsWindowController { [weak self] in
        self?.updateStatusItemIcon()
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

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

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "Findmenu"
        updateStatusItemIcon()
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseDown])
        }
    }

    private func updateStatusItemIcon() {
        let icon = MenuBarIcon.current
        let image = NSImage(systemSymbolName: icon.rawValue, accessibilityDescription: "Findmenu")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let about = NSMenuItem(title: "关于 Findmenu", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "退出 Findmenu", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    // Accessory app has no visible menu bar; install a hidden main menu so ⌘, ⌘Q and text editing shortcuts work in settings.
    private func installMainMenu() {
        let appMenu = NSMenu()
        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 Findmenu", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        editItem.submenu = editMenu

        let main = NSMenu()
        main.addItem(appItem)
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        guard NSApp.currentEvent?.type == .leftMouseDown else { return }
        statusItem.menu = statusMenu
        sender.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func showSettings() {
        settingsWindow.show()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for request in urls.compactMap(Request.parse) {
            Task {
                do {
                    let config = try Config.read()
                    if request.index == Request.pasteIndex {
                        guard config.cutEnabled, request.group != .items else { throw ConfigError() }
                        try await paste(into: request.urls[0])
                        return
                    }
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
        case .cut:
            try cut(urls)
        case .paste:
            throw ConfigError()
        case .copyPath, .copyName:
            let clipboard = NSPasteboard.general
            clipboard.clearContents()
            clipboard.setString(copyText(urls, namesOnly: action.type == .copyName), forType: .string)
        case .hide, .unhide:
            try setHidden(action.type == .hide, for: urls)
        case .deletePermanently:
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "彻底删除 \(urls.count) 个项目？"
            var names = urls.prefix(10).map(\.lastPathComponent)
            if urls.count > 10 { names.append("等 \(urls.count - 10) 项") }
            alert.informativeText = names.joined(separator: "\n") + "\n\n这些项目不会移到废纸篓，删除后无法恢复。"
            alert.addButton(withTitle: "取消").keyEquivalent = "\r"
            alert.addButton(withTitle: "彻底删除")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            for url in urls { try FileManager.default.removeItem(at: url) }
        case .toggleHiddenFiles:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            guard AXIsProcessTrustedWithOptions(options as CFDictionary),
                  let finder = workspace.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) else { return }
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_Period), keyDown: down)
                event?.flags = [.maskShift, .maskCommand]
                event?.postToPid(finder.processIdentifier)
            }
        case .newFolder:
            let created = try createFolder(in: urls[0])
            workspace.activateFileViewerSelecting([created])
        case .airDrop:
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
                throw CocoaError(.featureUnsupported)
            }
            NSApp.activate(ignoringOtherApps: true)
            service.perform(withItems: urls)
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
