import EdgeCore

@main
struct ScaleChecks {
    static func main() {
        var meter = ScaleMeter()
        var checks = 0
        var tick = 0

        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Scale check failed on line \(line)")
            checks += 1
        }
        func feed(_ pressure: Double, _ frames: Int = 1, count: Int = 1, path: Int = 1) {
            for _ in 0..<frames {
                meter.feed(count: count, path: path, pressure: pressure, time: Double(tick) / 100)
                tick += 1
            }
        }
        func measured() {
            meter.reset()
            feed(12, 65)
            feed(39, 55)
            check(meter.phase == .stable && meter.grams == 27 && meter.held == nil)
        }

        check(meter.phase == .waiting && meter.grams == nil && meter.held == nil)
        feed(12, 30)
        feed(130) // isolated in-range spike during tare
        feed(12, 29)
        check(meter.phase == .zeroing && meter.zero == nil && meter.grams == nil)
        feed(12)
        check(meter.phase == .ready && meter.zero == 12 && meter.grams == 0)
        feed(37, 10)
        check(meter.phase == .settling && meter.grams == 25)
        for i in 0..<50 { feed([36.5, 37, 37.5][i % 3]) }
        check(meter.phase == .stable && meter.grams == 25)
        feed(190)
        check(meter.phase == .stable && meter.grams == 25)
        feed(10, 8)
        check(meter.phase == .ready && meter.grams == 0)
        feed(0, 3, count: 0)
        check(meter.phase == .waiting && meter.zero == nil && meter.grams == nil && meter.held == 25)
        meter.expire(at: Double(tick) / 100 + 1)
        check(meter.held == 25)
        feed(9)
        check(meter.phase == .zeroing && meter.held == nil)
        feed(9, 65)
        feed(25, 12)
        feed(0, count: 0)
        check(meter.held == nil)

        measured()
        meter.tare()
        check(meter.phase == .zeroing && meter.zero == nil && meter.grams == nil)
        feed(39, 61)
        check(meter.phase == .ready && meter.zero == 39)
        feed(0, count: 0)
        check(meter.held == nil)
        feed(40, 100)
        check(meter.phase == .zeroing && meter.grams == nil && meter.zero == nil)
        for i in 0..<90 { feed(i.isMultiple(of: 2) ? 5 : 20) }
        check(meter.zero == nil)
        feed(0, 25)
        check(meter.phase == .invalid && meter.grams == nil && meter.zero == nil)

        measured()
        feed(0)
        check(meter.grams == nil && meter.zero == 12)
        feed(39)
        check(meter.phase == .stable && meter.grams == 27)
        feed(201)
        check(meter.phase == .overload && meter.grams == nil)
        feed(39)
        check(meter.grams == 27 && meter.zero == 12)
        feed(200, 55)
        check(meter.phase == .stable && meter.grams == 188)
        feed(200.01, 25)
        check(meter.phase == .overload && meter.grams == nil && meter.zero == nil)
        feed(0, count: 0)
        check(meter.held == nil)
        measured()
        feed(0, 25)
        check(meter.phase == .invalid && meter.zero == nil && meter.grams == nil)
        feed(12)
        check(meter.phase == .zeroing && meter.grams == nil)

        measured()
        feed(16, path: 2)
        check(meter.phase == .zeroing && meter.zero == nil && meter.grams == nil)
        feed(0, count: 0)
        check(meter.held == nil)
        measured()
        feed(12, count: 2)
        check(meter.phase == .multiple && meter.zero == nil && meter.grams == nil)
        feed(12)
        check(meter.phase == .zeroing && meter.grams == nil)
        for invalid in [Double.nan, .infinity, -.infinity, -1] {
            measured()
            feed(invalid)
            check(meter.phase == .invalid && meter.grams == nil && meter.zero == nil)
        }

        measured()
        meter.expire(at: Double(tick) / 100 + 0.10)
        check(meter.grams == 27)
        meter.expire(at: Double(tick) / 100 + 0.31)
        check(meter.phase == .waiting && meter.grams == nil && meter.zero == nil && meter.held == nil)
        measured()
        tick += 40
        feed(39)
        check(meter.phase == .zeroing && meter.grams == nil && meter.zero == nil)
        measured()
        tick += 22
        feed(0)
        tick += 11
        feed(18)
        check(meter.phase == .zeroing && meter.grams == nil && meter.zero == nil)
        for invalid in [Double.nan, .infinity, -1, 0] {
            measured()
            meter.feed(count: 1, path: 1, pressure: 39, time: invalid)
            check(meter.phase == .invalid && meter.grams == nil && meter.zero == nil)
        }
        meter.reset()
        for t in [0.0, 0.2, 0.4, 0.6, 0.8] {
            for _ in 0..<20 { meter.feed(count: 1, path: 1, pressure: 10, time: t) }
        }
        check(meter.phase == .zeroing && meter.zero == nil)
        measured()
        meter.reset()
        check(meter.phase == .waiting && meter.grams == nil && meter.held == nil && meter.zero == nil)
        print("PASS · \(checks) scale checks")
    }
}
