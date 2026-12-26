import Foundation

/// A selected local app. Never fall back to another installation with the same ID.
struct ApplicationTarget: Codable, Equatable, Sendable {
    let name: String
    private let path: String
    private let bundleID: String
    private enum CodingKeys: String, CodingKey { case path, bundleID }

    init?(url: URL) {
        guard url.isFileURL, (url.host ?? "").isEmpty,
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              Self.validPath(url.path) else { return nil }
        let app = url.resolvingSymlinksInPath()
        guard app.lastPathComponent == url.lastPathComponent, Self.validPath(app.path),
              let resources = try? app.resourceValues(forKeys: [.isDirectoryKey, .volumeIsLocalKey]),
              resources.isDirectory == true, resources.volumeIsLocal == true,
              let bundle = Bundle(url: app), let id = bundle.bundleIdentifier,
              Self.validID(id), let executable = bundle.executableURL else { return nil }

        // Bundle metadata may be cached after a reinstall. Read the current
        // Info.plist as well before trusting the ID or the executable location.
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let plist = contents.appendingPathComponent("Info.plist")
        guard plist.resolvingSymlinksInPath().path == plist.path,
              let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundlePackageType"] as? String == "APPL",
              info["CFBundleIdentifier"] as? String == id,
              info["CFBundleExecutable"] as? String == executable.lastPathComponent,
              executable.resolvingSymlinksInPath().path == contents.appendingPathComponent("MacOS")
                .appendingPathComponent(executable.lastPathComponent).path,
              (try? executable.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              FileManager.default.isExecutableFile(atPath: executable.path),
              bundle.executableArchitectures?.isEmpty == false else { return nil }
        path = app.path
        bundleID = id
        name = app.deletingPathExtension().lastPathComponent
    }

    /// Keep a missing app editable without discarding the user's other assignments.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        path = try values.decode(String.self, forKey: .path)
        bundleID = try values.decode(String.self, forKey: .bundleID)
        guard Self.validPath(path), Self.validID(bundleID) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                   debugDescription: "Invalid application target"))
        }
        name = URL(fileURLWithPath: path, isDirectory: true).deletingPathExtension().lastPathComponent
    }

    func validatedURL() -> URL? {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard ApplicationTarget(url: url) == self else { return nil }
        return url
    }

    private static func validPath(_ value: String) -> Bool {
        guard value.hasPrefix("/"), !value.contains("//"), !value.contains("\0"),
              !value.contains("/../"), !value.contains("/./") else { return false }
        let url = URL(fileURLWithPath: value, isDirectory: true)
        return url.pathExtension.lowercased() == "app" && url.path == value
    }

    private static func validID(_ value: String) -> Bool {
        !value.isEmpty && !value.contains("/") && !value.contains("\0")
            && value.caseInsensitiveCompare("dev.egemenbaha.Kenar") != .orderedSame
            && value != Bundle.main.bundleIdentifier
    }
}
