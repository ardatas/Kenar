import EdgeCore
import Foundation

@main
struct SettingsChecks {
    static func main() throws {
        var checks = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Settings check failed on line \(line)")
            checks += 1
        }

        // Exercise Foundation's Boolean and number bridging without touching UserDefaults.
        func roundTrip(_ original: GestureSettings) throws {
            let values = original.values
            check(values["width"] as? Double == original.edges.width)
            check(values["corner.width"] as? Double == original.corners.width)
            check(values["corner.interval"] as? Double == original.corners.interval)
            for side in Side.allCases {
                let key = "edge.\(side.rawValue)."
                let edge = original.edges[side]
                check(values[key + "target"] as? String == (edge.target?.rawValue ?? "off"))
                check(values[key + "gain"] as? Double == edge.gain)
                check(values[key + "inverted"] as? Bool == edge.inverted)
            }
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            guard let restored = plist as? [String: Any] else { fatalError("Expected settings dictionary") }
            check(GestureSettings(values: restored) == original)
        }

        check(GestureSettings(values: [:]) == GestureSettings())
        check(GestureSettings(values: ["showHUD": false, "edgeProtection": true]) == GestureSettings())

        // Cover every old layout, including both vertical controls being off.
        let targets: [PadEdge?] = [nil, .left, .right]
        for left in [false, true] {
            for right in [false, true] {
                for top in targets {
                    for bottom in targets {
                        var old: [String: Any] = ["left": left, "right": right, "width": 0.065, "gain": 1.4]
                        old["top"] = top?.rawValue
                        old["bottom"] = bottom?.rawValue
                        let expected = Options(width: 0.065, gain: 1.4, left: left, right: right,
                                               top: top, bottom: bottom)
                        check(GestureSettings(values: old) == GestureSettings(edges: expected))
                    }
                }
            }
        }

        // A partial upgrade must resolve each field separately, even on a disabled edge.
        let mixed = GestureSettings(values: [
            "left": false, "right": true, "top": "left", "bottom": "right", "gain": 1.25,
            "edge.left.target": "right", "edge.left.inverted": true,
            "edge.right.target": "off", "edge.right.gain": 0.7,
            "edge.top.gain": 1.8, "edge.top.inverted": true,
            "edge.bottom.target": "off", "edge.bottom.inverted": true,
            "corner.width": 0.11, "corner.interval": 0.41
        ])
        check(mixed.edges[.left] == EdgeSetting(target: .right, gain: 1.25, inverted: true))
        check(mixed.edges[.right] == EdgeSetting(target: nil, gain: 0.7))
        check(mixed.edges[.top] == EdgeSetting(target: .left, gain: 1.8, inverted: true))
        check(mixed.edges[.bottom] == EdgeSetting(target: nil, gain: 1.25, inverted: true))
        check(mixed.corners == CornerOptions(width: 0.11, interval: 0.41))
        try roundTrip(mixed)

        let bounded = GestureSettings(values: [
            "width": -1.0, "gain": 12.0, "edge.left.gain": -0.5,
            "edge.right.gain": 3.0, "corner.width": 1.0, "corner.interval": -1.0
        ])
        check(bounded.edges.width == 0.02)
        check(bounded.edges[.left].gain == 0.4 && bounded.edges[.right].gain == 2)
        check(bounded.edges[.top].gain == 2 && bounded.edges[.bottom].gain == 2)
        check(bounded.corners == CornerOptions(width: 0.14, interval: 0.18))
        let opposite = GestureSettings(values: [
            "width": 1.0, "gain": 0.0, "corner.width": 0.0, "corner.interval": 2.0
        ])
        check(opposite.edges == Options(width: 0.10, gain: 0.4))
        check(opposite.corners == CornerOptions(width: 0.05, interval: 0.50))
        let invalid = GestureSettings(values: [
            "width": Double.infinity, "gain": Double.nan, "edge.top.gain": -Double.infinity,
            "corner.interval": Double.infinity, "corner.width": Double.nan
        ])
        check(invalid == GestureSettings())

        check(EdgePreset.standard.options == Options())
        let mirrored = EdgePreset.mirrored.options
        check(mirrored[.left].target == .right && mirrored[.right].target == .left)
        check(EdgePreset.fine.options == Options(width: 0.035, gain: 0.6))
        check(EdgePreset.horizontal.options == Options(left: false, right: false, top: .right, bottom: .left))
        for preset in EdgePreset.allCases {
            try roundTrip(GestureSettings(edges: preset.options))
        }
        print("PASS · \(checks) settings checks")
    }
}
