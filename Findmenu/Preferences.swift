import AppKit
import Combine

enum PrefKey {
    static let menuBarIcon = "menuBarIcon"
    static let fileActionTitles = "fileActionTitles"
}

enum MenuBarIcon: String, CaseIterable {
    case bars = "findmenu.bars"
    case contextMenu = "ellipsis.circle"
    case list = "list.bullet"

    init?(rawValue: String) {
        switch rawValue {
        case Self.bars.rawValue: self = .bars
        case Self.contextMenu.rawValue, "cursorarrow.rays", "contextualmenu.and.cursorarrow": self = .contextMenu
        case Self.list.rawValue: self = .list
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .bars: return "Findmenu"
        case .contextMenu: return "右键菜单"
        case .list: return "列表"
        }
    }

    static var current: MenuBarIcon {
        get { UserDefaults.standard.string(forKey: PrefKey.menuBarIcon).flatMap(MenuBarIcon.init(rawValue:)) ?? .bars }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: PrefKey.menuBarIcon) }
    }

    func image(symbolConfiguration: NSImage.SymbolConfiguration? = nil) -> NSImage? {
        let image: NSImage?
        if self == .bars {
            image = Self.barsImage
        } else {
            let symbol = NSImage(systemSymbolName: rawValue, accessibilityDescription: title)
            image = symbolConfiguration.flatMap { symbol?.withSymbolConfiguration($0) } ?? symbol
        }
        image?.isTemplate = true
        return image
    }

    /// 应用图标里的三条横杠：中间一条实心，上下两条半透明。
    private static let barsImage = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        for (index, alpha) in [0.5, 1, 0.5].enumerated() {
            NSColor.black.withAlphaComponent(alpha).setFill()
            let bar = NSRect(x: 2, y: 3.5 + CGFloat(index) * 4, width: 14, height: 3)
            NSBezierPath(roundedRect: bar, xRadius: 0.9, yRadius: 0.9).fill()
        }
        return true
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config = Config(apps: [], folders: [], newFiles: [], commands: [], menus: [:]) {
        didSet { if canSave { try? config.write(to: fileURL) } }
    }
    @Published var pendingFileActionTitles: [String: String] {
        didSet {
            if pendingFileActionTitles.isEmpty {
                defaults.removeObject(forKey: PrefKey.fileActionTitles)
            } else {
                defaults.set(pendingFileActionTitles, forKey: PrefKey.fileActionTitles)
            }
        }
    }
    private let fileURL: URL
    private let defaults: UserDefaults
    private var canSave = false

    init(fileURL: URL = Config.file, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
        self.pendingFileActionTitles = defaults.dictionary(forKey: PrefKey.fileActionTitles) as? [String: String] ?? [:]
    }

    func reload() {
        canSave = false
        pendingFileActionTitles = defaults.dictionary(forKey: PrefKey.fileActionTitles) as? [String: String] ?? [:]
        guard let loaded = try? Config.read(from: fileURL) else { return }
        config = loaded
        canSave = true
    }

    func resetToDefaults() {
        pendingFileActionTitles = [:]
        try? Config.installDefaults(overwrite: true)
        reload()
    }
}
