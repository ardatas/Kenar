import AppKit
import EdgeCore
import ObjectiveC

/// Use the system's optional volume/display overlay only on a matching ABI.
/// All other cases continue to use our own non-activating HUD.
@MainActor enum SystemBezel {
    private static let manager: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD",
                     RTLD_LOCAL | RTLD_LAZY) != nil,
              let cls = NSClassFromString("OSDManager") else { return nil }
        let selector = NSSelectorFromString("sharedManager")
        guard let method = class_getClassMethod(cls, selector),
              let encoding = method_getTypeEncoding(method), String(cString: encoding) == "@16@0:8" else { return nil }
        typealias GetManager = @convention(c) (AnyClass, Selector) -> Unmanaged<NSObject>?
        return unsafeBitCast(method_getImplementation(method), to: GetManager.self)(cls, selector)?.takeUnretainedValue()
    }()

    static func show(_ edge: PadEdge, _ reading: Reading?) -> Bool {
        guard edge == .left || edge == .right, let reading, (0...1).contains(reading.value),
              let manager else { return false }
        let selector = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
        guard let method = class_getInstanceMethod(type(of: manager), selector),
              let encoding = method_getTypeEncoding(method),
              String(cString: encoding) == "v48@0:8q16I24I28I32I36I40B44" else { return false }
        typealias Send = @convention(c) (NSObject, Selector, Int, UInt32, UInt32, UInt32, UInt32, UInt32, Bool) -> Void
        let send = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let image = edge == .left ? 1 : (reading.muted || reading.value == 0 ? 4 : 3)
        let screen = edge == .left ? reading.device : CGMainDisplayID()
        send(manager, selector, image, screen, 0x1f4, 800, UInt32((reading.value * 64).rounded()), 64, false)
        return true
    }
}
