import SwiftUI

/// 毎回同じ町並みになるように、決まった種から作る乱数。
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// 画面下の影絵の町並み（奥と手前の2層）。Yukimachi と同じ町に、雪が積もっていく。
struct CityscapeView: View {
    var night = false
    /// 積もった雪の量（0 = なし、1 = 雪景色）
    var level: Double = 0

    /// 地面に積もる雪の高さ（画面の高さに対する割合）
    private static let drift: CGFloat = 0.042

    /// 窓の灯り（あたたかい色）
    private let lamp = Color(red: 1.0, green: 0.82, blue: 0.52)

    var body: some View {
        Canvas { ctx, size in
            // 奥の町：高め・薄め。夜だけ、遠くの小さな窓がぽつぽつ灯る
            drawLayer(in: &ctx, size: size, seed: 11,
                      baseHeight: size.height * 0.10, extraHeight: size.height * 0.13,
                      widths: 50...130,
                      color: night ? Color(red: 0.10, green: 0.12, blue: 0.20) : Color(white: 0.0).opacity(0.045),
                      snow: night ? Color(red: 0.36, green: 0.41, blue: 0.55) : Color(red: 0.95, green: 0.97, blue: 0.99),
                      snowDepth: 8, windows: false, farLights: night)
            // 手前の町：低め・濃いめ、窓あり
            drawLayer(in: &ctx, size: size, seed: 42,
                      baseHeight: size.height * 0.05, extraHeight: size.height * 0.09,
                      widths: 36...110,
                      color: night ? Color(red: 0.05, green: 0.06, blue: 0.11) : Color(white: 0.0).opacity(0.085),
                      snow: night ? Color(red: 0.74, green: 0.79, blue: 0.90) : .white,
                      snowDepth: 13, windows: true, farLights: false)
            drawGround(in: &ctx, size: size, height: size.height * Self.drift,
                       color: night ? Color(red: 0.74, green: 0.79, blue: 0.90) : .white)
        }
        .allowsHitTesting(false)
    }

    private func drawLayer(in ctx: inout GraphicsContext, size: CGSize, seed: UInt64,
                           baseHeight: CGFloat, extraHeight: CGFloat,
                           widths: ClosedRange<CGFloat>, color: Color,
                           snow: Color, snowDepth: CGFloat,
                           windows: Bool, farLights: Bool) {
        var rng = SeededRandom(seed: seed)
        // 遠くの窓と雪は別の乱数で決める（建物の形が変わらないように）
        var lightRng = SeededRandom(seed: seed &+ 1000)
        var snowRng = SeededRandom(seed: seed &+ 2000)
        var buildings = Path()
        var caps = Path()
        var windowRects: [(rect: CGRect, glow: Double)] = []
        let ground = size.height

        var x: CGFloat = -20
        while x < size.width + 20 {
            let w = CGFloat.random(in: widths, using: &rng)
            let h = baseHeight + CGFloat.random(in: 0...1, using: &rng) * extraHeight
            let top = ground - h
            buildings.addRect(CGRect(x: x, y: top, width: w, height: h))
            // 屋根ごとに積もり方を少し変える
            let depth = snowDepth * CGFloat(level) * CGFloat.random(in: 0.7...1.0, using: &snowRng)

            let roof = Int.random(in: 0..<10, using: &rng)
            switch roof {
            case 0, 1: // 三角屋根
                let left = CGPoint(x: x - 2, y: top)
                let apex = CGPoint(x: x + w / 2, y: top - w * 0.35)
                let right = CGPoint(x: x + w + 2, y: top)
                buildings.move(to: left)
                buildings.addLine(to: apex)
                buildings.addLine(to: right)
                buildings.closeSubpath()
                addGableCap(to: &caps, left: left, apex: apex, right: right, depth: depth)
            case 2: // アンテナ
                let ax = x + w * CGFloat.random(in: 0.3...0.7, using: &rng)
                buildings.addRect(CGRect(x: ax, y: top - h * 0.35, width: 2, height: h * 0.35))
                addFlatCap(to: &caps, x: x, top: top, width: w, depth: depth)
            case 3: // 屋上の小屋
                buildings.addRect(CGRect(x: x + w * 0.2, y: top - 12, width: w * 0.3, height: 12))
                addFlatCap(to: &caps, x: x, top: top, width: w, depth: depth * 0.6)
                addFlatCap(to: &caps, x: x + w * 0.2, top: top - 12, width: w * 0.3, depth: depth * 0.7)
            case 4: // 給水塔
                let tx = x + w * 0.55
                buildings.addRect(CGRect(x: tx, y: top - 18, width: 14, height: 12))
                buildings.addRect(CGRect(x: tx + 2, y: top - 6, width: 2, height: 6))
                buildings.addRect(CGRect(x: tx + 10, y: top - 6, width: 2, height: 6))
                addFlatCap(to: &caps, x: x, top: top, width: w, depth: depth * 0.5)
                addFlatCap(to: &caps, x: tx, top: top - 18, width: 14, depth: depth * 0.6)
            default:
                addFlatCap(to: &caps, x: x, top: top, width: w, depth: depth)
            }

            if windows {
                let cols = max(1, Int(w / 18))
                let rows = max(1, Int(h / 22))
                let cellW = w / CGFloat(cols)
                for r in 0..<rows {
                    for c in 0..<cols where Int.random(in: 0..<100, using: &rng) < 22 {
                        windowRects.append((CGRect(x: x + CGFloat(c) * cellW + cellW * 0.3,
                                                   y: top + 12 + CGFloat(r) * 22,
                                                   width: cellW * 0.4, height: 9),
                                            Double.random(in: 0.45...0.85, using: &lightRng)))
                    }
                }
            } else if farLights {
                let cols = max(1, Int(w / 14))
                let rows = max(1, Int(h / 18))
                let cellW = w / CGFloat(cols)
                for r in 0..<rows {
                    for c in 0..<cols where Int.random(in: 0..<100, using: &lightRng) < 9 {
                        windowRects.append((CGRect(x: x + CGFloat(c) * cellW + cellW * 0.35,
                                                   y: top + 10 + CGFloat(r) * 18,
                                                   width: cellW * 0.3, height: 6),
                                            Double.random(in: 0.2...0.4, using: &lightRng)))
                    }
                }
            }

            x += w + CGFloat.random(in: -6...4, using: &rng)
        }

        // 全部の建物をひとつの形として塗るので、重なりが濃くならない
        ctx.fill(buildings, with: .color(color))

        // 地面の雪に埋まる窓は、雪が近づくにつれて見えなくする
        let driftTop = ground - size.height * Self.drift * CGFloat(level) * 1.3
        let visible: [(rect: CGRect, glow: Double, shown: Double)] = windowRects
            .filter { $0.rect.maxY < ground - 4 }
            .map { ($0.rect, $0.glow, 1 - min(1, level * 6) * (1 - Double(min(1, max(0, (driftTop - $0.rect.maxY) / 5))))) }
        if night {
            // ぼんやりした光のにじみ → 窓そのもの
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 7))
                for wnd in visible {
                    glow.fill(Path(wnd.rect.insetBy(dx: -4, dy: -4)), with: .color(lamp.opacity(wnd.glow * 0.45 * wnd.shown)))
                }
            }
            for wnd in visible {
                ctx.fill(Path(wnd.rect), with: .color(lamp.opacity(wnd.glow * wnd.shown)))
            }
        } else {
            for wnd in visible {
                ctx.fill(Path(wnd.rect), with: .color(.white.opacity(0.9 * wnd.shown)))
            }
        }

        if level > 0 { ctx.fill(caps, with: .color(snow)) }
    }

    /// 平らな屋根に積もった、角の丸い雪
    private func addFlatCap(to path: inout Path, x: CGFloat, top: CGFloat, width: CGFloat, depth: CGFloat) {
        guard depth > 0.3 else { return }
        let l = x - 1.5, r = x + width + 1.5
        let bottom = top + min(2, depth * 0.3)
        let corner = min(width * 0.3, depth * 1.4)
        path.move(to: CGPoint(x: l, y: bottom))
        path.addQuadCurve(to: CGPoint(x: l + corner, y: top - depth), control: CGPoint(x: l, y: top - depth))
        path.addLine(to: CGPoint(x: r - corner, y: top - depth))
        path.addQuadCurve(to: CGPoint(x: r, y: bottom), control: CGPoint(x: r, y: top - depth))
        path.closeSubpath()
    }

    /// 三角屋根にかぶさる雪
    private func addGableCap(to path: inout Path, left: CGPoint, apex: CGPoint, right: CGPoint, depth: CGFloat) {
        guard depth > 0.3 else { return }
        path.move(to: CGPoint(x: left.x - 2, y: left.y + 1))
        path.addLine(to: CGPoint(x: left.x, y: left.y - depth * 0.9))
        path.addLine(to: CGPoint(x: apex.x - depth * 0.6, y: apex.y - depth * 0.75))
        path.addQuadCurve(to: CGPoint(x: apex.x + depth * 0.6, y: apex.y - depth * 0.75),
                          control: CGPoint(x: apex.x, y: apex.y - depth * 1.3))
        path.addLine(to: CGPoint(x: right.x, y: right.y - depth * 0.9))
        path.addLine(to: CGPoint(x: right.x + 2, y: right.y + 1))
        path.addLine(to: CGPoint(x: apex.x, y: apex.y + 1))
        path.closeSubpath()
    }

    /// 地面の、ゆるやかに波うつ雪
    private func drawGround(in ctx: inout GraphicsContext, size: CGSize, height: CGFloat, color: Color) {
        guard level > 0 else { return }
        let h = height * CGFloat(level)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: size.height))
        for x in stride(from: CGFloat(0), through: size.width + 12, by: 12) {
            let wave = sin(x / 130) * 0.22 + sin(x / 47) * 0.09
            p.addLine(to: CGPoint(x: x, y: size.height - h * (1 + wave)))
        }
        p.addLine(to: CGPoint(x: size.width + 12, y: size.height))
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }
}
