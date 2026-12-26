import EdgeCore

@main
struct ObjectChecks {
    static func main() {
        var meter = ObjectMeter()
        var tick = 0
        var checks = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Object check failed on line \(line)")
            checks += 1
        }
        func feed(_ pressure: Double, _ frames: Int = 1, count: Int = 1, path: Int = 4) {
            for _ in 0..<frames {
                meter.feed(count: count, path: path, pressure: pressure, time: Double(tick) / 100)
                tick += 1
            }
        }
        func lift() { feed(.nan, 3, count: 0, path: 0) }
        func measured(_ value: Double = 25.625) {
            meter.reset()
            feed(value, 151)
            check(meter.phase == .stable && meter.value == value && meter.held == nil)
        }
        func lost() {
            lift()
            check(meter.phase == .lost && meter.held == nil && meter.value == nil)
        }

        lift()
        check(meter.phase == .waiting && meter.value == nil && meter.held == nil)
        feed(25.625, 150)
        check(meter.phase == .settling && meter.value == nil)
        feed(25.625)
        check(meter.phase == .stable && meter.value == 25.625)
        lift()
        meter.expire(at: Double(tick) / 100 + 1)
        check(meter.phase == .waiting && meter.value == nil && meter.held == 25.625)
        feed(8)
        check(meter.phase == .settling && meter.held == nil)
        lost()
        measured(1)
        measured(200)
        meter.reset()
        for i in 0...150 { feed([20.25, 19.5, 21.0][i % 3]) }
        check(meter.phase == .stable && meter.value == 20.25)
        feed(12, 12) // Brief removal transient followed by an explicit lift.
        check(meter.phase == .settling && meter.value == nil && meter.held == nil)
        lift()
        check(meter.held == 20.25)
        measured()
        feed(20, 24) // Lift exactly 0.25 seconds after the last stable sample.
        lost()
        measured()
        feed(30)
        lost()

        // A spike, excessive jitter, or gradual decay inside the noise band cannot qualify.
        meter.reset()
        feed(40, 100)
        feed(44)
        feed(40, 100)
        check(meter.phase == .settling && meter.value == nil)
        feed(40, 51)
        check(meter.phase == .stable && meter.value == 40)
        meter.reset()
        for i in 0...200 { feed(i.isMultiple(of: 2) ? 20 : 23) }
        check(meter.value == nil)
        lost()
        for i in 0...300 { feed(25 - Double(i) * 0.006 + (i.isMultiple(of: 2) ? 0.1 : -0.1)) }
        check(meter.phase == .settling && meter.value == nil)
        lost()
        for i in 0...300 { feed(25 - Double(i) * 0.001) }
        check(meter.phase == .settling && meter.value == nil)
        lost()
        measured()
        for i in 1...80 { feed(25.625 - Double(i) * 0.2) }
        check(meter.value == nil)
        lost()

        for bad in [0.0, 0.99, -1, .nan, .infinity, -.infinity, 200.01] {
            measured()
            feed(bad)
            check(meter.phase == (bad == 200.01 ? .overload : .invalid))
            check(meter.value == nil && meter.held == nil)
            lost()
        }
        measured()
        feed(0)
        feed(25.625, 120)
        check(meter.phase == .settling && meter.value == nil)
        lost()
        measured()
        feed(.nan, count: 2)
        check(meter.phase == .multiple && meter.value == nil)
        feed(25.625, 160)
        check(meter.phase == .multiple && meter.value == nil)
        lost()
        measured()
        feed(25.625, path: 8)
        check(meter.phase == .multiple && meter.value == nil)
        lost()

        measured()
        meter.expire(at: Double(tick) / 100 + 0.10)
        check(meter.phase == .stable)
        meter.expire(at: Double(tick) / 100 + 0.31)
        check(meter.phase == .lost && meter.value == nil && meter.held == nil)
        lost()
        measured()
        tick += 35
        feed(25.625)
        check(meter.phase == .settling && meter.value == nil)
        lost()
        for bad in [Double.nan, .infinity, -1, 0] {
            measured()
            meter.feed(count: 1, path: 4, pressure: 25.625, time: bad)
            check(meter.phase == .invalid && meter.value == nil)
            lost()
        }
        meter.reset()
        for i in 0...8 {
            for _ in 0..<20 {
                meter.feed(count: 1, path: 0, pressure: 3, time: Double(i) / 5)
            }
        }
        check(meter.phase == .settling && meter.value == nil)
        measured()
        meter.reset()
        check(meter.phase == .waiting && meter.value == nil && meter.held == nil)
        print("PASS · \(checks) object checks")
    }
}
