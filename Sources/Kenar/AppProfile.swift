import Foundation
import EdgeCore

/// A snapshot for one exact bundle identifier. Apps can share a display name.
struct AppProfile: Equatable, Sendable {
    var bundleID: String
    var name: String
    var enabled: Bool
    var gestures: GestureSettings
    var mappings: [Corner: CornerAction]

    init(bundleID: String, name: String, enabled: Bool = true, gestures: GestureSettings,
         mappings: [Corner: CornerAction]) {
        self.bundleID = bundleID
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.enabled = enabled
        self.gestures = gestures
        self.mappings = mappings.filter { $0.value != .off }
    }

    private static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.caseInsensitiveCompare("dev.egemenbaha.Kenar") != .orderedSame &&
        !id.hasPrefix(".") && !id.hasSuffix(".") && !id.contains("..") &&
        id.allSatisfy { character in
            character.isASCII && (character.isLetter || character.isNumber || "._-".contains(character))
        }
    }

    static func encode(_ profiles: [String: AppProfile]) -> [String: Any] {
        var result: [String: Any] = [:]
        records: for (id, profile) in profiles {
            guard validID(id), profile.bundleID == id, CornerAction.validName(profile.name) else { continue }
            var actions: [String: Any] = [:]
            for (corner, action) in profile.mappings where action != .off {
                guard let value = action.storedValue else { continue records }
                actions[corner.rawValue] = value
            }
            result[id] = ["bundleID": id, "name": profile.name, "enabled": profile.enabled,
                          "gestures": profile.gestures.values, "mappings": actions] as [String: Any]
        }
        return result
    }

    static func decode(_ object: Any?) -> [String: AppProfile] {
        guard let entries = object as? [String: Any] else { return [:] }
        var profiles: [String: AppProfile] = [:]
        for (id, entry) in entries where validID(id) {
            guard let record = entry as? [String: Any], record["bundleID"] as? String == id,
                  let name = record["name"] as? String, CornerAction.validName(name),
                  let enabled = record["enabled"] as? NSNumber, CFGetTypeID(enabled) == CFBooleanGetTypeID(),
                  let values = record["gestures"] as? [String: Any],
                  let gestures = validatedSettings(values),
                  let actions = record["mappings"] as? [String: Any],
                  let mappings = validatedMappings(actions) else { continue }
            profiles[id] = AppProfile(bundleID: id, name: name, enabled: enabled.boolValue,
                                      gestures: gestures, mappings: mappings)
        }
        return profiles
    }

    // Global settings support partial legacy preferences. A profile instead
    // needs every field so corruption cannot silently enable an unintended edge.
    private static func validatedSettings(_ values: [String: Any]) -> GestureSettings? {
        let gestures = GestureSettings(values: values)
        for (key, expected) in gestures.values {
            if let text = expected as? String {
                guard values[key] as? String == text else { return nil }
            } else {
                // In a property list NSNumber(1) and true compare equal.
                guard let actual = values[key] as? NSNumber, let number = expected as? NSNumber,
                      CFGetTypeID(actual) == CFGetTypeID(number), actual == number else { return nil }
            }
        }
        return gestures
    }

    private static func validatedMappings(_ actions: [String: Any]) -> [Corner: CornerAction]? {
        var mappings: [Corner: CornerAction] = [:]
        for (key, value) in actions {
            guard let corner = Corner(rawValue: key) else { return nil }
            if value as? String == "off" { continue }
            let action = CornerAction(storedValue: value)
            guard action != .off else { return nil }
            mappings[corner] = action
        }
        return mappings
    }
}

enum ProfileTemplate: String, CaseIterable, Sendable {
    case inherit, browser, music, code, reading, disabled

    var title: String {
        switch self {
        case .inherit: "Current layout"
        case .browser: "Browser"
        case .music: "Music"
        case .code: "Code"
        case .reading: "Reading"
        case .disabled: "Disabled"
        }
    }

    var detail: String {
        switch self {
        case .inherit: "Copy the current settings."
        case .browser: "Swipe the top edge to switch tabs."
        case .music: "Swipe the top edge to skip tracks."
        case .code: "Swipe the top edge to switch files."
        case .reading: "Swipe the top edge to turn pages."
        case .disabled: "Turn off gestures in this app."
        }
    }

    static func suggested(for bundleID: String) -> Self {
        switch bundleID {
        case "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
             "com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox",
             "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
             "company.thebrowser.Browser", "com.operasoftware.Opera", "org.chromium.Chromium":
            .browser
        case "com.spotify.client", "com.apple.Music", "com.apple.iTunes", "org.videolan.vlc":
            .music
        case "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.apple.dt.Xcode",
             "dev.zed.Zed", "com.todesktop.230313mzl4w4u92", "com.sublimetext.4",
             "com.jetbrains.intellij", "com.jetbrains.pycharm":
            .code
        case "com.apple.Preview", "com.adobe.Reader", "com.adobe.Acrobat.Pro",
             "com.apple.iBooksX", "net.sourceforge.skim-app.skim":
            .reading
        default: .inherit
        }
    }

    func make(bundleID: String, name: String, gestures: GestureSettings,
              mappings: [Corner: CornerAction]) -> AppProfile {
        let target: PadEdge? = switch self {
        case .browser: .tabs
        case .music: .tracks
        case .code: .editor
        case .reading: .pages
        case .inherit, .disabled: nil
        }
        var settings = gestures
        if let target {
            settings.edges[.top].target = target
            settings.edges[.top].inverted = false
        }
        return AppProfile(bundleID: bundleID, name: name, enabled: self != .disabled,
                          gestures: settings, mappings: mappings)
    }
}
