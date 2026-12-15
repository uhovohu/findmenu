import FinderSync
import UniformTypeIdentifiers

final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
        if let config = try? Config.read() {
            for app in config.apps { loadIcon(app.path) }
            if !config.folders.isEmpty { loadIcon(nil) }
        }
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
        guard let config = try? Config.read() else { return nil }
        let entries = config.menus[group.rawValue] ?? []
        let menu = NSMenu()
        let groupTag = Request.Group.allCases.firstIndex(of: group)!
        lazy var visibility = Self.visibility(of: urls)
        for (index, entry) in entries.enumerated() where entry.enabled {
            let action = entry.action
            if action.type == .hide && !visibility.visible { continue }
            if action.type == .unhide && !visibility.hidden { continue }
            if action.type == .runCommand && config.command(for: action, urls: urls) == nil { continue }
            let tag = index << 2 | groupTag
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
            case .openApp: item.image = config.apps.first { $0.id == action.app && $0.showIcon }.flatMap { icon($0.path) }
            case .goTo, .moveTo, .copyTo: item.image = icon(nil)
            default: break
            }
        }
        if group != .items && config.cutEnabled && FileManager.default.fileExists(atPath: Config.cutFile.path) {
            let item = menu.addItem(withTitle: "粘贴到这里", action: #selector(run(_:)), keyEquivalent: "")
            item.target = self
            // 普通项和新建文件子项的 tag 非负；粘贴用负索引，低两位仍存组号。
            item.tag = Request.pasteIndex << 2 | groupTag
        }
        return menu.numberOfItems == 0 ? nil : menu
    }

    static func visibility(of urls: [URL]) -> (visible: Bool, hidden: Bool) {
        var visible = false, hidden = false
        for url in urls {
            guard let value = try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden else { return (true, true) }
            if value { hidden = true } else { visible = true }
            if visible && hidden { break }
        }
        return (visible, hidden)
    }

    // 菜单整份复制给访达，系统图标带 32 种尺寸、打包后几十 MB，会拖慢右键；缩成 16 点的小图并缓存
    private var icons: [String: NSImage] = [:]

    private func icon(_ path: String?) -> NSImage? {
        if let cached = icons[path ?? ""] { return cached }
        DispatchQueue.main.async { self.loadIcon(path) }
        return nil
    }

    private func loadIcon(_ path: String?) {
        let key = path ?? ""
        guard icons[key] == nil else { return }
        let source = path.map { NSWorkspace.shared.icon(forFile: $0) } ?? NSWorkspace.shared.icon(for: .folder)
        let small = NSImage(size: NSSize(width: 16, height: 16))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
        NSGraphicsContext.restoreGraphicsState()
        small.addRepresentation(rep)
        icons[key] = small
    }

    @objc private func run(_ sender: NSMenuItem) {
        let controller = FIFinderSyncController.default()
        let group = Request.Group.allCases[sender.tag & 3]
        let urls = group == .container ? [controller.targetedURL()].compactMap { $0 } : controller.selectedItemURLs() ?? []
        guard !urls.isEmpty else { return }
        let file = sender.tag < 0 ? 0 : sender.tag >> 16
        let index = sender.tag < 0 ? Request.pasteIndex : (sender.tag & 0xffff) >> 2
        let request = Request(group: group, index: index,
                              fileIndex: file == 0 ? nil : file - 1, urls: urls)
        // 不激活主程序：访达留在前台，新建文件后选中时不闪
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        if let url = request.url { NSWorkspace.shared.open(url, configuration: configuration) }
    }
}
