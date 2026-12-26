import AudioToolbox
import Darwin

// These in-memory doubles replace every Core Audio call from VolumeRoute.
// The build script checks the binary's imports before running this suite.
private let virtual = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
private let scalar = kAudioDevicePropertyVolumeScalar

private struct FakeOutput {
    var id: UInt32 = 77
    var idSize: UInt32 = 4
    var virtualValue: Float? = 0.25
    var scalarValue: Float? = 0.75
    var readOnly: UInt32?
    var unavailable: UInt32?
    var shortRead: UInt32?
    var switchDuringRead = false
    var reject = false
    var defaultReads = 0
    var probes: [UInt32] = []
    var reads: [UInt32] = []
    var writes: [(selector: UInt32, value: Float)] = []
}
nonisolated(unsafe) private var output = FakeOutput()

private func verify(_ id: UInt32, _ property: AudioObjectPropertyAddress) {
    precondition(id != 0 && id == output.id)
    precondition(property.mElement == 0 && property.mScope == kAudioDevicePropertyScopeOutput)
    precondition(property.mSelector == virtual || property.mSelector == scalar)
}

func AudioObjectGetPropertyData(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                _ n: Int, _ qualifier: UnsafeRawPointer?,
                                _ bytes: inout UInt32, _ value: inout UInt32) -> OSStatus {
    precondition(n == 0 && qualifier == nil && bytes == 4 && id == kAudioObjectSystemObject)
    precondition(property.mElement == 0 && property.mScope == kAudioObjectPropertyScopeGlobal)
    precondition(property.mSelector == kAudioHardwarePropertyDefaultOutputDevice)
    output.defaultReads += 1
    value = output.id
    bytes = output.idSize
    return noErr
}

func AudioObjectIsPropertySettable(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                   _ writable: inout DarwinBoolean) -> OSStatus {
    verify(id, property)
    output.probes.append(property.mSelector)
    if output.unavailable == property.mSelector { return -1 }
    writable = DarwinBoolean(output.readOnly != property.mSelector)
    return noErr
}

func AudioObjectGetPropertyData(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                _ n: Int, _ qualifier: UnsafeRawPointer?,
                                _ bytes: inout UInt32, _ value: inout Float) -> OSStatus {
    verify(id, property)
    precondition(n == 0 && qualifier == nil && bytes == 4)
    output.reads.append(property.mSelector)
    guard let level = property.mSelector == virtual ? output.virtualValue : output.scalarValue else { return -1 }
    value = level
    if output.shortRead == property.mSelector { bytes = 2 }
    if output.switchDuringRead { output.id += 1 }
    return noErr
}

func AudioObjectSetPropertyData(_ id: UInt32, _ property: inout AudioObjectPropertyAddress,
                                _ n: Int, _ qualifier: UnsafeRawPointer?,
                                _ bytes: UInt32, _ value: inout Float) -> OSStatus {
    verify(id, property)
    precondition(n == 0 && qualifier == nil && bytes == 4 && (0...1).contains(value))
    output.writes.append((property.mSelector, value))
    return output.reject ? -1 : noErr
}

@main struct VolumeRouteChecks {
    static func main() {
        var route = VolumeRoute()
        let id = output.id
        precondition(!route.apply(0.1, device: id))
        let initial = route.read()
        precondition(initial?.device == id && initial?.value == 0.25)
        let lookups = output.defaultReads
        let levels: [Double] = [0, 0.000625, 0.50001, 0.50002, 1, 0.99999]
        for value in levels { precondition(route.apply(value, device: id)) }
        precondition(output.probes == [virtual] && output.reads == [virtual])
        precondition(output.defaultReads == lookups + levels.count)
        precondition(output.writes.map(\.value) == levels.map { Float($0) })
        precondition(output.writes.allSatisfy { $0.selector == virtual })

        for fallback in [FakeOutput(unavailable: virtual), FakeOutput(readOnly: virtual),
                         FakeOutput(virtualValue: nil), FakeOutput(shortRead: virtual),
                         FakeOutput(virtualValue: .nan), FakeOutput(virtualValue: .infinity),
                         FakeOutput(virtualValue: -0.01), FakeOutput(virtualValue: 1.01)] {
            output = fallback
            precondition(route.read()?.value == 0.75)
            // Even if virtual volume becomes available again, finish on scalar.
            output.virtualValue = 0.25
            output.shortRead = nil
            output.readOnly = nil
            output.unavailable = nil
            precondition(route.apply(0.125, device: id))
            precondition(output.probes == [virtual, scalar] && output.writes.map(\.selector) == [scalar])
        }

        for bad in [FakeOutput(id: 0), FakeOutput(idSize: 2), FakeOutput(switchDuringRead: true),
                    FakeOutput(virtualValue: nil, scalarValue: nil),
                    FakeOutput(readOnly: virtual, unavailable: scalar)] {
            output = FakeOutput()
            precondition(route.read() != nil)
            output = bad
            precondition(route.read() == nil)
            output.id = id
            output.idSize = 4
            precondition(!route.apply(0.25, device: id) && output.writes.isEmpty)
        }

        output = FakeOutput()
        precondition(route.read() != nil)
        output.id += 1
        precondition(!route.apply(0.5, device: id))
        output.id = id
        precondition(!route.apply(0.5, device: id))
        precondition(route.read() != nil)
        precondition(!route.apply(0.5, device: id + 1))
        precondition(!route.apply(0.5, device: id))
        for bad in [Double.nan, .infinity, -0.01, 1.01] {
            precondition(route.read() != nil)
            precondition(!route.apply(bad, device: id))
            precondition(!route.apply(0.5, device: id))
        }
        precondition(route.read() != nil)
        route.reset()
        precondition(!route.apply(0.5, device: id) && output.writes.isEmpty)

        output = FakeOutput(reject: true)
        precondition(route.read() != nil)
        precondition(!route.apply(0.3, device: id))
        output.reject = false
        precondition(!route.apply(0.4, device: id))
        precondition(output.writes.map(\.selector) == [virtual] && output.probes == [virtual])
        precondition(route.read() != nil && route.apply(0.4, device: id))
        print("PASS · simulated volume routing, precision, selector stability and cancellation")
    }
}
