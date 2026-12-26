import EdgeCore

var total = 0
@MainActor func check(_ value: Bool, _ why: String, line: Int = #line) {
    if !value { fatalError("Line \(line): \(why)") }
    total += 1
}

func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.00001 }

func point(_ x: Double, _ y: Double, _ t: Double = 0.02, path: Int = 1, n: Int = 1,
           drag: Bool = false) -> Sample {
    Sample(count: n, path: path, x: x, y: y, time: t, dragging: drag)
}

let normal = Options()
let lift = point(0, 0, n: 0)
for edge in [PadEdge.left, .right] {
    let x = edge == .left ? 0.02 : 0.98
    var g = Recognizer()
    check(g.feed(point(x, 0.75), options: normal) == .armed(edge), "arms on the correct side")
    check(g.feed(point(x, 0.76), options: normal) == .none, "dead zone")
    guard case let .begin(side, amount) = g.feed(point(x, 0.80), options: normal) else { fatalError("start") }
    check(side == edge && close(amount, 0.022), "no absolute jump")
    check(g.feed(point(x, 0.801), options: normal) == .none, "noise suppressed")
    guard case let .step(_, delta) = g.feed(point(x, 0.75), options: normal) else { fatalError("step") }
    check(close(delta, -0.05), "down")
    check(g.feed(lift, options: normal) == .end, "lift")
    check(g.feed(lift, options: normal) == .none, "no duplicate ends")
    check(g.feed(point(x, 0.6), options: normal) == .armed(edge), "fresh contact")
    guard case let .begin(_, d) = g.feed(point(x, 0.5), options: Options(gain: 1.5)) else { fatalError("down") }
    check(close(d, -0.108), "gain and sign")
}

for p in [point(0.5, 0.3), point(0.02, 0.3, n: 2), point(0.02, 0.3, drag: true),
          point(-0.2, 0.2), point(0.01, .nan), point(.nan, 0.8), point(0.2, 0.3, .infinity)] {
    var g = Recognizer()
    check(g.feed(p, options: normal) == .none, "invalid, centre, multi or drag")
    check(g.feed(point(0.01, 0.4), options: normal) == .none, "no rearm")
    _ = g.feed(lift, options: normal)
    check(g.feed(point(0.01, 0.4), options: normal) == .armed(.left), "release unlocks")
}

for p in [point(0.01, 0.3, n: 2), point(0.01, 0.3, path: 9), point(0.25, 0.3),
          point(0.03, 0.5, 0.6), point(0.01, 0.99), point(0.02, 0.45, drag: true), point(0.02, 0.4, -1)] {
    var g = Recognizer()
    _ = g.feed(point(0.02, 0.30), options: normal)
    _ = g.feed(point(0.02, 0.37), options: normal)
    check(g.feed(p, options: normal) == .end, "cancel invalid active contact")
    check(g.feed(point(0.01, 0.5), options: normal) == .none, "remain blocked")
}

var g = Recognizer()
check(g.feed(point(0.01, 0.3), options: Options(left: false)) == .none, "left disabled")
_ = g.feed(lift, options: normal)
check(g.feed(point(0.99, 0.3), options: Options(right: false)) == .none, "right disabled")
_ = g.feed(lift, options: normal)
check(g.feed(point(0.06, 0.7), options: Options(width: 0.08)) == .armed(.left), "custom width")
check(g.feed(point(0.09, 0.71), options: Options(width: 0.08)) == .end, "horizontal swipe rejected")
check(Options(width: .nan, gain: .nan) == normal, "invalid preferences")
check(Options(width: 2, gain: 3).width == 0.10 && Options(gain: 3)[.left].gain == 2, "preference bounds")
check(Level(edge: .right, value: .nan) == nil, "invalid hardware result")
var volume = Level(edge: .right, value: 0.96)!
volume.move(by: 0.12)
check(volume.value == 1, "upper clamp")
volume.move(by: -0.05)
check(close(volume.value, 0.95), "reverse immediately at end stop")
volume.move(by: -2)
check(volume.value == 0, "volume floor")
var display = Level(edge: .left, value: 0.2)!
display.move(by: -2)
check(display.value == 0.05, "brightness floor")
var dim = Level(edge: .left, value: 0.02)!
dim.move(by: -0.1)
check(dim.value == 0.02, "down never raises existing low brightness")
dim.move(by: 0.01)
check(dim.value == 0.05, "brighten to safe minimum")

final class FakeControls: Controls {
    var values: [PadEdge: Double] = [.left: 0.65, .right: 0.42]
    var id: UInt32 = 7
    var readCount = 0
    var writes = 0
    var unavailable = false
    func read(_ edge: PadEdge) -> Reading? {
        readCount += 1
        return unavailable ? nil : Reading(device: id, value: values[edge]!)
    }
    func apply(_ value: Double, edge: PadEdge, device: UInt32) -> Bool {
        guard device == id else { return false }
        writes += 1
        values[edge] = value
        return true
    }
}

let hardware = FakeControls()
var engine = Adjustment()
@MainActor func send(_ sample: Sample, _ mode: Mode) -> Update {
    engine.feed(sample, options: normal, mode: mode, practice: [.right: 0.25], controls: hardware)
}

for mode in [Mode.paused, Mode.practice] {
    _ = send(lift, mode)
    _ = send(point(0.98, 0.4), mode)
    let change = send(point(0.98, 0.5), mode)
    if mode == .practice {
        guard case let .display(.right, level, previous) = change else { fatalError("no preview") }
        check(close(previous, 0.25), "initial feedback uses the actual preview baseline")
        check(close(level.value, 0.322), "preview uses its own baseline")
    }
    _ = send(lift, mode)
    check(hardware.readCount == 0 && hardware.writes == 0, "inactive modes never access output")
}
_ = send(lift, .live)
_ = send(point(0.98, 0.5), .live)
_ = send(point(0.98, 0.51), .live)
check(hardware.readCount == 0, "no read before threshold")
_ = send(point(0.98, 0.6), .live)
_ = send(point(0.98, 0.7), .live)
check(hardware.readCount == 1 && hardware.writes == 2, "one read per gesture")
check(close(hardware.values[.right]!, 0.592), "value relative to hardware")
check(hardware.values[.left] == 0.65, "independent edges")
hardware.id = 9
check(send(point(0.98, 0.8), .live) == .unavailable(.right), "device swap aborts")
check(hardware.writes == 2 && !engine.adjusting, "no write on different device")
check(engine.holdingAfterFailure && engine.tracking == .right, "keep protecting until release")
check(send(point(0.96, 0.85), .live) == .idle && hardware.writes == 2 && hardware.readCount == 1,
      "do not re-arm or transfer the original level to a new device")
check(send(lift, .live) == .finished && !engine.holdingAfterFailure && engine.tracking == nil,
      "release failed stroke on lift")
_ = send(point(0.01, 0.4), .practice)
_ = send(point(0.01, 0.5), .live)
check(hardware.writes == 2, "no mid-stroke activation")
hardware.unavailable = true
_ = send(lift, .live)
_ = send(point(0.01, 0.6), .live)
check(send(point(0.01, 0.5), .live) == .unavailable(.left), "unreadable brightness aborts")
check(hardware.writes == 2, "no blind write")

// Horizontal bands are independent of their respective vertical controls.
let horizontalOnly = Options(gain: 1.5, left: false, right: false, top: .right, bottom: .left)
for (y, target) in [(0.98, PadEdge.right), (0.02, PadEdge.left)] {
    var gesture = Recognizer()
    check(normal.firstControl(x: 0.4, y: y) == nil, "horizontal default off")
    check(gesture.feed(point(0.4, y), options: normal) == .none, "no default horizontal capture")
    _ = gesture.feed(lift, options: normal)
    check(horizontalOnly.firstControl(x: 0.4, y: y) == target, "horizontal candidate")
    check(gesture.feed(point(0.4, y), options: horizontalOnly) == .armed(target), "horizontal arm")
    check(gesture.feed(point(0.41, y), options: horizontalOnly) == .none, "horizontal dead zone")
    guard case let .begin(channel, first) = gesture.feed(point(0.5, y), options: horizontalOnly)
    else { fatalError("horizontal activation") }
    check(channel == target && close(first, 0.108), "rightwards raises the selected level")
    guard case let .step(returnChannel, reverse) = gesture.feed(point(0.45, y), options: horizontalOnly)
    else { fatalError("horizontal step") }
    check(returnChannel == target && close(reverse, -0.075), "leftwards lowers the same level")
    check(gesture.feed(point(0.47, 0.55), options: horizontalOnly) == .end, "leaving band cancels")
    check(gesture.feed(point(0.6, y), options: horizontalOnly) == .none, "cannot rearm within contact")
}
let bothAxes = Options(top: .left, bottom: .right)
check(bothAxes.firstControl(x: .nan, y: 0.99) == nil, "invalid corner never arms")
check(bothAxes.firstControl(x: 0.99, y: 0.99) == .right, "initial corner priority")
var verticalSwipe = Recognizer()
_ = verticalSwipe.feed(point(0.99, 0.98), options: bothAxes)
guard case let .begin(verticalTarget, verticalChange) = verticalSwipe.feed(point(0.98, 0.88), options: bothAxes)
else { fatalError("corner vertical activation") }
check(verticalTarget == .right && close(verticalChange, -0.072), "vertical from shared corner")
_ = verticalSwipe.feed(point(0.99, 0.98), options: bothAxes)
check(verticalSwipe.feed(point(0.85, 0.98), options: bothAxes) == .end, "no axis switch after activation")

let isolated = FakeControls()
var cornerSlide = Adjustment()
@MainActor func slide(_ x: Double, _ y: Double) -> Update {
    cornerSlide.feed(point(x, y), options: bothAxes, mode: .live, practice: [:], controls: isolated)
}
_ = slide(0.99, 0.99)
check(cornerSlide.tracking == .right && !cornerSlide.adjusting, "pointer guard starts on initial contact")
_ = slide(0.9625, 0.99)
check(cornerSlide.tracking != nil && isolated.readCount == 0, "direction decision does not drop guard")
_ = slide(0.89, 0.99)
check(cornerSlide.tracking == .left && cornerSlide.adjusting, "horizontal target at corner")
check(close(isolated.values[.left]!, 0.578) && isolated.values[.right] == 0.42, "only correct control written")
check(slide(0.89, 0.84) == .finished && cornerSlide.tracking == nil, "guard released on cancel")
check(isolated.readCount == 1 && isolated.writes == 1, "no writes after cancel")
var diagonal = Recognizer()
_ = diagonal.feed(point(0.02, 0.02), options: bothAxes)
check(diagonal.feed(point(0.06, 0.06), options: bothAxes) == .end, "diagonal shared corner rejected")

// Each physical side can be disabled or mapped to either channel independently.
let migrated = Options(gain: 1.7)
for side in Side.allCases {
    check(normal[side] == EdgeSetting(target: side.defaultTarget), "factory side mapping")
    check(migrated[side].gain == 1.7, "legacy gain applies once on every side")
}
var tuned = migrated
tuned.width = .nan
check(tuned.width == 0.045, "nonfinite width mutation")
tuned[.top].gain = .infinity
check(tuned[.top].gain == 1, "nonfinite gain mutation")
tuned[.top].gain = 9
tuned[.right].gain = -1
check(tuned[.top].gain == 2 && tuned[.right].gain == 0.4, "per-side bounds")
check(tuned[.bottom] == migrated[.bottom], "independent settings")
tuned[.left] = EdgeSetting(target: .right, gain: 1.2, inverted: true)
tuned[.right] = EdgeSetting(target: .left, gain: 0.5)
tuned[.top] = EdgeSetting(target: .left, gain: 2, inverted: true)
tuned[.bottom] = EdgeSetting(target: .right, gain: 0.8)
for (side, x, y, dx, dy, signedGain) in [
    (Side.left, 0.01, 0.5, 0.0, 0.1, -1.2),
    (Side.right, 0.99, 0.5, 0.0, 0.1, 0.5),
    (Side.top, 0.5, 0.99, 0.1, 0.0, -2.0),
    (Side.bottom, 0.5, 0.01, 0.1, 0.0, 0.8),
    // Both sides of the same corner feed brightness, but with opposite signs.
    (Side.right, 0.99, 0.99, 0.0, -0.1, 0.5),
    (Side.top, 0.99, 0.99, -0.1, 0.0, -2.0)
] {
    let target = tuned[side].target!
    var demo = Recognizer()
    check(tuned.firstControl(x: x, y: y) == target, "pointer and recognizer agree on channel")
    check(demo.feed(point(x, y), options: tuned) == .armed(target), "remapped admission")
    guard case let .begin(channel, first) = demo.feed(point(x + dx, y + dy), options: tuned)
    else { fatalError("per-side activation") }
    let direction = dx + dy > 0 ? 1.0 : -1.0
    check(channel == target && close(first, 0.072 * direction * signedGain), "per-side activation amount")
    guard case let .step(next, delta) = demo.feed(point(x, y), options: tuned)
    else { fatalError("per-side step") }
    check(next == target && close(delta, -0.1 * direction * signedGain), "same axis on reversal")
    var remapped = tuned
    remapped[side].target = target == .left ? .right : .left
    check(demo.feed(point(x + dx, y + dy), options: remapped) == .end, "mid-stroke remap cancels")
}
var swappedEngine = Adjustment()
let swappedDevice = FakeControls()
_ = swappedEngine.feed(point(0.01, 0.4), options: tuned, mode: .live, practice: [:], controls: swappedDevice)
_ = swappedEngine.feed(point(0.01, 0.5), options: tuned, mode: .live, practice: [:], controls: swappedDevice)
check(close(swappedDevice.values[.right]!, 0.42 - 0.072 * 1.2) && swappedDevice.values[.left] == 0.65,
      "inverted left side only adjusts sound with its own gain")
tuned[.left].target = nil
check(tuned.firstControl(x: 0.01, y: 0.4) == nil, "disabled remap releases pointer")
check(tuned.firstControl(x: 0.01, y: 0.99) == .left, "remaining horizontal control still works")
print("PASS · \(total) checks")
