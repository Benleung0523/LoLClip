// Draws the LoLClip app icon (original artwork) as a 1024 px PNG. usage: make-icon <out.png>
import AppKit
let S: CGFloat = 1024
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r/255, green: g/255, blue: b/255, alpha: a) }
let box = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: box, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let g = CGGradient(colorsSpace: cs, colors: [c(30, 44, 78), c(8, 14, 30)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(g, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
ctx.restoreGState()
let gold = c(200, 170, 110)
// viewfinder corner brackets
ctx.setStrokeColor(gold); ctx.setLineWidth(34); ctx.setLineCap(.round); ctx.setLineJoin(.round)
let m: CGFloat = 230, L: CGFloat = 130
for (x, y, dx, dy) in [(m, m, 1.0, 1.0), (S - m, m, -1.0, 1.0), (m, S - m, 1.0, -1.0), (S - m, S - m, -1.0, -1.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
    ctx.move(to: CGPoint(x: x + dx * L, y: y)); ctx.addLine(to: CGPoint(x: x, y: y)); ctx.addLine(to: CGPoint(x: x, y: y + dy * L))
    ctx.strokePath()
}
// record dot with a soft glow
ctx.setShadow(offset: .zero, blur: 60, color: c(232, 64, 87, 0.7))
ctx.setFillColor(c(232, 64, 87))
ctx.fillEllipse(in: CGRect(x: 512 - 150, y: 512 - 150, width: 300, height: 300))
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
