import EdgeCore

@main
struct TimelineChecks {
    static func main() { runChecks() }

    private static func runChecks() {
        var timeline = Timeline()
        var checks = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Timeline check failed on line \(line)")
            checks += 1
        }
        func feed(_ t: Double, _ x: Double, _ y: Double = 0.98, side: Side? = .top,
                  width: Double = 0.045, corners: Double = 0.08,
                  setting: EdgeSetting = EdgeSetting(target: nil),
                  count: Int = 1, path: Int = 1, drag: Bool = false,
                  allowed: Bool = true, precise: Bool = false) -> Timeline.Event {
            var sample = Sample(count: count, path: path, x: x, y: y, time: t, dragging: drag)
            sample.allowEdgeStart = allowed
            sample.precise = precise
            sample.activeBand = .lowerQuarter
            return timeline.feed(sample, side: side, width: width, setting: setting, cornerWidth: corners)
        }
        func lift() -> Timeline.Event { feed(2, 0, 0, side: nil, count: 0) }
        func clear() -> Bool { !timeline.tracking && !timeline.committed && !timeline.boosting }
        func rejected(_ event: Timeline.Event) {
            check(event == .idle && clear())
            check(feed(0.1, 0.5) == .idle && clear())
            check(lift() == .idle)
        }
        rejected(feed(0, 0.5, 0.5))
        rejected(feed(0, 0.5, allowed: false))
        rejected(feed(0, 0.5, drag: true))
        rejected(feed(0, 0.5, count: 2))
        rejected(feed(0, 0.5, side: nil))
        rejected(feed(0, 0.01, side: .left))
        rejected(feed(0, 0.99, side: .right))
        rejected(feed(0, 0.5, side: .bottom))
        rejected(feed(0, 0.5, width: .nan))
        rejected(feed(0, .nan))
        rejected(feed(0, 0.5, .infinity))
        rejected(feed(.nan, 0.5))
        check(feed(0, 0.4, Double(Float(0.955))) == .idle && timeline.tracking)
        check(feed(0.1, 0.428, 0.955, allowed: false) == .idle && timeline.committed)
        check(feed(0.2, 0.45) == .seek(1))
        check(lift() == .idle && clear())

        for side in [Side.top, .bottom] {
            let y = side == .top ? 0.98 : 0.02
            for x in [0.03, 0.97] {
                check(feed(0, x, y, side: side) == .idle && timeline.tracking && !timeline.committed)
                check(feed(0.2, x + 0.003, y, side: side) == .idle)
                check(feed(0.449, x, y, side: side) == .idle && !timeline.committed)
                check(feed(0.45, x, y, side: side) == .boost && timeline.boosting && timeline.committed)
                check(feed(0.7, x, y, side: side) == .idle && timeline.boosting)
                check(lift() == .restore && clear() && lift() == .idle)
            }
            for inverted in [true, false] {
                let setting = EdgeSetting(target: nil, inverted: inverted)
                for sign in [1.0, -1.0] {
                    for (dt, step) in [(0.2, 1), (0.08, 5), (0.02, 10)] {
                        let delta = (sign > 0) != inverted ? step : -step
                        check(feed(0, 0.5, y, side: side, setting: setting) == .idle)
                        check(feed(dt, 0.5 + sign * 0.05, y, side: side, setting: setting) == .seek(delta))
                        check(timeline.committed && !timeline.boosting)
                        let time = dt + min(dt * 2, 0.30)
                        check(feed(time, 0.5 + sign * 0.15, y, side: side, setting: setting) == .seek(delta * 2))
                        check(lift() == .idle && clear())
                    }
                }
            }
        }

        func interrupted(_ interrupt: () -> Timeline.Event) {
            check(feed(0, 0.03) == .idle && feed(0.2, 0.03) == .idle && feed(0.45, 0.03) == .boost)
            check(interrupt() == .restore && clear())
            check(feed(0.9, 0.03) == .idle && clear())
            check(timeline.cancel() == .idle && lift() == .idle)
        }
        interrupted { timeline.cancel() }
        interrupted { feed(0.5, 0.03, path: 3) }
        interrupted { feed(0.5, 0.03, count: 2) }
        interrupted { feed(0.5, 0.03, drag: true) }
        interrupted { feed(0.5, 0.07) }
        interrupted { feed(0.5, 0.03, 0.95) }
        interrupted { feed(0.5, 0.03, side: nil) }
        interrupted { feed(0.5, 0.03, 0.02, side: .bottom) }
        interrupted { feed(0.5, 0.03, width: 0.05) }
        interrupted { feed(0.5, 0.03, corners: 0.1) }
        interrupted { feed(0.5, 0.03, setting: EdgeSetting(target: .right)) }
        interrupted { feed(0.5, 0.03, setting: EdgeSetting(target: nil, gain: 1.2)) }
        interrupted { feed(0.5, 0.03, setting: EdgeSetting(target: nil, inverted: true)) }
        interrupted { feed(0.4, 0.03) }
        interrupted { feed(0.8, 0.03) }
        interrupted { feed(0.5, .nan) }
        interrupted { feed(.infinity, 0.03) }

        // A hold cannot be acquired after moving, entering a corner or starting centrally.
        for (start, middle) in [(0.5, 0.5), (0.085, 0.075), (0.03, 0.052)] {
            check(feed(0, start) == .idle && feed(0.2, middle) == .idle)
            check(feed(0.46, middle) == .idle && !timeline.boosting)
            check(lift() == .idle)
        }
        check(feed(0, 0.01) == .idle && feed(0.1, 0.065) == .seek(5))
        check(feed(0.3, 0.065) == .idle && feed(0.5, 0.065) == .idle && !timeline.boosting)
        check(lift() == .idle)
        // Small vertical settling is now tolerated until the vertical dead zone.
        check(feed(0, 0.99) == .idle && feed(0.05, 0.985, 0.96) == .idle && timeline.tracking)
        check(feed(0.08, 0.985, 0.952) == .idle && clear())
        check(feed(0.1, 0.90) == .idle && clear() && lift() == .idle)
        check(feed(0, 0.5) == .idle && feed(0.1, 0.53, 0.95) == .idle && clear())
        check(lift() == .idle)
        check(feed(0, 0.5) == .idle && feed(0.1, 0.80) == .idle && clear() && lift() == .idle)

        // A corner landing can sit behind the edge band. Keep the extra
        // space hold-only and cancel before a competing vertical command.
        for side in [Side.top, .bottom] {
            for x in [0.04, 0.96] {
                func sample(_ t: Double, _ depth: Double, _ dx: Double = 0) -> Timeline.Event {
                    feed(t, x + dx, side == .top ? 1 - depth : depth, side: side)
                }
                check(sample(0, 0.065) == .idle && timeline.tracking)
                check(sample(0.15, 0.085, 0.004) == .idle && timeline.tracking)
                check(sample(0.35, 0.073) == .idle)
                check(sample(0.46, 0.07) == .boost && timeline.boosting)
                check(sample(0.67, 0.087) == .idle && timeline.boosting)
                check(lift() == .restore && clear())
                check(sample(0, 0.07) == .idle && sample(0.1, 0.042) == .idle && clear())
                check(lift() == .idle)
                check(sample(0, 0.065) == .idle)
                check(sample(0.1, 0.065, x < 0.5 ? 0.06 : -0.06) == .idle && clear())
                check(lift() == .idle)
                check(sample(0, 0.085) == .idle && clear())
                check(lift() == .idle)
                check(sample(0, 0.04) == .idle && sample(0.2, 0.061) == .idle)
                check(sample(0.45, 0.063) == .boost)
                check(sample(0.5, 0.071) == .restore && clear())
                check(lift() == .idle)
            }
        }

        // Gain and mid-stroke precision scale only new movement.
        let high = EdgeSetting(target: nil, gain: 2)
        check(feed(0, 0.4, setting: high) == .idle && feed(0.2, 0.45, setting: high) == .seek(2))
        check(lift() == .idle)
        check(feed(0, 0.4) == .idle && feed(0.2, 0.44) == .idle && timeline.committed)
        check(feed(0.3, 0.47, precise: true) == .idle && feed(0.4, 0.48, precise: true) == .seek(1))
        check(lift() == .idle)
        check(feed(0, 0.4) == .idle && feed(0.2, 0.60, precise: true) == .seek(5))
        check(lift() == .idle)

        // Jitter near an extremum does not consume travel or retrigger a step.
        check(feed(0, 0.5) == .idle && feed(0.2, 0.57) == .seek(1))
        check(feed(0.22, 0.56) == .idle && feed(0.24, 0.57) == .idle)
        check(feed(0.32, 0.60) == .seek(1))
        check(feed(0.4, 0.58) == .idle && feed(0.48, 0.551) == .idle)
        check(feed(0.52, 0.55) == .seek(-1))
        check(feed(0.6, 0.50, 0.88) == .idle && clear() && lift() == .idle)
        check(feed(0, 0.01) == .idle)
        for i in 1...4 {
            check(feed(0.04 * Double(i), 0.01 + 0.20 * Double(i)) == .seek(30))
        }
        check(feed(0.20, 0.91) == .idle && timeline.committed)
        check(feed(0.24, 0.81) == .seek(-20))
        check(timeline.cancel() == .idle && clear() && lift() == .idle)
        print("PASS · \(checks) timeline checks")
    }
}
