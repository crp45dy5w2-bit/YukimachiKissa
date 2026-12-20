// 湯気の立つカップに雪の結晶があるアプリアイコン (1024x1024 PNG) を描く。
// 使い方: swift Tools/make_icon.swift <出力先.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
let blue = rgb(0.40, 0.50, 0.66)
let pale = rgb(0.80, 0.85, 0.92)

// 背景：上は白、下はほんのり青い雪の日の空
let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [rgb(1, 1, 1), rgb(0.86, 0.90, 0.96)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size), end: .zero, options: [])

// 小さな雪の粒
var seed: UInt64 = 7
func rnd() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
}
ctx.setFillColor(rgb(0.62, 0.68, 0.78, 0.35))
for _ in 0..<30 {
    let x = rnd() * size, y = rnd() * size, r = 6 + rnd() * 10
    if hypot(x - size / 2, y - size / 2) < 560 { continue }
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

// 受け皿
ctx.addPath(CGPath(roundedRect: CGRect(x: 186, y: 168, width: 600, height: 48), cornerWidth: 24, cornerHeight: 24, transform: nil))
ctx.setFillColor(blue)
ctx.fillPath()

// 取っ手
ctx.setStrokeColor(blue)
ctx.setLineWidth(40)
ctx.addPath(CGPath(roundedRect: CGRect(x: 690, y: 366, width: 176, height: 196), cornerWidth: 88, cornerHeight: 88, transform: nil))
ctx.strokePath()

// カップ
let cup = CGMutablePath()
cup.move(to: CGPoint(x: 224, y: 644))
cup.addLine(to: CGPoint(x: 748, y: 644))
cup.addLine(to: CGPoint(x: 748, y: 470))
cup.addCurve(to: CGPoint(x: 562, y: 262), control1: CGPoint(x: 748, y: 346), control2: CGPoint(x: 676, y: 262))
cup.addLine(to: CGPoint(x: 410, y: 262))
cup.addCurve(to: CGPoint(x: 224, y: 470), control1: CGPoint(x: 296, y: 262), control2: CGPoint(x: 224, y: 346))
cup.closeSubpath()
ctx.setLineJoin(.round)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 34, color: rgb(0.25, 0.33, 0.48, 0.28))
ctx.addPath(cup)
ctx.setFillColor(rgb(1, 1, 1))
ctx.fillPath()
ctx.restoreGState()
ctx.addPath(cup)
ctx.strokePath()

// 湯気
ctx.setLineCap(.round)
ctx.setLineWidth(34)
for (x, top, color) in [(376, 846, pale), (486, 884, blue), (596, 846, pale)] as [(CGFloat, CGFloat, CGColor)] {
    let low: CGFloat = 724, h = top - low
    ctx.setStrokeColor(color)
    ctx.move(to: CGPoint(x: x, y: low))
    ctx.addCurve(to: CGPoint(x: x, y: top), control1: CGPoint(x: x - 54, y: low + h * 0.36), control2: CGPoint(x: x + 54, y: low + h * 0.64))
    ctx.strokePath()
}

// 雪の結晶
let c = CGPoint(x: 486, y: 456)
func point(_ d: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d) }
ctx.setStrokeColor(blue)
let R: CGFloat = 138
ctx.setLineWidth(18)
ctx.setLineJoin(.round)
for i in 0..<6 {
    let a = CGFloat(i) * .pi / 3 + .pi / 2
    ctx.move(to: c)
    ctx.addLine(to: point(R, a))
    for (at, len) in [(0.42, 0.20), (0.64, 0.20), (0.84, 0.12)] as [(CGFloat, CGFloat)] {
        let base = point(R * at, a)
        for side in [-1.0, 1.0] as [CGFloat] {
            let ba = a + side * .pi / 3
            ctx.move(to: base)
            ctx.addLine(to: CGPoint(x: base.x + cos(ba) * R * len, y: base.y + sin(ba) * R * len))
        }
    }
}
ctx.strokePath()
let hex = CGMutablePath()
for i in 0..<6 {
    let pt = point(25, CGFloat(i) * .pi / 3 + .pi / 2)
    i == 0 ? hex.move(to: pt) : hex.addLine(to: pt)
}
hex.closeSubpath()
ctx.addPath(hex)
ctx.setFillColor(rgb(1, 1, 1))
ctx.setLineWidth(12)
ctx.drawPath(using: .fillStroke)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
