import Foundation

@main
struct ApplicationChecks {
    static func main() throws {
        var checks = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Application check failed on line \(line)")
            checks += 1
        }
        // Fixtures use a copy of this test binary. No fixture or app is launched.
        let fm = FileManager.default
        let checker = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let root = checker.deletingLastPathComponent().appendingPathComponent("Fixtures-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        let id = "test.kenar.fixture"
        func writePlist(_ app: URL, identifier: String, type: String = "APPL") throws {
            let info = ["CFBundleIdentifier": identifier, "CFBundlePackageType": type,
                        "CFBundleExecutable": "Fixture", "CFBundleName": "Fixture"]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: app.appendingPathComponent("Contents/Info.plist"), options: .atomic)
        }
        func fixture(_ filename: String, identifier: String = "test.kenar.fixture",
                     type: String = "APPL", script: Bool = false) throws -> URL {
            let app = root.appendingPathComponent(filename, isDirectory: true)
            let executable = app.appendingPathComponent("Contents/MacOS/Fixture")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try writePlist(app, identifier: identifier, type: type)
            if script {
                try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
            } else {
                try fm.copyItem(at: checker, to: executable)
            }
            return app
        }

        let selected = try fixture("Örnek App.app")
        guard let target = ApplicationTarget(url: selected) else { fatalError("Local app fixture rejected") }
        check(target.name == "Örnek App")
        check(target.validatedURL()?.path == selected.path)
        let bytes = try JSONEncoder().encode(target)
        let fields = try JSONDecoder().decode([String: String].self, from: bytes)
        check(fields == ["path": selected.path, "bundleID": id])
        let restored = try JSONDecoder().decode(ApplicationTarget.self, from: bytes)
        check(restored == target && restored.validatedURL()?.path == selected.path)

        for invalid in [checker, selected.appendingPathComponent("Contents/Info.plist"),
                        root.appendingPathComponent("Missing.app"),
                        URL(string: "https://example.invalid/Remote.app")!,
                        URL(string: "file://example.invalid/System/Applications/Calculator.app")!,
                        URL(string: selected.absoluteString + "?test")!,
                        URL(string: selected.absoluteString + "#fragment")!,
                        try fixture("Doc.bundle"), try fixture("Wrong.app", type: "BNDL"),
                        try fixture("Own.app", identifier: "dev.egemenbaha.Kenar"),
                        try fixture("Empty.app", identifier: ""),
                        try fixture("Script.app", script: true)] {
            check(ApplicationTarget(url: invalid) == nil)
        }

        func restoredTarget(_ path: String, _ bundleID: String) -> ApplicationTarget? {
            guard let data = try? JSONEncoder().encode(["path": path, "bundleID": bundleID]) else { return nil }
            return try? JSONDecoder().decode(ApplicationTarget.self, from: data)
        }
        for path in ["Fixture.app", "//server/Other.app", "/tmp/../Other.app",
                     selected.path + "\0.app", "https://example.invalid/Other.app"] {
            check(restoredTarget(path, id) == nil)
        }
        check(restoredTarget(selected.path, "dev.egemenbaha.Kenar") == nil)
        check(restoredTarget(selected.path, "another.id")?.validatedURL() == nil)
        try writePlist(selected, identifier: "test.replacement")
        check(restored.validatedURL() == nil)
        try fm.removeItem(at: selected)
        check(restored.validatedURL() == nil)
        let other = try fixture("Other.app")
        try fm.createSymbolicLink(at: selected, withDestinationURL: other)
        check(restored.validatedURL() == nil)
        let executable = other.appendingPathComponent("Contents/MacOS/Fixture")
        try fm.removeItem(at: executable)
        check(ApplicationTarget(url: other) == nil)
        try fm.createSymbolicLink(at: executable, withDestinationURL: checker)
        check(ApplicationTarget(url: other) == nil)

        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app", isDirectory: true)
        if fm.fileExists(atPath: calculator.path) {
            check(ApplicationTarget(url: calculator)?.validatedURL()?.path == calculator.resolvingSymlinksInPath().path)
        }
        print("PASS · \(checks) application target checks")
    }
}
