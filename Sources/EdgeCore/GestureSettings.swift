/// A single property-list snapshot keeps assignments and their tuning together.
/// The 0.2 keys still work on the first launch or after rolling back the app.
public struct GestureSettings: Equatable, Sendable {
    public var edges: Options
    public var corners: CornerOptions

    public init(edges: Options = Options(), corners: CornerOptions = CornerOptions()) {
        self.edges = edges
        self.corners = corners
    }

    public init(values: [String: Any]) {
        let gain = values["gain"] as? Double ?? 1
        edges = Options(width: values["width"] as? Double ?? 0.045, gain: gain,
                        left: values["left"] as? Bool ?? true,
                        right: values["right"] as? Bool ?? true,
                        top: PadEdge(rawValue: values["top"] as? String ?? ""),
                        bottom: PadEdge(rawValue: values["bottom"] as? String ?? ""))
        for side in Side.allCases {
            let key = "edge.\(side.rawValue)."
            var setting = edges[side]
            if let raw = values[key + "target"] as? String {
                setting.target = PadEdge(rawValue: raw)
            }
            setting.gain = values[key + "gain"] as? Double ?? gain
            setting.inverted = values[key + "inverted"] as? Bool ?? false
            edges[side] = setting
        }
        corners = CornerOptions(width: values["corner.width"] as? Double ?? 0.08,
                                interval: values["corner.interval"] as? Double ?? 0.32)
    }

    public var values: [String: Any] {
        var result: [String: Any] = ["width": edges.width, "corner.width": corners.width,
                                     "corner.interval": corners.interval]
        for side in Side.allCases {
            let key = "edge.\(side.rawValue)."
            let setting = edges[side]
            result[key + "target"] = setting.target?.rawValue ?? "off"
            result[key + "gain"] = setting.gain
            result[key + "inverted"] = setting.inverted
        }
        return result
    }
}

public enum EdgePreset: CaseIterable, Sendable {
    case standard, mirrored, fine, horizontal

    public var options: Options {
        switch self {
        case .standard: return Options()
        case .mirrored:
            var result = Options()
            result[.left].target = .right
            result[.right].target = .left
            return result
        case .fine: return Options(width: 0.035, gain: 0.6)
        case .horizontal: return Options(left: false, right: false, top: .right, bottom: .left)
        }
    }
}
