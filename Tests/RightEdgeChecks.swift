import EdgeCore

private final class FakeVolume: Controls {
    var reads = 0
    var writes: [Double] = []
    func read(_ edge: PadEdge) -> Reading? {
        precondition(edge == .right)
        reads += 1
        return Reading(device: 7, value: 0.4, muted: true)
    }
    func apply(_ value: Double, edge: PadEdge, device: UInt32) -> Bool {
        precondition(edge == .right && device == 7)
        writes.append(value)
        return true
    }
}

@main
struct RightEdgeChecks {
    static func main() {
        var checks = 0, time = 1.0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Right edge check failed on line \(line)")
            checks += 1
        }
        func point(_ x: Double, _ y: Double, count: Int = 1, path: Int = 1, drag: Bool = false) -> Sample {
            time += 0.016
            return Sample(count: count, path: path, x: x, y: y, time: time, dragging: drag)
        }
        let standard = Options(), disabled = Options(right: false)
        var tabs = Options(width: 0.04)
        tabs[.right].target = .tabs
        func start(_ x: Double, _ expected: PadEdge?, _ options: Options = Options()) {
            var recognizer = Recognizer()
            check(options.firstControl(x: x, y: 0.4) == expected)
            check(recognizer.feed(point(x, 0.4), options: options) == (expected.map(Motion.armed) ?? .none))
        }
        start(Double(Float(0.94)), .right)
        start(0.939, nil)
        start(0.05, nil)
        start(0.99, nil, disabled)
        start(0.95, nil, tabs)
        start(Double(Float(0.04)), .left, tabs)
        start(Double(Float(0.96)), .tabs, tabs)

        // The extra strip yields to horizontal commands. True overlaps still resolve by axis.
        let corners = Options(top: .tabs, bottom: .pages)
        for (y, command) in [(0.99, PadEdge.tabs), (0.01, .pages)] {
            for x in [0.95, 0.99] {
                var horizontal = Recognizer()
                let first = x == 0.95 ? command : PadEdge.right
                check(corners.firstControl(x: x, y: y) == first)
                check(horizontal.feed(point(x, y), options: corners) == .armed(first))
                check(horizontal.feed(point(x - 0.11, y), options: corners) == .command(command, .negative))
            }
            var vertical = Recognizer()
            check(vertical.feed(point(0.99, y), options: corners) == .armed(.right))
            let nextY = y > 0.5 ? y - 0.1 : y + 0.1
            guard case .begin(.right, _) = vertical.feed(point(0.955, nextY), options: corners)
            else { fatalError("Vertical corner swipe lost") }
        }

        for mode in [Mode.live, .practice] {
            let audio = FakeVolume()
            var engine = Adjustment()
            func feed(_ x: Double, _ y: Double) -> Update {
                engine.feed(point(x, y), options: standard, mode: mode, practice: [.right: 0.2], controls: audio)
            }
            func level(_ event: Update) -> Double {
                guard case let .display(.right, reading, _) = event else { fatalError("Missing volume") }
                check(reading.muted == (mode == .live))
                return reading.value
            }
            check(feed(0.98, 0.3) == .idle && engine.tracking == .right)
            let initial = level(feed(0.94, 0.4))
            let held = level(feed(0.90, 0.45))
            check(abs(held - initial - 0.05) < 1e-9)
            let before = audio.writes
            check(feed(0.882, 0.51) == .idle && engine.tracking == .right)
            check(feed(0.94, 0.58) == .idle && engine.tracking == .right && audio.writes == before)
            check(abs(level(feed(0.94, 0.61)) - held - 0.03) < 1e-9)
            check(audio.reads == (mode == .live ? 1 : 0) && audio.writes.count == (mode == .live ? 3 : 0))
        }

        let audio = FakeVolume()
        var engine = Adjustment()
        func live(_ p: Sample, _ options: Options = Options()) -> Update {
            engine.feed(p, options: options, mode: .live, practice: [:], controls: audio)
        }
        for (x, options) in [(0.5, standard), (0.99, disabled)] {
            check(live(point(x, 0.3), options) == .idle)
            check(live(point(0.99, 0.4), options) == .idle && engine.tracking == nil)
            _ = live(point(0, 0, count: 0), options)
        }
        check(audio.reads == 0 && audio.writes.isEmpty)
        // Browser probes can arrive on the first frame or at any point in
        // a stroke. Neither transition may reset the audio device or pointer.
        for enter in [true, false] {
            var before = Options(top: .tabs, bottom: .clipboard)
            var after = before
            if enter { after[.top].target = nil } else { before[.top].target = nil }
            let fake = FakeVolume()
            var level = Adjustment()
            func update(_ y: Double, _ layout: Options) -> Update {
                level.feed(point(0.98, y), options: layout, mode: .live, practice: [:], controls: fake)
            }
            check(update(0.99, before) == .idle && level.retainVerticalLevel())
            guard case .display(.right, _, _) = update(0.90, after) else { fatalError("First move lost") }
            check(level.retainVerticalLevel() && level.adjusting)
            guard case let .display(.right, read, _) = update(0.80, before) else { fatalError("Mid-slide loss") }
            check(abs(read.value - 0.238) < 1e-8 && fake.reads == 1 && fake.writes.count == 2)
            check(update(0.84, after) != .idle && level.retainVerticalLevel())
            check(level.feed(point(0, 0, count: 0), options: after, mode: .live, practice: [:], controls: fake) == .finished)
            check(!level.retainVerticalLevel())
        }
        var horizontal = Adjustment()
        _ = horizontal.feed(point(0.5, 0.99), options: corners, mode: .practice, practice: [:], controls: audio)
        check(!horizontal.retainVerticalLevel())
        var remap = Options()
        remap[.right].target = .tabs
        var command = Adjustment()
        _ = command.feed(point(0.99, 0.5), options: remap, mode: .practice, practice: [:], controls: audio)
        check(!command.retainVerticalLevel())

        enum Stop: CaseIterable { case outside, timeout, multi, drag, path, disabled }
        for reason in Stop.allCases {
            _ = live(point(0.95, 0.3))
            _ = live(point(0.95, 0.4))
            check(engine.adjusting && engine.tracking == .right)
            let before = audio.writes
            let end: Update
            switch reason {
            case .outside: end = live(point(0.85, 0.44))
            case .timeout:
                for _ in 0..<4 { check(live(point(0.882, 0.44)) == .idle && engine.tracking == .right) }
                end = live(point(0.882, 0.46))
            case .multi: end = live(point(0.95, 0.44, count: 2))
            case .drag: end = live(point(0.95, 0.44, drag: true))
            case .path: end = live(point(0.95, 0.44, path: 2))
            case .disabled: end = live(point(0.95, 0.44), disabled)
            }
            check(end == .finished && engine.tracking == nil)
            check(live(point(0.99, 0.54)) == .idle && audio.writes == before)
            _ = live(point(0, 0, count: 0))
        }
        print("PASS · \(checks) right edge admission, corner routing, drift recovery and cancellation checks")
    }
}
