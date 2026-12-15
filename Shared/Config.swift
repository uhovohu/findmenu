import Foundation

struct Config: Codable, Equatable {
    struct App: Codable, Equatable, Identifiable {
        var id, path: String
        var withTarget: Bool
        var showIcon: Bool

        init(id: String, path: String, withTarget: Bool, showIcon: Bool = true) {
            self.id = id; self.path = path; self.withTarget = withTarget; self.showIcon = showIcon
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            path = try c.decode(String.self, forKey: .path)
            withTarget = try c.decode(Bool.self, forKey: .withTarget)
            showIcon = try c.decodeIfPresent(Bool.self, forKey: .showIcon) ?? true
        }
    }

    struct Folder: Codable, Equatable, Identifiable {
        var id, path: String
    }

    struct NewFile: Codable, Equatable {
        var ext: String
        var title, template: String?
    }

    struct Command: Codable, Equatable, Identifiable {
        var id: String
        var name: String?
        var command: String
        var extensions: [String]
        var confirm, notify: Bool

        var displayName: String {
            if let name, !name.isEmpty { return name }
            return id
        }

        func accepts(_ urls: [URL]) -> Bool {
            extensions.isEmpty || urls.allSatisfy { url in
                extensions.contains { $0.caseInsensitiveCompare(url.pathExtension) == .orderedSame }
            }
        }
    }

    struct Item: Codable, Equatable {
        var title: String
        var enabled: Bool
        var action: Action
    }

    struct Action: Codable, Hashable {
        enum Kind: String, Codable {
            case openApp, goTo, newFile, runCommand, moveTo, copyTo, airDrop
            case cut, paste, copyPath, copyName, deletePermanently, hide, unhide, toggleHiddenFiles, newFolder
        }
        var type: Kind
        var app, folder, command: String?
    }

    var apps: [App]
    var folders: [Folder]
    var newFiles: [NewFile]
    var commands: [Command]
    var menus: [String: [Item]]

    static let directory = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
        .appending(path: "Library/Application Support/Findmenu")
    static let file = directory.appending(path: "config.json")
    static let cutFile = directory.appending(path: "cut.json")

    var cutEnabled: Bool {
        menus.values.contains { $0.contains { $0.enabled && $0.action.type == .cut } }
    }

    static func read(from url: URL = file) throws -> Config {
        var config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
        config.removeMenuItems { $0.action.type == .paste }
        return config
    }

    func write(to url: URL = file) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    func command(for action: Action, urls: [URL]) -> Command? {
        commands.first { $0.id == action.command && $0.accepts(urls) }
    }

    mutating func removeApp(id: String) {
        apps.removeAll { $0.id == id }
        removeMenuItems { $0.action.app == id }
    }

    mutating func removeFolder(id: String) {
        folders.removeAll { $0.id == id }
        removeMenuItems { $0.action.folder == id }
    }

    mutating func removeCommand(id: String) {
        commands.removeAll { $0.id == id }
        removeMenuItems { $0.action.command == id }
    }

    private mutating func removeMenuItems(where match: (Item) -> Bool) {
        for key in menus.keys {
            menus[key]?.removeAll(where: match)
        }
    }
}

struct Request {
    static let pasteIndex = -1
    enum Group: String, CaseIterable {
        case container, items, folders
    }

    let group: Group
    let index: Int
    let fileIndex: Int?
    let urls: [URL]

    var url: URL? {
        var parts = URLComponents()
        parts.scheme = "findmenu"
        parts.host = group.rawValue
        var query = [URLQueryItem(name: "index", value: String(index))]
        if let fileIndex { query.append(URLQueryItem(name: "file", value: String(fileIndex))) }
        parts.queryItems = query + urls.map { URLQueryItem(name: "path", value: $0.path) }
        return parts.url
    }

    static func parse(_ url: URL) -> Request? {
        guard url.scheme == "findmenu", let group = Group(rawValue: url.host ?? ""),
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func number(_ name: String) -> Int? {
            query.first { $0.name == name }?.value.flatMap(Int.init)
        }
        let paths = query.filter { $0.name == "path" }.compactMap(\.value)
        guard let index = number("index"), !paths.isEmpty, paths.allSatisfy({ $0.hasPrefix("/") }) else { return nil }
        return Request(group: group, index: index, fileIndex: number("file"), urls: paths.map { URL(fileURLWithPath: $0) })
    }
}
