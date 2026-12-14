import FinderSync
import UniformTypeIdentifiers

final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let group: Request.Group
        let urls: [URL]
        switch kind {
        case .contextualMenuForContainer:
            guard let target = controller.targetedURL() else { return nil }
            group = .container
            urls = [target]
        case .contextualMenuForItems:
            guard let selection = controller.selectedItemURLs(), !selection.isEmpty else { return nil }
            urls = selection
            group = urls.allSatisfy(\.hasDirectoryPath) ? .folders : .items
        default: return nil
        }
        guard let config = try? Config.read(), let entries = config.menus[group.rawValue] else { return nil }
        let menu = NSMenu()
        for (index, entry) in entries.enumerated() where entry.enabled {
            let action = entry.action
            if action.type == .runCommand && config.command(for: action, urls: urls) == nil { continue }
            let tag = index << 2 | Request.Group.allCases.firstIndex(of: group)!
            if action.type == .newFile {
                let submenu = NSMenu()
                for (fileIndex, file) in config.newFiles.enumerated() {
                    let child = submenu.addItem(withTitle: file.title ?? file.ext, action: #selector(run(_:)), keyEquivalent: "")
                    child.target = self
                    child.tag = (fileIndex + 1) << 16 | tag
                }
                menu.addItem(withTitle: entry.title, action: nil, keyEquivalent: "").submenu = submenu
                continue
            }
            let item = menu.addItem(withTitle: entry.title, action: #selector(run(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
            switch action.type {
            case .openApp: item.image = config.apps.first { $0.id == action.app }.map { NSWorkspace.shared.icon(forFile: $0.path) }
            case .goTo, .moveTo, .copyTo: item.image = NSWorkspace.shared.icon(for: .folder)
            default: break
            }
            item.image?.size = NSSize(width: 16, height: 16)
        }
        return menu.items.isEmpty ? nil : menu
    }

    @objc private func run(_ sender: NSMenuItem) {
        let controller = FIFinderSyncController.default()
        let group = Request.Group.allCases[sender.tag & 3]
        let urls = group == .container ? [controller.targetedURL()].compactMap { $0 } : controller.selectedItemURLs() ?? []
        guard !urls.isEmpty else { return }
        let file = sender.tag >> 16
        let request = Request(group: group, index: (sender.tag & 0xffff) >> 2,
                              fileIndex: file == 0 ? nil : file - 1, urls: urls)
        if let url = request.url { NSWorkspace.shared.open(url) }
    }
}
