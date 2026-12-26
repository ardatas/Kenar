import EdgeCore

@main
struct CornerChecks {
    static func main() {
        let all = Set(Corner.allCases)
        var detector = CornerDetector()
        var checks = 0

        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Corner check failed on line \(line)")
            checks += 1
        }
        func touch(_ time: Double, _ x: Double = 0.02, _ y: Double = 0.97,
                   path: Int = 1, count: Int = 1, drag: Bool = false) -> Sample {
            Sample(count: count, path: path, x: x, y: y, time: time, dragging: drag)
        }
        func lift(_ time: Double) -> Sample { touch(time, 0, 0, path: 0, count: 0) }
        func feed(_ sample: Sample, _ enabled: Set<Corner>? = nil,
                  options: CornerOptions = CornerOptions()) -> Corner? {
            detector.feed(sample, enabled: enabled ?? all, options: options)
        }
        func firstTap() {
            detector.reset()
            check(feed(touch(0)) == nil)
            check(feed(lift(0.06)) == nil)
        }

        let points: [(Corner, Double, Double)] = [
            (.topLeft, 0.02, 0.97), (.topRight, 0.97, 0.97),
            (.bottomLeft, 0.02, 0.02), (.bottomRight, 0.97, 0.02)
        ]
        for (corner, x, y) in points {
            detector.reset()
            check(feed(touch(0, x, y)) == nil && detector.tracking == corner)
            check(feed(lift(0.06)) == nil && detector.tracking == nil)
            check(feed(lift(0.07)) == nil)
            check(feed(touch(0.16, x, y, path: 3)) == nil && detector.tracking == corner)
            check(feed(touch(0.18, x + 0.01, y, path: 3)) == nil)
            check(feed(lift(0.23)) == corner && detector.tracking == nil)
            check(feed(lift(0.24)) == nil)
            check(feed(touch(0.3, x, y)) == nil && feed(lift(0.36)) == nil)
        }

        for interruption in [
            touch(0.18, count: 2), touch(0.18, drag: true), touch(0.18, path: 9),
            touch(0.18, 0.02, 0.946), touch(0.18, 0.045, 0.97), touch(0.18, 0.96, 0.96),
            touch(0.18, .nan, 0.97), touch(0.18, -0.02, 0.97), touch(0.10), touch(.nan)
        ] {
            firstTap()
            check(feed(touch(0.16)) == nil)
            check(feed(interruption) == nil && detector.tracking == nil)
            check(feed(touch(0.21)) == nil && detector.tracking == nil)
            check(feed(lift(0.24)) == nil)
            check(feed(touch(0.31)) == nil && feed(lift(0.37)) == nil)
        }

        firstTap()
        check(feed(touch(0.16, 0.5, 0.5)) == nil && feed(touch(0.18)) == nil)
        check(detector.tracking == nil && feed(lift(0.23)) == nil)
        firstTap()
        check(feed(touch(0.16), [.bottomRight]) == nil && detector.tracking == nil)
        check(feed(lift(0.23)) == nil)
        firstTap()
        check(feed(touch(0.16)) == nil && feed(lift(0.23), []) == nil)
        firstTap()
        check(feed(touch(0.16)) == nil && feed(lift(0.44)) == nil)
        firstTap()
        check(feed(touch(0.46)) == nil && feed(lift(0.52)) == nil)
        firstTap()
        check(feed(touch(0.07)) == nil && feed(lift(0.14)) == nil)
        firstTap()
        check(feed(touch(0.16, 0.95, 0.03)) == nil && feed(lift(0.23)) == nil)
        firstTap()
        detector.reset()
        check(feed(touch(0.16)) == nil && feed(lift(0.23)) == nil)
        firstTap()
        var edge = Recognizer()
        let start = touch(0.16), slide = touch(0.20, 0.02, 0.93)
        check(feed(start) == nil && edge.feed(start, options: Options()) == .armed(.left))
        check(feed(slide) == nil && detector.tracking == nil)
        guard case .begin(.left, _) = edge.feed(slide, options: Options()) else {
            fatalError("Corner tap interfered with the edge slide")
        }
        check(feed(lift(0.25)) == nil)

        let standard = CornerOptions()
        let narrow = CornerOptions(width: 0.05, interval: 0.18)
        let wide = CornerOptions(width: 0.14, interval: 0.50)
        check(standard.width == 0.08 && standard.interval == 0.32)
        check(CornerOptions(width: -1, interval: 0) == narrow)
        check(CornerOptions(width: 0.20, interval: 1) == wide)
        check(CornerOptions(width: .nan, interval: .nan) == standard)
        check(CornerOptions(width: 0.12, interval: .infinity) == CornerOptions(width: 0.12))
        check(CornerOptions(width: .nan, interval: 0.41) == CornerOptions(interval: 0.41))

        func pair(_ options: CornerOptions, _ x: Double = 0.02, _ y: Double = 0.97,
                  gap: Double = 0.1, duration: Double = 0.06) -> Corner? {
            detector.reset()
            let release = 86_400.0
            let second = release + gap
            check(feed(touch(release - 0.05, x, y), options: options) == nil)
            check(feed(lift(release), options: options) == nil)
            check(feed(touch(second, x, y), options: options) == nil)
            return feed(lift(second + duration), options: options)
        }

        check(pair(narrow, 0.05, 0.95) == .topLeft)
        check(pair(narrow, 0.06, 0.98) == nil)
        check(pair(narrow, 0.98, 0.06) == nil)
        check(pair(standard, 0.92, 0.08) == .bottomRight)
        check(pair(standard, 0.88, 0.88) == nil)
        check(pair(wide, 0.12, 0.88) == .topLeft)
        check(pair(wide, 0.88, 0.88) == .topRight)
        check(pair(wide, 0.12, 0.12) == .bottomLeft)
        check(pair(wide, 0.88, 0.12) == .bottomRight)
        check(pair(wide, 0.15, 0.96) == nil)
        for options in [narrow, standard, wide] {
            check(pair(options, gap: options.interval) == .topLeft)
            check(pair(options, gap: options.interval + 0.001) == nil)
            check(pair(options, gap: 0.02) == nil)
            check(pair(options, duration: 0.005) == nil)
            check(pair(options, duration: 0.23) == nil)
        }
        firstTap()
        check(feed(touch(0.16), options: wide) == nil)
        check(feed(lift(0.23), options: wide) == nil)
        detector.reset()
        check(feed(touch(0), options: narrow) == nil && detector.tracking == .topLeft)
        check(feed(touch(0.04), options: wide) == nil && detector.tracking == nil)
        check(feed(touch(0.06), options: wide) == nil && detector.tracking == nil)
        detector.reset()
        check(feed(touch(0.01, 0.10, 0.9), options: wide) == nil && detector.tracking == .topLeft)
        check(feed(touch(0.04, 0.125, 0.9), options: wide) == nil && detector.tracking == nil)
        print("PASS · \(checks) corner checks")
    }
}
