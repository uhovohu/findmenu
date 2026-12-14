import SwiftUI

@main
struct FindmenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "findmenu" && url.host == "test" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let paths = items.filter { $0.name == "path" }.compactMap(\.value)
            let directory = URL.applicationSupportDirectory.appending(path: "Findmenu")
            let log = directory.appending(path: "debug.log")
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var line = try JSONSerialization.data(withJSONObject: ["action": "test", "paths": paths], options: .withoutEscapingSlashes)
                line.append(0x0A)
                if FileManager.default.fileExists(atPath: log.path) {
                    let file = try FileHandle(forWritingTo: log)
                    defer { try? file.close() }
                    try file.seekToEnd()
                    try file.write(contentsOf: line)
                } else {
                    try line.write(to: log)
                }
            } catch {
                NSLog("Findmenu: %@", error.localizedDescription)
            }
        }
    }
}
