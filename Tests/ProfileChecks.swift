import Foundation
import EdgeCore

@main struct ProfileChecks {
    static func main() throws {
        var count = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Profile check failed on line \(line)")
            count += 1
        }
        let id = "com.google.Chrome"
        var settings = GestureSettings(edges: Options(width: 0.075, gain: 1.4, left: false,
                                                      top: .keyboard, bottom: .zoom),
                                       corners: CornerOptions(width: 0.105, interval: 0.28))
        settings.edges[.top] = EdgeSetting(target: .keyboard, gain: 1.75, inverted: true)
        settings.edges[.right] = EdgeSetting(target: .left, gain: 0.65, inverted: true)
        let target = try PropertyListEncoder().encode([
            "path": "/Applications/Kenar Fixture.app", "bundleID": "dev.test.Fixture"
        ])
        let mappings: [Corner: CornerAction] = [.topLeft: .shortcut("Çalışma + München"),
                                                .topRight: CornerAction(storedValue: target),
                                                .bottomLeft: .media(.playPause), .bottomRight: .off]
        let active = mappings.filter { $0.value != .off }
        let targets: [ProfileTemplate: PadEdge] = [
            .browser: .tabs, .reading: .pages, .music: .tracks, .code: .editor
        ]
        for template in ProfileTemplate.allCases {
            check(!template.title.isEmpty && !template.detail.isEmpty && template.title.count <= 24)
            let profile = template.make(bundleID: id, name: "Deneme", gestures: settings, mappings: mappings)
            var expected = settings
            if let target = targets[template] {
                expected.edges[.top] = EdgeSetting(target: target, gain: 1.75)
            }
            check(profile.gestures == expected && profile.enabled == (template != .disabled))
            check(profile.mappings == active && profile.name == "Deneme" && profile.bundleID == id)
        }
        check(settings.edges[.top] == EdgeSetting(target: .keyboard, gain: 1.75, inverted: true))
        check(mappings[.bottomRight] == .off)
        for (bundle, expected) in [
            id: ProfileTemplate.browser, "com.apple.Safari": .browser, "org.mozilla.firefox": .browser,
            "com.microsoft.VSCode": .code, "dev.zed.Zed": .code, "com.apple.dt.Xcode": .code,
            "com.spotify.client": .music, "com.apple.Music": .music,
            "com.apple.Preview": .reading, "com.adobe.Reader": .reading, "com.adobe.Acrobat.Pro": .reading,
            "com.apple.Preview.helper": .inherit, "com.google.Chrome.Fake": .inherit,
            "": .inherit, "dev.example.Other": .inherit
        ] {
            check(ProfileTemplate.suggested(for: bundle) == expected)
        }

        func roundTrip(_ profiles: [String: AppProfile]) throws {
            let encoded = AppProfile.encode(profiles)
            check(AppProfile.decode(encoded) == profiles)
            let bytes = try PropertyListSerialization.data(fromPropertyList: encoded, format: .binary, options: 0)
            let restored = try PropertyListSerialization.propertyList(from: bytes, format: nil)
            check(AppProfile.decode(restored) == profiles)
        }
        let original = AppProfile(bundleID: id, name: "Example", gestures: settings, mappings: mappings)
        var duplicateName = original
        duplicateName.bundleID = id.lowercased()
        duplicateName.enabled = false
        try roundTrip([id: original, duplicateName.bundleID: duplicateName])
        try roundTrip([:])
        for action in CornerAction.builtIns {
            let profile = AppProfile(bundleID: id, name: "Example", gestures: GestureSettings(),
                                     mappings: [.topLeft: action])
            try roundTrip([id: profile])
        }
        check(AppProfile.encode(["wrong.key": original]).isEmpty)
        for invalidID in ["", " ", "com.app\n", "bad/id", ".bad", "dev.egemenbaha.Kenar", "DEV.egemenbaha.kenar"] {
            var profile = original
            profile.bundleID = invalidID
            check(AppProfile.encode([invalidID: profile]).isEmpty)
        }
        for name in ["", "  ", "a\0b"] {
            var profile = original
            profile.name = name
            check(AppProfile.encode([id: profile]).isEmpty)
        }
        var invalidAction = original
        invalidAction.mappings[.bottomRight] = .shortcut("")
        check(AppProfile.encode([id: invalidAction]).isEmpty)

        check(AppProfile.decode(nil).isEmpty && AppProfile.decode(["bad"]).isEmpty)
        let valid = AppProfile.encode([id: original])[id] as! [String: Any]
        var off = valid
        off["mappings"] = ["bottomRight": "off"]
        check(AppProfile.decode([id: off])[id]?.mappings.isEmpty == true)
        check(AppProfile.decode([id.lowercased(): valid]).isEmpty)
        let validSibling = AppProfile.encode([duplicateName.bundleID: duplicateName])
        func reject(_ field: String, _ bad: Any?) {
            var record = valid
            record[field] = bad
            var list = validSibling
            list[id] = record
            check(AppProfile.decode(list) == [duplicateName.bundleID: duplicateName])
        }
        for key in ["name", "bundleID", "enabled", "gestures", "mappings"] { reject(key, nil) }
        reject("name", " ")
        reject("enabled", NSNumber(value: 1))
        reject("bundleID", duplicateName.bundleID)
        reject("gestures", [:] as [String: Any])
        reject("mappings", ["bad": "mute"])
        reject("mappings", ["topLeft": "bogus"])
        reject("mappings", ["topRight": Data()])
        reject("mappings", ["bottomRight": ["shortcut": ""]])
        for (key, value) in ["edge.top.target": "unknown", "edge.left.gain": true,
                             "edge.right.inverted": 1, "width": Double.nan,
                             "corner.interval": 9.0] as [String: Any] {
            var malformed = settings.values
            malformed[key] = value
            reject("gestures", malformed)
        }
        print("PASS · \(count) profile, template and property-list checks")
    }
}
