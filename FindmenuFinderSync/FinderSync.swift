import FinderSync

final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    private var testTitle: String {
        let home = String(cString: getpwuid(getuid()).pointee.pw_dir)
        let config = URL(fileURLWithPath: home).appending(path: "Library/Application Support/Findmenu/config.json")
        guard let data = try? Data(contentsOf: config),
              let settings = try? JSONDecoder().decode([String: String].self, from: data),
              let title = settings["testTitle"] else { return "Findmenu 测试" }
        return title
    }

    // 访达会复制扩展给的菜单，representedObject 传不过去，所以点击时再取路径，用 tag 区分空白处和选中项
    override func menu(for kind: FIMenuKind) -> NSMenu? {
        guard kind == .contextualMenuForContainer || kind == .contextualMenuForItems else { return nil }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: testTitle, action: #selector(runTest(_:)), keyEquivalent: "")
        item.target = self
        item.tag = kind == .contextualMenuForItems ? 1 : 0
        return menu
    }

    @objc private func runTest(_ sender: NSMenuItem) {
        let controller = FIFinderSyncController.default()
        let urls = sender.tag == 1 ? controller.selectedItemURLs() ?? [] : [controller.targetedURL()].compactMap { $0 }
        guard !urls.isEmpty else { return }
        var request = URLComponents()
        request.scheme = "findmenu"
        request.host = "test"
        request.queryItems = urls.map { URLQueryItem(name: "path", value: $0.path) }
        if let url = request.url { NSWorkspace.shared.open(url) }
    }
}
