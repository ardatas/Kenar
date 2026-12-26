import EdgeCore

@main
struct FocusChecks {
    static func main() {
        var gate = FocusGuard()
        var checks = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Focus check failed on line \(line)")
            checks += 1
        }
        func frame(_ time: Double, _ count: Int = 1, path: Int = 1) -> Sample {
            Sample(count: count, path: path, x: 0.01, y: 0.4, time: time)
        }
        func accept(_ time: Double, _ count: Int = 1, path: Int = 1) -> Bool {
            gate.accepts(frame(time, count, path: path))
        }

        // Without an activation the recognizer sees all valid frames.
        check(accept(0) && accept(0.01, 2) && accept(0.02, 0))
        gate.switched(at: 0.03)
        check(accept(0.030001))
        check(accept(0.04, 0))
        gate.switched(at: 0.05)
        gate.switched(at: 0.06)
        check(accept(0.061))

        // Changing path, releasing one finger, and switching applications
        // again must not transfer an existing stroke to the next profile.
        gate.switched(at: 0.07)
        check(!accept(0.08))
        check(!accept(0.09, 2))
        check(!accept(0.10, path: 4))
        gate.switched(at: 0.11)
        check(!accept(0.12, path: 5))
        check(accept(0.13, 0))
        check(accept(0.14, path: 5))

        // An entire contact, including its release, was waiting on the main queue.
        gate.reset()
        gate.switched(at: 10)
        check(!accept(9.95))
        check(!accept(9.96, 2))
        check(!accept(9.97, 0))
        check(accept(10.0001))
        gate.switched(at: 10.1)
        check(!accept(10.05, 0))
        check(!accept(10.08, path: 7))
        check(!accept(10.12, path: 7))
        check(accept(10.13, 0))
        check(accept(10.14))

        // Timestamp ties with the switch are ambiguous. Treat them as stale.
        gate.reset()
        gate.switched(at: 20)
        check(!accept(20) && !accept(20.001))
        check(accept(20.002, 0) && accept(20.003))
        gate.switched(at: 20.01)
        check(!accept(20.01, 0))
        check(accept(20.011))

        // An older queued lift must not release a more recent trapped contact.
        gate.reset()
        gate.switched(at: 30)
        check(!accept(29.98))
        check(!accept(29.97, 0))
        check(!accept(30.01))
        check(!accept(.nan, 0) && !accept(.infinity, 0) && !accept(-1, 0))
        check(!accept(30.02, -1) && !accept(30.03))
        gate.switched(at: 29)
        gate.switched(at: .nan)
        gate.switched(at: .infinity)
        check(!accept(30.04))
        check(accept(30.05, 0) && accept(30.06))

        // Even long gestures remain blocked if contact samples keep arriving.
        gate.reset()
        check(accept(40))
        gate.switched(at: 40.01)
        for t in [40.3, 40.6, 40.9, 41.2, 41.5, 41.8, 42.0] { check(!accept(t)) }
        check(!accept(42.35))
        check(accept(42.701)) // Lift lost, stream silent for more than 350 ms.
        gate.switched(at: 44)
        check(accept(44.001)) // The last contact was already stale at activation.
        gate.switched(at: 44.01)
        check(!accept(44.02))
        gate.reset()
        check(accept(0)) // A new stream may have a different clock origin.

        // On a device change the C bridge sends cancellation, release and new
        // down with the same timestamp. The new surface must work immediately.
        gate.switched(at: 0.1)
        check(!accept(0.15, 2) && accept(0.15, 0) && accept(0.15))
        gate.switched(at: 0.2)
        check(!accept(0.19, 2) && !accept(0.19, 0) && !accept(0.19))
        check(!accept(0.21))
        check(accept(0.22, 0))

        // An ordinary center touch in app A must not become an edge action in B.
        gate.reset()
        var recognizer = Recognizer()
        var options = Options()
        options[.left] = EdgeSetting(target: .clipboard)
        func motion(_ time: Double, _ x: Double, _ y: Double, count: Int = 1) -> Motion {
            let p = Sample(count: count, path: 1, x: x, y: y, time: time)
            return gate.accepts(p) ? recognizer.feed(p, options: options) : .none
        }
        check(motion(50, 0.5, 0.5) == .none)
        gate.switched(at: 50.01)
        recognizer = Recognizer()
        check(motion(50.02, 0.01, 0.5) == .none && motion(50.03, 0.01, 0.65) == .none)
        check(motion(50.04, 0, 0, count: 0) == .none)
        check(motion(50.05, 0.01, 0.5) == .armed(.clipboard))
        check(motion(50.06, 0.01, 0.65) == .command(.clipboard, .positive))
        print("PASS · \(checks) application focus and queued-input checks")
    }
}
