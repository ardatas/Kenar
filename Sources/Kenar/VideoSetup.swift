import Foundation

/// User initiated Chrome setup. The extension lives outside the signed bundle
/// because Chrome can add a _metadata folder to unpacked extensions.
enum VideoSetup {
    static let origin = "chrome-extension://ajcaggfclfgnamjdpkgjghddibhenegf/"
    static let hostName = "dev.egemenbaha.kenar_timeline"
    static let components = ["manifest.json", "video.js", "worker.js"]
    static var library: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    }
    static var extensionFolder: URL { library.appendingPathComponent("Kenar/Timeline") }
    static var manifest: URL {
        library.appendingPathComponent("Google/Chrome/NativeMessagingHosts/" + hostName + ".json")
    }
    static func hostData(executable: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "name": hostName, "description": "Kenar Smart Timeline", "path": executable,
            "type": "stdio", "allowed_origins": [origin]
        ], options: [.prettyPrinted, .sortedKeys])
    }

    static func prepareChrome() throws {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("Timeline"),
              let binary = Bundle.main.executableURL else { throw CocoaError(.fileNoSuchFile) }
        let fm = FileManager.default
        let files = try components.map { ($0, try Data(contentsOf: directory.appendingPathComponent($0))) }
        let info = try hostData(executable: binary.path)
        if fm.fileExists(atPath: manifest.path) {
            let old = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String:Any]
            guard old?["name"] as? String == hostName, old?["allowed_origins"] as? [String] == [origin]
            else { throw CocoaError(.fileWriteFileExists) }
        }
        try fm.createDirectory(at: extensionFolder, withIntermediateDirectories: true)
        try fm.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (name, data) in files {
            try data.write(to: extensionFolder.appendingPathComponent(name), options: .atomic)
        }
        try info.write(to: manifest, options: .atomic)
    }
}
