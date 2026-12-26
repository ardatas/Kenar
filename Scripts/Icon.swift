import Foundation
import CoreGraphics
import ImageIO

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}
for pt in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let n = pt * multiplier
        let scale = CGFloat(n) / 1024
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        let base = pill(90, 90, 844, 844, 196)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -19 * scale), blur: 33 * scale,
                      color: rgba(0, 0, 0, 0.46))
        ctx.addPath(base)
        ctx.setFillColor(rgba(0.085, 0.09, 0.10))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(base); ctx.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [rgba(0.19, 0.2, 0.23),
            rgba(0.05, 0.06, 0.08)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 426, y: 930), end: CGPoint(x: 593, y: 90), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.addPath(base); ctx.setStrokeColor(rgba(1,1,1,0.2)); ctx.setLineWidth(13); ctx.strokePath()
        ctx.translateBy(x: 512, y: 512)
        ctx.rotate(by: -.pi / 10)
        for (x, y, color) in [(-116.0, -46.0, rgba(1, 0.73, 0.34)), (116.0, -269.0, rgba(0.34, 0.88, 0.79))] {
            ctx.saveGState()
            ctx.addPath(pill(x-51, -269, 102, 538, 51))
            ctx.setFillColor(color.copy(alpha: 0.25)!); ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 52 * scale, color: color.copy(alpha: 0.42)!)
            ctx.addPath(pill(x-51, y, 102, 315, 51)); ctx.setFillColor(color); ctx.fillPath()
            ctx.restoreGState()
        }
        let name = "icon_\(pt)x\(pt)" + (multiplier == 2 ? "@2x" : "") + ".png"
        let file = out.appendingPathComponent(name)
        let target = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(target, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(target))
    }
}

// A PNG-backed ICNS container also works on build hosts without IconServices.
func packet(_ name: String, _ payload: Data) -> Data {
    var length = UInt32(payload.count + 8).bigEndian
    return Data(name.utf8) + withUnsafeBytes(of: &length) { Data($0) } + payload
}
var records = Data()
let keys = [["icp4","ic11"], ["icp5","ic12"], ["ic07","ic13"], ["ic08","ic14"], ["ic09","ic10"]]
for (index, pt) in [16, 32, 128, 256, 512].enumerated() {
    for scale in 0...1 {
        let name = "icon_\(pt)x\(pt)" + (scale == 1 ? "@2x" : "") + ".png"
        records += packet(keys[index][scale], try Data(contentsOf: out.appendingPathComponent(name)))
    }
}
try packet("icns", records).write(to: out.deletingPathExtension().appendingPathExtension("icns"))
