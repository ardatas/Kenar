import EdgeCore

private final class FakeControls: Controls {
    var reads = 0, writes = 0
    func read(_ edge: PadEdge) -> Reading? {
        reads += 1
        return Reading(device: 7, value: 0.60)
    }
    func apply(_ value: Double, edge: PadEdge, device: UInt32) -> Bool {
        writes += 1
        return edge == .right && device == 7
    }
}

@main
struct HapticChecks {
    static func main() {
        var count = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Haptic check failed on line \(line)")
            count += 1
        }
        var gate = HapticGate()
        for invalid in [Double.nan, .infinity, -0.01, 1.01] {
            check(!gate.level(.right, from: invalid, to: 0.5, at: 1))
            check(!gate.level(.right, from: 0.5, to: invalid, at: 1))
        }
        for edge in PadEdge.allCases where !edge.isLevel {
            check(!gate.level(edge, from: 0.1, to: 0.3, at: 1))
        }
        check(!gate.level(.keyboard, from: 0.501, to: 0.504, at: 1))
        check(gate.level(.keyboard, from: 0.504, to: 0.506, at: 1))
        check(!gate.level(.keyboard, from: 0.506, to: 0.55, at: 1.1))
        check(gate.level(.keyboard, from: 0.55, to: 0.56, at: 1.2))
        check(gate.level(.keyboard, from: 0.56, to: 0.51, at: 1.3))
        check(gate.level(.keyboard, from: 0.51, to: 0.98, at: 1.4))
        check(!gate.level(.keyboard, from: 0.98, to: 1, at: 1.5))
        check(!gate.level(.keyboard, from: 1, to: 1, at: 1.6))
        gate.endLevel()
        check(gate.level(.keyboard, from: 1, to: 0.99, at: 1.7))

        // Actions and levels share one cooldown. Skipped thresholds never replay.
        gate = HapticGate()
        check(gate.action(at: 0))
        check(!gate.action(at: 0.089))
        check(gate.level(.left, from: 0.4, to: 0.41, at: 0.09))
        check(!gate.level(.left, from: 0.41, to: 0.46, at: 0.12))
        check(!gate.level(.left, from: 0.46, to: 0.47, at: 0.2))
        check(gate.level(.left, from: 0.47, to: 0.51, at: 0.3))
        gate.endLevel()
        check(!gate.action(at: 0.32))
        check(!gate.level(.right, from: 0.5, to: 0.51, at: 0.35))
        check(!gate.level(.right, from: 0.51, to: 0.52, at: 0.5))
        check(gate.action(at: 0.6))

        for mode in [Mode.practice, .live] {
            let controls = FakeControls()
            var engine = Adjustment()
            gate = HapticGate()
            var last = mode == .live ? 0.60 : 0.30
            for (index, y) in [0.40, 0.44, 0.47, 0.49].enumerated() {
                let time = 2 + Double(index) * 0.1
                let sample = Sample(count: 1, path: 1, x: 0.99, y: y, time: time)
                let event = engine.feed(sample, options: Options(), mode: mode,
                                        practice: [.right: 0.30], controls: controls)
                if index == 0 { check(event == .idle); continue }
                guard case let .display(edge, reading, previous) = event else { fatalError("Missing level") }
                check(edge == .right && abs(previous - last) < 1e-9)
                check(gate.level(edge, from: previous, to: reading.value, at: time) == (index != 2))
                last = reading.value
            }
            check(controls.reads == (mode == .live ? 1 : 0))
            check(controls.writes == (mode == .live ? 3 : 0))
        }
        print("PASS · \(count) haptic thresholds, cooldown, practice and live level checks")
    }
}
