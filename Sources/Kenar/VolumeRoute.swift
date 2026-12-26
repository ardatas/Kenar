import AudioToolbox
import Darwin

/// One output and one volume scale per baseline. Never switch from virtual
/// to scalar volume partway through a stroke, even if a write fails.
struct VolumeRoute {
    private var binding: (device: AudioDeviceID, selector: AudioObjectPropertySelector)?

    static var output: AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var bytes = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                         0, nil, &bytes, &id) == noErr,
              bytes == MemoryLayout<AudioDeviceID>.size, id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    mutating func reset() { binding = nil }

    mutating func read() -> (device: AudioDeviceID, value: Double)? {
        reset()
        guard let id = Self.output else { return nil }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                         kAudioDevicePropertyVolumeScalar] {
            var address = Self.property(selector)
            var writable = DarwinBoolean(false)
            var bytes = UInt32(MemoryLayout<Float>.size)
            var value = Float.nan
            guard AudioObjectIsPropertySettable(id, &address, &writable) == noErr,
                  writable.boolValue,
                  AudioObjectGetPropertyData(id, &address, 0, nil, &bytes, &value) == noErr,
                  bytes == MemoryLayout<Float>.size, (0...1).contains(value) else { continue }
            guard Self.output == id else { return nil }
            binding = (id, selector)
            return (id, Double(value))
        }
        return nil
    }

    mutating func apply(_ value: Double, device: AudioDeviceID) -> Bool {
        guard let bound = binding, device == bound.device, (0...1).contains(value) else {
            reset()
            return false
        }
        var address = Self.property(bound.selector)
        var target = Float(value)
        guard Self.output == device,
              AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float>.size),
                                         &target) == noErr else {
            reset()
            return false
        }
        return true
    }
}
