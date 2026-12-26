import EdgeCore

/// A direction command must never take the level read/write path.
private final class SimulatedControls: Controls {
    var reads: [PadEdge] = []
    var writes: [PadEdge] = []
    func read(_ edge: PadEdge) -> Reading? {
        reads.append(edge)
        return Reading(device: 42, value: 0.5)
    }
    func apply(_ value: Double, edge: PadEdge, device: UInt32) -> Bool {
        writes.append(edge)
        return device == 42 && (0...1).contains(value)
    }
    var untouched: Bool { reads.isEmpty && writes.isEmpty }
}

@main
struct DirectionalChecks {
    static func main() {
        var checks = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Directional check failed on line \(line)")
            checks += 1
        }
        func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
        func point(_ x: Double, _ y: Double, path: Int = 1, count: Int = 1,
                   time: Double = 0.03, dragging: Bool = false) -> Sample {
            Sample(count: count, path: path, x: x, y: y, time: time, dragging: dragging)
        }
        func sample(_ side: Side, _ position: Double) -> Sample {
            switch side {
            case .left: point(0.01, position)
            case .right: point(0.99, position)
            case .bottom: point(position, 0.01)
            case .top: point(position, 0.99)
            }
        }
        let lift = point(0, 0, count: 0)
        let simulated = SimulatedControls()
        let locked: [PadEdge] = [.rewrite, .tileX, .tileY, .pairX, .pairY]
        let reversible: [PadEdge] = [.microphone, .clipboard, .tracks, .tabs, .pages, .editor, .zoom]
        let levels: [PadEdge] = [.left, .right, .keyboard]
        check(Set(locked + reversible + levels) == Set(PadEdge.allCases))
        var gate = DirectionGate(start: 0.5)
        check(gate.update(position: .nan, once: false) == nil)
        check(gate.update(position: .infinity, once: false) == nil && gate.direction == nil)

        // Sweep every command on either axis. Gain and precision must never
        // change its distance threshold, including when direction is inverted.
        for channel in locked + reversible {
            let once = locked.contains(channel)
            check(channel.locksDirection == once && !channel.isLevel)
            check(Level(edge: channel, value: 0.5) == nil)
            for side in Side.allCases {
                for inverted in [false, true] {
                    var options = Options()
                    options[side] = EdgeSetting(target: channel, gain: inverted ? 0.4 : 2, inverted: inverted)
                    let settings = GestureSettings(edges: options)
                    check(GestureSettings(values: settings.values) == settings)
                    for sign in [1.0, -1.0] {
                        var engine = Adjustment()
                        func move(_ distance: Double) -> Update {
                            var p = sample(side, 0.5 + sign * distance)
                            p.precise = inverted
                            return engine.feed(p, options: options, mode: .live, practice: [:], controls: simulated)
                        }
                        let positive = (sign > 0) != inverted
                        let forward = Update.command(channel, positive ? .positive : .negative)
                        let reverse = Update.command(channel, positive ? .negative : .positive)
                        check(move(0) == .idle && engine.tracking == channel && !engine.adjusting)
                        check(move(0.09999) == .idle && !engine.adjusting)
                        check(move(0.1) == forward && engine.adjusting)
                        check(move(0.101) == .idle && move(0.099) == .idle)
                        check(move(0.19) == .idle && move(0.09001) == .idle)
                        check(move(0.09) == (once ? .idle : reverse))
                        check(move(-0.02) == .idle && move(0.08) == (once ? .idle : forward))
                        check(engine.feed(lift, options: options, mode: .live,
                                          practice: [:], controls: simulated) == .finished)
                        check(!engine.adjusting && engine.tracking == nil)
                        check(move(0) == .idle && move(-0.10) == reverse)
                    }
                }
            }
        }
        check(simulated.untouched)

        // The shared corner must select exactly the axis on which travel began.
        var dual = Options(top: .pairX)
        dual[.left] = EdgeSetting(target: .clipboard)
        var corner = Adjustment()
        func slide(_ p: Sample) -> Update {
            corner.feed(p, options: dual, mode: .live, practice: [:], controls: simulated)
        }
        check(slide(point(0.01, 0.99)) == .idle && corner.tracking == .clipboard)
        check(slide(point(0.03, 0.985)) == .idle && slide(point(0.07, 0.985)) == .idle)
        check(slide(point(0.11, 0.985)) == .command(.pairX, .positive) && corner.tracking == .pairX)
        check(slide(point(0.11, 0.82)) == .finished && slide(lift) == .idle)
        check(slide(point(0.01, 0.99)) == .idle)
        check(slide(point(0.01, 0.89)) == .command(.clipboard, .negative))
        check(slide(lift) == .finished)
        check(slide(point(0.01, 0.99)) == .idle && slide(point(0.06, 0.94)) == .finished)
        _ = slide(lift)
        dual[.left] = EdgeSetting(target: .left)
        check(slide(point(0.01, 0.99)) == .idle && corner.tracking == .left)
        check(slide(point(0.11, 0.99)) == .command(.pairX, .positive))
        check(corner.tracking == .pairX && simulated.untouched)

        // Precision applies to travel beyond the initial dead zone, and
        // changing it during a slide scales only the new movement.
        for channel in levels {
            check(channel.isLevel && !channel.locksDirection)
            for side in Side.allCases {
                var options = Options()
                options[side] = EdgeSetting(target: channel, gain: 1.6, inverted: true)
                let hardware = SimulatedControls()
                var engine = Adjustment()
                func level(_ position: Double, precise: Bool) -> Double {
                    var p = sample(side, position)
                    p.precise = precise
                    let result = engine.feed(p, options: options, mode: .live,
                                             practice: [:], controls: hardware)
                    guard case let .display(target, reading, _) = result, target == channel else {
                        fatalError("Missing or incorrect level")
                    }
                    return reading.value
                }
                check(engine.feed(sample(side, 0.4), options: options, mode: .live,
                                  practice: [:], controls: hardware) == .idle)
                check(close(level(0.528, precise: true), 0.46))
                check(close(level(0.628, precise: true), 0.42))
                check(close(level(0.528, precise: false), 0.58))
                check(hardware.reads == [channel] && hardware.writes == [channel, channel, channel])
            }
        }

        let ranges: [(ActiveBand, Double, Double)] = [
            (.all, 0, 1), (.lowerThree, 0, 0.75), (.lowerHalf, 0, 0.5), (.lowerQuarter, 0, 0.25),
            (.upperThree, 0.25, 1), (.upperHalf, 0.5, 1), (.upperQuarter, 0.75, 1)
        ]
        let command = Options(top: .tracks)
        // The native bridge provides Float coordinates. Preserve sensor rounding
        // when checking the exact 10% boundary and pre-activation lateral drift.
        func sensorTrace(_ points: [(Float, Float)]) -> [Motion] {
            var g = Recognizer()
            return points.map { x, y in g.feed(point(Double(x), Double(y)), options: command) }
        }
        check(sensorTrace([(0.6, 0.99), (0.7, 0.99)]) == [.armed(.tracks), .command(.tracks, .positive)])
        check(sensorTrace([(0.5, 0.99), (0.501, 0.99), (0.6, 0.94)]) == [.armed(.tracks), .none, .end])

        for (band, lower, upper) in ranges {
            for y in [lower, upper, lower - 0.0001, upper + 0.0001, Double.nan] {
                let allowed = y >= lower && y <= upper
                check(band.includes(y) == allowed)
                var g = Recognizer()
                var p = point(0.01, y)
                p.activeBand = band
                check(g.feed(p, options: Options()) == (allowed ? .armed(.left) : .none))
                if !allowed { check(g.feed(point(0.01, 0.5), options: Options()) == .none) }
            }
            // Vertical band limits cannot disable a horizontal assignment.
            var g = Recognizer()
            var top = point(0.4, 0.99)
            top.activeBand = band
            check(g.feed(top, options: command) == .armed(.tracks))
            check(g.feed(point(0.50, 0.99), options: command) == .command(.tracks, .positive))
        }
        var gateStart = Recognizer()
        var denied = point(0.01, 0.99)
        denied.allowEdgeStart = false
        check(gateStart.feed(denied, options: command) == .none)
        check(gateStart.feed(point(0.12, 0.99), options: command) == .none)
        _ = gateStart.feed(lift, options: command)
        check(gateStart.feed(point(0.50, 0.99), options: command) == .armed(.tracks))
        denied.x = 0.61
        check(gateStart.feed(denied, options: command) == .command(.tracks, .positive))

        for interruption in [point(0.60, 0.99, count: 2), point(0.60, 0.99, path: 3),
                             point(0.60, 0.99, time: 0.5), point(0.60, 0.99, dragging: true),
                             point(0.60, 0.60), point(0.90, 0.99), point(.nan, 0.99)] {
            var engine = Adjustment()
            func feed(_ p: Sample) -> Update {
                engine.feed(p, options: command, mode: .live, practice: [:], controls: simulated)
            }
            check(feed(point(0.5, 0.99)) == .idle && feed(point(0.57, 0.99)) == .idle)
            check(feed(interruption) == .finished && engine.tracking == nil)
            check(feed(point(0.71, 0.99)) == .idle && !engine.adjusting)
            _ = feed(lift)
            check(feed(point(0.5, 0.99)) == .idle && feed(point(0.6, 0.99)) == .command(.tracks, .positive))
            engine.stop()
            check(feed(point(0.5, 0.99)) == .idle && engine.tracking == nil)
        }
        for mode in [Mode.practice, .paused] {
            var engine = Adjustment()
            _ = engine.feed(point(0.50, 0.99), options: command, mode: mode, practice: [:], controls: simulated)
            let result = engine.feed(point(0.62, 0.99), options: command, mode: mode,
                                     practice: [:], controls: simulated)
            check(result == (mode == .practice ? .command(.tracks, .positive) : .idle))
            check(engine.feed(point(0.50, 0.99), options: command, mode: .live,
                              practice: [:], controls: simulated) == .idle)
        }
        check(simulated.untouched)

        let defaults = Feel()
        check(defaults.band == .all && defaults.devices == 0 && defaults.nativeHUD && defaults.haptics)
        check(defaults.micMarker && !defaults.linkedCorners && !defaults.precision && !defaults.gated)
        check(Feel(values: ["band": "unknown", "precision": "bad", "external": "bad"]) == defaults)
        let custom = CornerOptions(width: 0.085, interval: 0.43)
        check(defaults.corners(custom, edgeWidth: 0.1) == custom)
        for band in ActiveBand.allCases {
            for mask: Int32 in 0...3 {
                var feel = Feel()
                feel.band = band
                feel.precision = true
                feel.gated = true
                feel.haptics = false
                feel.micMarker = false
                feel.mouse = mask & 2 != 0
                feel.external = mask & 1 != 0
                feel.linkedCorners = true
                feel.nativeHUD = false
                check(feel.devices == mask && Feel(values: feel.values) == feel)
                check(feel.values["band"] as? String == band.rawValue)
                let linked = feel.corners(custom, edgeWidth: 0.03)
                check(close(linked.width, 0.08) && linked.interval == custom.interval)
                check(feel.corners(custom, edgeWidth: 0.1).width == 0.14)
            }
        }
        print("PASS · \(checks) directional, precision and gesture settings checks")
    }
}
