import Foundation
import EdgeCore

@main
struct ShortcutChecks {
    static func main() throws {
        var count = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Shortcut check failed on line \(line)")
            count += 1
        }

        // Include an unavailable app so this suite doesn't depend on a real
        // installation. Routing cannot send a key, move a window or open an app.
        let storedApp = try PropertyListEncoder().encode([
            "path": "/Applications/Kenar Test Fixture.app", "bundleID": "test.kenar.fixture"
        ])
        let app = CornerAction(storedValue: storedApp)
        check(app.title == "Kenar Test Fixture")
        let legacy: [String: CornerAction] = [
            "off": .off, "mute": .mute, "showVolume": .showVolume, "showBrightness": .showBrightness,
            "panel": .panel, "media.playPause": .media(.playPause), "media.next": .media(.next),
            "media.previous": .media(.previous), "window.left": .window(.left), "window.right": .window(.right),
            "window.maximize": .window(.maximize), "window.center": .window(.center),
            "window.restore": .window(.restore)
        ]
        let added: [String: CornerAction] = [
            "showKeyboard": .showKeyboard, "mic": .microphone(nil), "screenshot": .screenshot,
            "lastApp": .lastApp, "nightShift": .nightShift, "pauseGestures": .pauseGestures,
            "copy": .clipboard(copy: true), "paste": .clipboard(copy: false),
            "concise": .rewrite(concise: true), "professional": .rewrite(concise: false),
            "window.top": .window(.top), "window.bottom": .window(.bottom),
            "window.topLeft": .window(.topLeft), "window.topRight": .window(.topRight),
            "window.bottomLeft": .window(.bottomLeft), "window.bottomRight": .window(.bottomRight),
            "window.display": .window(.nextDisplay), "pair.left": .pair(vertical: false, swap: false),
            "pair.right": .pair(vertical: false, swap: true), "pair.top": .pair(vertical: true, swap: false),
            "pair.bottom": .pair(vertical: true, swap: true),
            "tabs.next": .navigation(.tabs, true), "tabs.previous": .navigation(.tabs, false),
            "pages.down": .navigation(.pages, true), "pages.up": .navigation(.pages, false),
            "editor.next": .navigation(.editor, true), "editor.previous": .navigation(.editor, false),
            "zoom.in": .navigation(.zoom, true), "zoom.out": .navigation(.zoom, false)
        ]
        let expected = legacy.merging(added) { _, _ in fatalError("Duplicate shortcut identifier") }
        check(CornerAction.builtIns.count == expected.count)
        for (key, action) in expected {
            check(CornerAction(storedValue: key) == action)
            check(action.storedValue as? String == key)
        }
        for malformed: Any? in [nil, "unknown", "application", "file:///tmp/test", 1, Data(),
                                "shortcut", "app", "mic.on", "mic.off", ["shortcut": 3], ["path": "Test"]] {
            check(CornerAction(storedValue: malformed) == .off)
        }

        // A Shortcuts name must round-trip as one literal query value. In
        // particular, a plus is not a space and &input= cannot add arguments.
        let shortcutName = "Çalışma + ışık &input=clipboard #1"
        for name in [shortcutName, "C++", "a%2Bb", "🧪 München/Deneme?x=3", String(repeating: "ş", count: 256)] {
            let shortcut = CornerAction.shortcut(name)
            check(shortcut.title == name)
            check(shortcut.storedValue as? [String: String] == ["shortcut": name])
            let data = try PropertyListEncoder().encode(["shortcut": name])
            let saved = try PropertyListSerialization.propertyList(from: data, format: nil)
            check(CornerAction(storedValue: saved) == shortcut)
            guard let url = CornerAction.shortcutURL(name),
                  let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                fatalError("Valid shortcut name was rejected")
            }
            check(parts.scheme == "shortcuts" && parts.host == "run-shortcut")
            check(parts.path.isEmpty && parts.fragment == nil && parts.user == nil && parts.password == nil)
            check(parts.queryItems == [URLQueryItem(name: "name", value: name)])
            check(parts.percentEncodedQuery?.contains("+") == false)
        }
        check(CornerAction.shortcutURL("C++")?.absoluteString == "shortcuts://run-shortcut?name=C%2B%2B")
        for name in ["", "   ", "\n", "a\0b", "two\nlines", "a\tb", String(repeating: "ş", count: 257)] {
            check(!CornerAction.validName(name))
            check(CornerAction.shortcutURL(name) == nil)
            check(CornerAction.shortcut(name).storedValue == nil)
            check(CornerAction(storedValue: ["shortcut": name]) == .off)
        }

        // Horizontal increases are rightward. Vertical increases are upward
        // in trackpad coordinates and correspond to the top half in AX.
        let directions: [(PadEdge, CornerAction, CornerAction)] = [
            (.left, .off, .off), (.right, .off, .off), (.keyboard, .off, .off),
            (.microphone, .microphone(true), .microphone(false)),
            (.clipboard, .clipboard(copy: true), .clipboard(copy: false)),
            (.tracks, .media(.next), .media(.previous)),
            (.rewrite, .rewrite(concise: true), .rewrite(concise: false)),
            (.tileX, .window(.right), .window(.left)), (.tileY, .window(.top), .window(.bottom)),
            (.pairX, .pair(vertical: false, swap: true), .pair(vertical: false, swap: false)),
            (.pairY, .pair(vertical: true, swap: false), .pair(vertical: true, swap: true)),
            (.tabs, .navigation(.tabs, true), .navigation(.tabs, false)),
            (.pages, .navigation(.pages, true), .navigation(.pages, false)),
            (.editor, .navigation(.editor, true), .navigation(.editor, false)),
            (.zoom, .navigation(.zoom, true), .navigation(.zoom, false))
        ]
        check(Set(directions.map { $0.0 }) == Set(PadEdge.allCases))
        for (edge, positive, negative) in directions {
            check(CornerAction.forEdge(edge, .positive) == positive)
            check(CornerAction.forEdge(edge, .negative) == negative)
            check(edge.isLevel == (positive == .off && negative == .off))
        }
        check(CornerAction.navigationChoices.count == 8)
        for edge in PadEdge.allCases {
            let navigation = [PadEdge.tabs, .pages, .editor, .zoom].contains(edge)
            for positive in [false, true] {
                let action = CornerAction.navigation(edge, positive)
                check(CornerAction.navigationChoices.contains(action) == navigation)
                if !navigation {
                    check(action.storedValue == nil)
                    check(action.dispatch(mode: .live, protected: true, listening: true) == .ignore)
                    check(action.dispatch(mode: .practice, protected: true, listening: true) == .ignore)
                }
            }
        }
        for direction in [EdgeDirection.positive, .negative] {
            for (paired, solo) in [(PadEdge.pairX, PadEdge.tileX), (.pairY, .tileY)] {
                guard case let .pair(vertical, swap) = CornerAction.forEdge(paired, direction) else {
                    fatalError("Pair direction is missing")
                }
                let (front, _) = WindowLayout.pair(vertical: vertical, swap: swap)
                check(CornerAction.forEdge(solo, direction) == .window(front))
            }
        }
        // Explicit mic directions are edge-only. Only toggle is persistent.
        let micDirections = [CornerAction.microphone(true), .microphone(false)]
        for action in micDirections {
            check(action.storedValue == nil && !CornerAction.builtIns.contains(action))
        }
        let choices = CornerAction.builtIns + [app, .shortcut(shortcutName)] + micDirections
        check(Set(choices.map(\.title)).count == choices.count)
        for action in choices {
            check(!action.title.isEmpty && !action.symbol.isEmpty)
            if !micDirections.contains(action) { check(CornerAction(storedValue: action.storedValue) == action) }
            for mode in Mode.allCases {
                for protected in [true, false] {
                    for listening in [true, false] {
                        let outcome = action.dispatch(mode: mode, protected: protected, listening: listening)
                        if action == .off || !protected || mode == .paused {
                            check(outcome == .ignore)
                        } else if mode == .practice {
                            check(outcome == .preview(action.title))
                        } else {
                            check(outcome == (listening ? .execute(action) : .ignore))
                        }
                    }
                }
            }
        }
        print("PASS · \(count) shortcut, edge mapping and dispatch checks")
    }
}
