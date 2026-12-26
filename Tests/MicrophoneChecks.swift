import CoreAudio
import Darwin

// These local test doubles replace all three Core Audio entry points. Tests
// only read and update this in-memory route in a single-threaded executable.
private struct FakeInput {
    var id: UInt32 = 77
    var mute: UInt32 = 0
    var running: UInt32 = 0
    var writable = true
    var missing: AudioObjectPropertySelector?
    var wrongSize = false
    var swapBefore = false
    var swapAfter = false
    var reject = false
    var ignore = false
    var writes: [UInt32] = []
}
nonisolated(unsafe) private var route = FakeInput()

func AudioObjectGetPropertyData(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                _ n: Int, _ qualifier: UnsafeRawPointer?,
                                _ bytes: inout UInt32, _ value: inout UInt32) -> OSStatus {
    precondition(bytes == 4 && n == 0 && qualifier == nil && property.mElement == 0)
    if route.missing == property.mSelector { return -1 }
    switch property.mSelector {
    case kAudioHardwarePropertyDefaultInputDevice:
        precondition(id == kAudioObjectSystemObject && property.mScope == kAudioObjectPropertyScopeGlobal)
        value = route.id
    case kAudioDevicePropertyMute:
        precondition(id == route.id && property.mScope == kAudioDevicePropertyScopeInput)
        value = route.mute
        if route.wrongSize { bytes = 2 }
    case kAudioDevicePropertyDeviceIsRunningSomewhere:
        precondition(id == route.id && property.mScope == kAudioObjectPropertyScopeGlobal)
        value = route.running
    default: fatalError("Unexpected device query")
    }
    return noErr
}

func AudioObjectIsPropertySettable(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                   _ writable: inout DarwinBoolean) -> OSStatus {
    precondition(id == route.id && property.mSelector == kAudioDevicePropertyMute)
    precondition(property.mScope == kAudioDevicePropertyScopeInput && property.mElement == 0)
    writable = DarwinBoolean(route.writable)
    if route.swapBefore { route.id += 1 }
    return noErr
}

func AudioObjectSetPropertyData(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                _ n: Int, _ qualifier: UnsafeRawPointer?,
                                _ bytes: UInt32, _ value: inout UInt32) -> OSStatus {
    precondition(id == route.id && id != 0 && property.mScope == kAudioDevicePropertyScopeInput)
    precondition(property.mSelector == kAudioDevicePropertyMute && property.mElement == 0)
    precondition(bytes == 4 && value <= 1 && n == 0 && qualifier == nil && route.writable)
    route.writes.append(value)
    if route.reject { return -1 }
    if !route.ignore { route.mute = value }
    if route.swapAfter { route.id += 1 }
    return noErr
}

@main struct MicrophoneChecks {
    static func main() {
        let id = route.id
        precondition(Microphone.current() == .init(device: id, muted: false, running: false))
        route.running = 1
        let live = Microphone.State(device: id, muted: false, running: true)
        let muted = Microphone.State(device: id, muted: true, running: true)
        precondition(Microphone.current() == live)
        precondition(Microphone.setMuted(true, device: id) == muted)
        precondition(Microphone.setMuted(true, device: id) == muted && route.writes == [1])
        precondition(Microphone.setMuted(false, device: id) == live && route.writes == [1, 0])
        for bad in [FakeInput(id: 0), FakeInput(mute: 2), FakeInput(running: 5),
                    FakeInput(wrongSize: true), FakeInput(missing: kAudioHardwarePropertyDefaultInputDevice),
                    FakeInput(missing: kAudioDevicePropertyMute),
                    FakeInput(missing: kAudioDevicePropertyDeviceIsRunningSomewhere)] {
            route = bad
            precondition(Microphone.current() == nil)
            precondition(Microphone.setMuted(true, device: id) == nil && route.writes.isEmpty)
        }
        for blocked in [FakeInput(id: id + 1), FakeInput(writable: false), FakeInput(swapBefore: true)] {
            route = blocked
            precondition(Microphone.setMuted(true, device: id) == nil && route.writes.isEmpty)
        }
        for failed in [FakeInput(reject: true), FakeInput(ignore: true), FakeInput(swapAfter: true)] {
            route = failed
            precondition(Microphone.setMuted(true, device: id) == nil && route.writes == [1])
        }
        print("PASS · simulated input mute, activity, idempotency, route changes and readback")
    }
}
