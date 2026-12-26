import EdgeCore

@main
struct DirectChecks {
    static func main() {
        var run = DirectWeighing()
        run.tick(0.5)
        precondition(run.phase == .clear)
        run.tick(1)
        precondition(run.phase == .place)
        run.tick(6)
        precondition(run.phase == .absent && run.result == nil)
        for i in 0...200 { run.force(0, time: 7 + Double(i) / 100) }
        run.tick(9.01)
        precondition(run.phase == .absent && run.result == nil)
        for i in 0...200 {
            let time = 10 + Double(i) / 100
            run.force(15, time: time)
            run.contact(true, time: time)
            run.tick(time + 0.001)
        }
        precondition(run.phase == .contact && run.result == nil)
        run.contact(false, time: 12.01)
        for i in 0...70 { run.force(15, time: 12.02 + Double(i) / 100) }
        run.tick(12.8)
        precondition(run.phase == .clear && run.result == nil)
        for i in 0...150 { run.force(10, time: 13 + Double(i) / 100) }
        run.tick(14.51)
        precondition(run.phase == .settling && run.result == nil)
        run.contact(true, time: 14.52)
        run.tick(14.7)
        precondition(run.phase == .contact && run.result == nil)
        run.contact(false, time: 15)
        for i in 0...170 { run.force(10, time: 16 + Double(i) / 100) }
        run.tick(17.71)
        precondition(run.phase == .stable && run.result == 10)
        run.force(20, time: 18)
        run.tick(40)
        precondition(run.result == 10)
        run = DirectWeighing(start: 0, touched: true)
        run.tick(0.5)
        for i in 0...160 { run.force(10, time: 2 + Double(i) / 100) }
        run.tick(4)
        precondition(run.result == nil && run.phase == .unstable)
        run.force(201, time: 5)
        run.tick(5.01)
        precondition(run.phase == .excessive && run.result == nil)
        let reference = MassReference(units: 10, grams: 8.5)!
        precondition(reference.estimate(20) == 17 && reference.estimate(0) == nil)
        precondition(reference.estimate(.nan) == nil && reference.estimate(1) == nil)
        precondition(MassReference(units: 0, grams: 10) == nil)
        precondition(MassReference(units: 5, grams: .infinity) == nil)
        print("PASS · contact veto, missing and stale force, arming, stable capture and relative mass")
    }
}
