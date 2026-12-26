import CoreAudio
import Darwin

/// Core Audio control properties only. No stream, audio unit or recording is opened.
enum Microphone {
    struct State: Equatable, Sendable {
        let device: UInt32
        let muted: Bool
        let running: Bool
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func read(_ device: UInt32, _ selector: AudioObjectPropertySelector,
                             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var property = address(selector, scope)
        var value: UInt32 = 0
        var bytes = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &bytes, &value) == noErr,
              bytes == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    private static var input: UInt32? {
        guard let id = read(system, kAudioHardwarePropertyDefaultInputDevice),
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func current() -> State? {
        guard let id = input,
              let mute = read(id, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeInput),
              let running = read(id, kAudioDevicePropertyDeviceIsRunningSomewhere),
              mute <= 1, running <= 1, input == id else { return nil }
        return State(device: id, muted: mute == 1, running: running == 1)
    }

    static func setMuted(_ muted: Bool, device: UInt32) -> State? {
        guard let before = current(), before.device == device else { return nil }
        if before.muted == muted { return before }

        // Target only the master input mute. Do not alter gain, a single
        // channel or the system output if this route lacks a mute control.
        var property = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput)
        var writable = DarwinBoolean(false)
        var value: UInt32 = muted ? 1 : 0
        guard AudioObjectIsPropertySettable(device, &property, &writable) == noErr,
              writable.boolValue, input == device,
              AudioObjectSetPropertyData(device, &property, 0, nil, UInt32(MemoryLayout<UInt32>.size),
                                         &value) == noErr,
              let after = current(), after.device == device, after.muted == muted else { return nil }
        return after
    }
}
