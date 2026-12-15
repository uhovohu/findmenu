import ApplicationServices
import FinderSync
import ServiceManagement
import SwiftUI
import UserNotifications

struct GeneralPage: View {
    @ObservedObject var store: ConfigStore
    let onIconChange: () -> Void

    @State private var menuBarIcon = MenuBarIcon.current
    @State private var launchAtLogin = false
    @State private var finderExtensionEnabled = false
    @State private var accessibilityTrusted = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var confirmingReset = false

    private var notificationsAllowed: Bool {
        notificationStatus == .authorized || notificationStatus == .provisional
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
            Grid(
                alignment: .leadingFirstTextBaseline,
                horizontalSpacing: SettingsLayout.columnSpacing,
                verticalSpacing: SettingsLayout.rowSpacing
            ) {
                formRow("") {
                    Toggle("登录时启动", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                        .toggleStyle(.checkbox)
                }
                formRow("图标：") {
                    MenuBarIconPicker(selection: Binding(
                        get: { menuBarIcon },
                        set: { value in
                            menuBarIcon = value
                            MenuBarIcon.current = value
                            onIconChange()
                        }
                    ))
                    .fixedSize()
                }

                formRow("访达扩展：", topGap: true) {
                    permissionControls(granted: finderExtensionEnabled, grantedText: "已开启", deniedText: "未开启") {
                        FIFinderSyncController.showExtensionManagementInterface()
                    }
                }
                formRow("辅助功能：") {
                    permissionControls(granted: accessibilityTrusted, grantedText: "已授权", deniedText: "未授权") {
                        openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
                    }
                }
                formRow("通知：") {
                    permissionControls(granted: notificationsAllowed, grantedText: "已允许", deniedText: "未允许", action: authorizeNotifications)
                }

                formRow("配置：", topGap: true) {
                    Button("恢复默认…") { confirmingReset = true }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            PageFooter()
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
        .alert("恢复默认设置？", isPresented: $confirmingReset) {
            Button("恢复默认", action: store.resetToDefaults)
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前配置将被替换为默认设置，此操作无法撤销。")
        }
    }

    @ViewBuilder
    private func formRow<Content: View>(_ label: String, topGap: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        let gap: CGFloat = topGap ? SettingsLayout.groupSpacing - SettingsLayout.rowSpacing : 0
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .gridColumnAlignment(.trailing)
                .padding(.top, gap)
            content()
                .gridColumnAlignment(.leading)
                .padding(.top, gap)
        }
    }

    @ViewBuilder
    private func permissionControls(granted: Bool, grantedText: String, deniedText: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(granted ? grantedText : deniedText).foregroundStyle(.secondary)
            if !granted {
                Button("去授权…", action: action)
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {}
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func authorizeNotifications() {
        if notificationStatus == .notDetermined {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                refresh()
            }
        } else {
            openSystemSettings("com.apple.Notifications-Settings.extension")
        }
    }

    private func openSystemSettings(_ target: String) {
        if let url = URL(string: "x-apple.systempreferences:\(target)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refresh() {
        menuBarIcon = MenuBarIcon.current
        launchAtLogin = SMAppService.mainApp.status == .enabled
        finderExtensionEnabled = FIFinderSyncController.isExtensionEnabled
        accessibilityTrusted = AXIsProcessTrusted()
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task {
            notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }
}

private struct MenuBarIconPicker: NSViewRepresentable {
    @Binding var selection: MenuBarIcon

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .vertical)
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        for icon in MenuBarIcon.allCases {
            let item = NSMenuItem(title: icon.title, action: nil, keyEquivalent: "")
            item.image = icon.image(symbolConfiguration: config)
            button.menu?.addItem(item)
        }
        select(selection, in: button)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.selection = $selection
        select(selection, in: button)
    }

    private func select(_ icon: MenuBarIcon, in button: NSPopUpButton) {
        guard let index = MenuBarIcon.allCases.firstIndex(of: icon),
              button.indexOfSelectedItem != index else { return }
        button.selectItem(at: index)
    }

    @MainActor
    final class Coordinator: NSObject {
        var selection: Binding<MenuBarIcon>
        init(selection: Binding<MenuBarIcon>) { self.selection = selection }
        @objc func changed(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard MenuBarIcon.allCases.indices.contains(index) else { return }
            selection.wrappedValue = MenuBarIcon.allCases[index]
        }
    }
}
