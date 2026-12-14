import Foundation

struct Config: Decodable {
    struct App: Decodable {
        let id, path: String
        let withTarget: Bool
    }

    struct Folder: Decodable {
        let id, path: String
    }

    struct NewFile: Decodable {
        let ext: String
        let title, template: String?
    }

    struct Command: Decodable {
        let id, command: String
        let extensions: [String]
        let confirm, notify: Bool

        func accepts(_ urls: [URL]) -> Bool {
            extensions.isEmpty || urls.allSatisfy { url in
                extensions.contains { $0.caseInsensitiveCompare(url.pathExtension) == .orderedSame }
            }
        }
    }

    struct Item: Decodable {
        let title: String
        let enabled: Bool
        let action: Action
    }

    struct Action: Decodable {
        enum Kind: String, Decodable {
            case openApp, goTo, newFile, runCommand, moveTo, copyTo, airDrop, cut, paste
        }
        let type: Kind
        let app, folder, command: String?
    }

    let apps: [App]
    let folders: [Folder]
    let newFiles: [NewFile]
    let commands: [Command]
    let menus: [String: [Item]]

    static let directory = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
        .appending(path: "Library/Application Support/Findmenu")
    static let file = directory.appending(path: "config.json")
    static let cutFile = directory.appending(path: "cut.json")

    static func read() throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(contentsOf: file))
    }

    func command(for action: Action, urls: [URL]) -> Command? {
        commands.first { $0.id == action.command && $0.accepts(urls) }
    }
}

struct Request {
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
