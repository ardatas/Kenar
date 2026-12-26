import Foundation
import EdgeCore

/// Legacy identifiers remain readable. Configured apps and Shortcuts are
/// stored as typed property lists, never as command lines.
enum CornerAction: Equatable, Sendable {
    case off, mute, panel, showBrightness, showVolume, showKeyboard
    case media(MediaKey), window(WindowLayout), application(ApplicationTarget)
    case navigation(PadEdge, Bool)
    case screenshot, microphone(Bool?), lastApp, nightShift, pauseGestures, shortcut(String)
    case clipboard(copy: Bool), rewrite(concise: Bool), pair(vertical: Bool, swap: Bool)

    static let basic: [CornerAction] = [.mute, .microphone(nil), .screenshot, .lastApp, .nightShift, .pauseGestures]
    static let levels: [CornerAction] = [.panel, .showBrightness, .showVolume, .showKeyboard]
    static let texts: [CornerAction] = [.clipboard(copy: true), .clipboard(copy: false),
                                         .rewrite(concise: true), .rewrite(concise: false)]
    static let mediaChoices: [CornerAction] = [.media(.playPause), .media(.next), .media(.previous)]
    static let navigationChoices: [CornerAction] = [PadEdge.tabs, .pages, .editor, .zoom].flatMap {
        [.navigation($0, true), .navigation($0, false)]
    }
    static let windowChoices: [CornerAction] = [
        .window(.left), .window(.right), .window(.top), .window(.bottom), .window(.topLeft),
        .window(.topRight), .window(.bottomLeft), .window(.bottomRight), .window(.maximize),
        .window(.center), .window(.restore), .window(.nextDisplay)
    ]
    static let pairs: [CornerAction] = [
        .pair(vertical: false, swap: false), .pair(vertical: false, swap: true),
        .pair(vertical: true, swap: false), .pair(vertical: true, swap: true)
    ]
    static let builtIns: [CornerAction] = [[.off], basic, levels, texts, mediaChoices,
                                           navigationChoices, windowChoices, pairs].flatMap { $0 }

    static func forEdge(_ edge: PadEdge, _ direction: EdgeDirection) -> CornerAction {
        let positive = direction == .positive
        switch edge {
        case .left, .right, .keyboard: return .off
        case .microphone: return .microphone(positive)
        case .clipboard: return .clipboard(copy: positive)
        case .tracks: return .media(positive ? .next : .previous)
        case .rewrite: return .rewrite(concise: positive)
        case .tileX: return .window(positive ? .right : .left)
        case .tileY: return .window(positive ? .top : .bottom)
        case .pairX: return .pair(vertical: false, swap: positive)
        case .pairY: return .pair(vertical: true, swap: !positive)
        case .tabs, .pages, .editor, .zoom: return .navigation(edge, positive)
        }
    }

    private var info: (id: String, title: String, symbol: String) {
        switch self {
        case .off: ("off", "Off", "minus")
        case .mute: ("mute", "Toggle Mute", "speaker.slash.fill")
        case .panel: ("panel", "Open Kenar", "rectangle.inset.filled")
        case .showBrightness: ("showBrightness", "Show Brightness", "sun.max.fill")
        case .showVolume: ("showVolume", "Show Volume", "speaker.wave.2.fill")
        case .showKeyboard: ("showKeyboard", "Show Keyboard Brightness", "light.max")
        case .media(.playPause): ("media.playPause", "Play / Pause", "playpause.fill")
        case .media(.next): ("media.next", "Next Track", "forward.end.fill")
        case .media(.previous): ("media.previous", "Previous Track", "backward.end.fill")
        case .navigation(.tabs, true): ("tabs.next", "Next Tab", "arrow.right.square")
        case .navigation(.tabs, false): ("tabs.previous", "Previous Tab", "arrow.left.square")
        case .navigation(.pages, true): ("pages.down", "Page Down", "arrow.down.doc")
        case .navigation(.pages, false): ("pages.up", "Page Up", "arrow.up.doc")
        case .navigation(.editor, true): ("editor.next", "Next Editor", "chevron.right.square")
        case .navigation(.editor, false): ("editor.previous", "Previous Editor", "chevron.left.square")
        case .navigation(.zoom, true): ("zoom.in", "Zoom In", "plus.magnifyingglass")
        case .navigation(.zoom, false): ("zoom.out", "Zoom Out", "minus.magnifyingglass")
        case .navigation: ("off", "Off", "minus")
        case .window(.left): ("window.left", "Move to Left Half", "rectangle.lefthalf.filled")
        case .window(.right): ("window.right", "Move to Right Half", "rectangle.righthalf.filled")
        case .window(.top): ("window.top", "Move to Top Half", "rectangle.tophalf.filled")
        case .window(.bottom): ("window.bottom", "Move to Bottom Half", "rectangle.bottomhalf.filled")
        case .window(.topLeft): ("window.topLeft", "Top Left Quarter", "arrow.up.left")
        case .window(.topRight): ("window.topRight", "Top Right Quarter", "arrow.up.right")
        case .window(.bottomLeft): ("window.bottomLeft", "Bottom Left Quarter", "arrow.down.left")
        case .window(.bottomRight): ("window.bottomRight", "Bottom Right Quarter", "arrow.down.right")
        case .window(.maximize): ("window.maximize", "Maximize Window", "arrow.up.left.and.arrow.down.right")
        case .window(.center): ("window.center", "Center Window", "rectangle.center.inset.filled")
        case .window(.restore): ("window.restore", "Restore Window", "arrow.uturn.backward")
        case .window(.nextDisplay): ("window.display", "Move to Next Display", "display.2")
        case .pair(false, false): ("pair.left", "Active Window on Left", "rectangle.split.2x1")
        case .pair(false, true): ("pair.right", "Active Window on Right", "rectangle.split.2x1")
        case .pair(true, false): ("pair.top", "Active Window on Top", "rectangle.split.1x2")
        case .pair(true, true): ("pair.bottom", "Active Window on Bottom", "rectangle.split.1x2")
        case .screenshot: ("screenshot", "Screenshot Toolbar", "camera.viewfinder")
        case .lastApp: ("lastApp", "Previous App", "arrow.uturn.left")
        case .nightShift: ("nightShift", "Night Shift", "moon.stars.fill")
        case .pauseGestures: ("pauseGestures", "Pause / Resume Gestures", "pause.circle")
        case .microphone(nil): ("mic", "Toggle Microphone", "mic.fill")
        case .microphone(.some(let enabled)): (enabled ? "mic.on" : "mic.off", enabled ? "Unmute Microphone" : "Mute Microphone", enabled ? "mic.fill" : "mic.slash.fill")
        case .clipboard(let copy): (copy ? "copy" : "paste", copy ? "Copy" : "Paste", copy ? "doc.on.doc" : "clipboard")
        case .rewrite(let concise): (concise ? "concise" : "professional", concise ? "Shorten Text" : "Use Professional Tone", "wand.and.stars")
        case .application(let target): ("app", target.name, "app.fill")
        case .shortcut(let name): ("shortcut", name, "square.stack.3d.up.fill")
        }
    }

    var title: String { info.title }
    var symbol: String { info.symbol }
    static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 256 &&
        name.rangeOfCharacter(from: .controlCharacters) == nil
    }
    static func shortcutURL(_ name: String) -> URL? {
        guard validName(name) else { return nil }
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "run-shortcut"
        parts.queryItems = [URLQueryItem(name: "name", value: name)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }
    var storedValue: Any? {
        switch self {
        case .application(let target): try? PropertyListEncoder().encode(target)
        case .shortcut(let name): Self.validName(name) ? ["shortcut": name] : nil
        case .microphone(.some): nil
        case .navigation: Self.navigationChoices.contains(self) ? info.id : nil
        default: info.id
        }
    }
    init(storedValue: Any?) {
        if let key = storedValue as? String {
            self = Self.builtIns.first { $0.info.id == key } ?? .off
        } else if let data = storedValue as? Data,
                  let target = try? PropertyListDecoder().decode(ApplicationTarget.self, from: data) {
            self = .application(target)
        } else if let entry = storedValue as? [String: String], let name = entry["shortcut"],
                  Self.validName(name) { self = .shortcut(name) }
        else { self = .off }
    }

    enum Dispatch: Equatable {
        case ignore
        case preview(String)
        case execute(CornerAction)
    }

    func dispatch(mode: Mode, protected: Bool, listening: Bool) -> Dispatch {
        guard self != .off, protected else { return .ignore }
        if case .navigation = self, !Self.navigationChoices.contains(self) { return .ignore }
        switch mode {
        case .paused: return .ignore
        case .practice: return .preview(title)
        case .live: return listening ? .execute(self) : .ignore
        }
    }
}
