import AppKit
import AudioToolbox
import EdgeCore
import KenarDevice

final class MacControls: Controls {
    private var volume = VolumeRoute()

    private var writer: VolumeWriter?
    func cancelVolume() {
        writer?.cancel()
        writer = nil
        volume.reset()
    }

    func finishVolume() -> Bool {
        let ok = writer?.finish() ?? true
        writer = nil
        volume.reset()
        return ok
    }

    private var panel: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first {
            $0 != 0 && CGDisplayIsBuiltin($0) == 1 && CGDisplayIsAsleep($0) == 0
        }
    }

    func read(_ edge: PadEdge) -> Reading? {
        cancelVolume()
        if edge == .keyboard {
            return Lighting.keyboard().map { Reading(device: 0, value: $0) }
        }
        guard edge.isLevel else { return nil }
        if edge == .left {
            var value: Float = 0
            guard let screen = panel, KNGetLight(screen, &value) else { return nil }
            return Reading(device: screen, value: Double(value))
        }
        guard edge == .right, let level = volume.read() else { return nil }
        var mute = VolumeRoute.property(kAudioDevicePropertyMute)
        var flag: UInt32 = 0
        var n = UInt32(MemoryLayout<UInt32>.size)
        let muted = AudioObjectGetPropertyData(level.device, &mute, 0, nil, &n, &flag) == noErr && flag != 0
        return Reading(device: level.device, value: level.value, muted: muted)
    }

    func apply(_ value: Double, edge: PadEdge, device: UInt32) -> Bool {
        if edge == .right {
            if writer == nil {
                // Capture the selector and device once. Every write still
                // verifies the current default output in VolumeRoute.apply.
                writer = VolumeWriter { [volume] value in
                    var bound = volume
                    return bound.apply(value, device: device)
                }
            }
            return writer?.submit(value) == true
        }
        cancelVolume()
        guard (0...1).contains(value) else { return false }
        if edge == .keyboard { return device == 0 && Lighting.setKeyboard(value) }
        return edge == .left && device == panel && KNSetLight(device, Float(value))
    }
}

extension MacControls {
    func toggleMute() -> Reading? {
        cancelVolume()
        guard let id = VolumeRoute.output else { return nil }
        var a = VolumeRoute.property(kAudioDevicePropertyMute)
        var current: UInt32 = 0
        var n = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &current) == noErr,
              VolumeRoute.output == id else { return nil }
        var next: UInt32 = current == 0 ? 1 : 0
        guard AudioObjectSetPropertyData(id, &a, 0, nil, n, &next) == noErr else { return nil }
        var result = read(.right)
        cancelVolume()
        result?.muted = next != 0
        return result
    }
}
