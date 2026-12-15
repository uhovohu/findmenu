import Foundation

struct ConfigError: LocalizedError {
    var errorDescription: String? { "菜单或引用的材料不可用，请检查配置。" }
}

extension Config {
    static let templates = directory.appending(path: "templates")

    static func installDefaults(overwrite: Bool) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: templates, withIntermediateDirectories: true)
        for ext in ["docx", "xlsx", "pptx"] {
            let destination = templates.appending(path: "blank.\(ext)")
            if !manager.fileExists(atPath: destination.path),
               let source = Bundle.main.url(forResource: "blank", withExtension: ext) {
                try manager.copyItem(at: source, to: destination)
            }
        }
        if let source = Bundle.main.url(forResource: "default", withExtension: "json") {
            try Data(contentsOf: source).write(to: file, options: overwrite ? .atomic : .withoutOverwriting)
        }
    }
}

func uniqueDestination(_ url: URL, write: (URL) throws -> Void) throws -> URL {
    var destination = url
    var number = 1
    while true {
        do {
            try write(destination)
            return destination
        } catch CocoaError.fileWriteFileExists {
            number += 1
            let ext = url.pathExtension
            let name = url.deletingPathExtension().lastPathComponent + " \(number)" + (ext.isEmpty ? "" : ".\(ext)")
            destination = url.deletingLastPathComponent().appending(component: name)
        }
    }
}

extension Config.NewFile {
    func create(in directory: URL) async throws -> URL {
        try uniqueDestination(directory.appending(component: "未命名.\(ext)")) { destination in
            if let template {
                try FileManager.default.copyItem(at: Config.templates.appending(component: template), to: destination)
            } else {
                try Data().write(to: destination, options: .withoutOverwriting)
            }
        }
    }
}

func createFolder(in directory: URL) throws -> URL {
    try uniqueDestination(directory.appending(component: "未命名文件夹")) {
        try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: false)
    }
}

func copyText(_ urls: [URL], namesOnly: Bool) -> String {
    urls.map { namesOnly ? $0.lastPathComponent : $0.path }.joined(separator: "\n")
}

func setHidden(_ hidden: Bool, for urls: [URL]) throws {
    var values = URLResourceValues()
    values.isHidden = hidden
    for var url in urls { try url.setResourceValues(values) }
}

func cut(_ urls: [URL], record: URL = Config.cutFile) throws {
    try JSONEncoder().encode(urls.map(\.path)).write(to: record, options: .atomic)
}

func paste(into folder: URL, record: URL = Config.cutFile) async throws {
    let data = try Data(contentsOf: record)
    let paths = try JSONDecoder().decode([String].self, from: data)
    let sources = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    try await transfer(sources, to: folder, move: true)
    if try Data(contentsOf: record) == data { try FileManager.default.removeItem(at: record) }
}

func transfer(_ urls: [URL], to folder: URL, move: Bool) async throws {
    for source in urls {
        _ = try uniqueDestination(folder.appending(component: source.lastPathComponent)) { destination in
            if move {
                try FileManager.default.moveItem(at: source, to: destination)
            } else {
                try FileManager.default.copyItem(at: source, to: destination)
            }
        }
    }
}

extension Config.Command {
    func run(_ urls: [URL]) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-fc", command + " \"$@\"", "findmenu"] + urls.map(\.path)
        // 从访达启动的程序 PATH 只有系统目录，补上常见的命令目录，命令可以只写名字
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        environment["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let detail = String(decoding: data, as: UTF8.self)
            throw NSError(domain: "Findmenu", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: "\(displayName) 退出码 \(process.terminationStatus)：\(detail)"
            ])
        }
    }
}
