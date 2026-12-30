// Draws the app icon: a dark screen with a notch, and glass dropping out of it around a terminal prompt.
// Usage: swift icon.swift out.png
import AppKit

let size = 1024.0, space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
func gradient(_ colors: [CGColor], from a: CGPoint, to b: CGPoint) {
    ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil))
ctx.clip()
gradient([color(0xFF9D5C), color(0xFF7B72), color(0x7A4BD6), color(0x1B2A6B)], from: CGPoint(x: 160, y: 900), to: CGPoint(x: 860, y: 120))

// The panel, y up: a wide drop hanging from the top edge.
let panel = CGMutablePath()
panel.move(to: CGPoint(x: 190, y: 924))
panel.addQuadCurve(to: CGPoint(x: 246, y: 868), control: CGPoint(x: 246, y: 924))
panel.addLine(to: CGPoint(x: 246, y: 480))
panel.addQuadCurve(to: CGPoint(x: 366, y: 360), control: CGPoint(x: 246, y: 360))
panel.addCurve(to: CGPoint(x: 512, y: 326), control1: CGPoint(x: 440, y: 360), control2: CGPoint(x: 440, y: 326))
panel.addCurve(to: CGPoint(x: 658, y: 360), control1: CGPoint(x: 584, y: 326), control2: CGPoint(x: 584, y: 360))
panel.addQuadCurve(to: CGPoint(x: 778, y: 480), control: CGPoint(x: 778, y: 360))
panel.addLine(to: CGPoint(x: 778, y: 868))
panel.addQuadCurve(to: CGPoint(x: 834, y: 924), control: CGPoint(x: 778, y: 924))
panel.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 60, color: color(0x000000, 0.45))
ctx.addPath(panel); ctx.setFillColor(color(0x000000, 0.55)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(panel); ctx.clip()
gradient([color(0x000000, 1), color(0x000000, 0.55), color(0x000000, 0.12)], from: CGPoint(x: 512, y: 860), to: CGPoint(x: 512, y: 330))
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(panel); ctx.setLineWidth(7); ctx.replacePathWithStrokedPath(); ctx.clip()
gradient([color(0xFFFFFF, 0), color(0xFFFFFF, 0.75)], from: CGPoint(x: 512, y: 860), to: CGPoint(x: 512, y: 340))
ctx.restoreGState()

// The prompt.
ctx.setLineWidth(46); ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.setStrokeColor(color(0xF5F5F7))
ctx.move(to: CGPoint(x: 400, y: 690)); ctx.addLine(to: CGPoint(x: 500, y: 600)); ctx.addLine(to: CGPoint(x: 400, y: 510)); ctx.strokePath()
ctx.setFillColor(color(0xFF7B72)); ctx.fill(CGRect(x: 560, y: 487, width: 110, height: 46))

try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
