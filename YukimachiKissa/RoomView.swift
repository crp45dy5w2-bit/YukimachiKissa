import SwiftUI

/// Art フォルダに同じ名前の画像（png / jpg）を置くと、コードで描いた仮の絵と入れかわる。
///   room     … 店内（横長。窓の外まで描かれたもの）
///   barista  … 店員（背景が透明な png、腰から上）
enum Art {
    static let room = load("room"), barista = load("barista")
    private static func load(_ name: String) -> NSImage? {
        for ext in ["png", "jpg", "jpeg"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) { return NSImage(contentsOf: url) }
        }
        return nil
    }
}

struct Wood {
    let night: Bool
    // 昼は、日の入る明るい木の色
    var dark: Color { night ? Color(red: 0.13, green: 0.075, blue: 0.055) : Color(red: 0.71, green: 0.63, blue: 0.555) }
    var mid: Color { night ? Color(red: 0.24, green: 0.14, blue: 0.095) : Color(red: 0.775, green: 0.695, blue: 0.615) }
    var light: Color { night ? Color(red: 0.36, green: 0.22, blue: 0.14) : Color(red: 0.86, green: 0.79, blue: 0.715) }
    static let lamp = Color(red: 1.0, green: 0.82, blue: 0.52)
}

/// 店内・店員・カウンターを重ねた、ひとつの場面
struct CafeScene: View {
    let mouth: Mouth
    let mood: Mood
    var book = false
    var night = true
    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            ZStack {
                Plate { RoomView(night: night) }
                Plate(breathing: true) { BaristaView(mouth: mouth, mood: mood, book: book, night: night) }
                    .aspectRatio(400.0 / 520, contentMode: .fit)
                    .frame(height: s.height * 0.64)
                    .position(x: s.width * 0.53, y: s.height * 0.385)
                Plate { CounterView(night: night) }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 夜の店の暗さ。灯りの届かないすみほど沈む。すでに描いたものの上にだけ重ねる。
private func dusk(_ ctx: GraphicsContext, _ s: CGSize, _ k: Double = 1) {
    var c = ctx
    c.blendMode = .sourceAtop
    c.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(
        Gradient(colors: [Color(red: 0.08, green: 0.04, blue: 0.04).opacity(0.26 * k), Color(red: 0.05, green: 0.02, blue: 0.03).opacity(0.72 * k)]),
        center: CGPoint(x: s.width * 0.53, y: s.height * 0.28), startRadius: s.height * 0.10, endRadius: max(s.width, s.height) * 0.66))
}

/// 喫茶店の中。窓の外には、いつもの雪の町。
struct RoomView: View {
    var night = true
    var body: some View {
        if let room = Art.room {
            GeometryReader { geo in
                Image(nsImage: room).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
            }
        } else {
            GeometryReader { geo in
                let s = geo.size, w = Self.window(s)
                ZStack(alignment: .topLeading) {
                    Wall(night: night)
                    ZStack {
                        LinearGradient(colors: night ? [Palette.nightSkyTop, Palette.nightSkyBottom] : [.white, Color(red: 0.85, green: 0.89, blue: 0.965)], startPoint: .top, endPoint: .bottom)
                        CityscapeView(night: night, level: 0.9).frame(height: w.height * 1.5).frame(height: w.height, alignment: .bottom)
                        SnowView(gusts: 0, night: night)
                        // ガラスに映る、店の灯り
                        if night { LinearGradient(colors: [Wood.lamp.opacity(0.10), .black.opacity(0.22)], startPoint: .topTrailing, endPoint: .bottomLeading) }
                    }
                    .frame(width: w.width, height: w.height).clipped().offset(x: w.minX, y: w.minY)
                    Furniture(night: night)
                }
            }
        }
    }
    static func window(_ s: CGSize) -> CGRect { CGRect(x: s.width * 0.05, y: s.height * 0.10, width: s.width * 0.34, height: s.height * 0.40) }
}

private struct Wall: View {
    let night: Bool
    private var wood: Wood { Wood(night: night) }
    var body: some View {
        Canvas { ctx, s in
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(
                Gradient(colors: night ? [Color(red: 0.60, green: 0.575, blue: 0.565), Color(red: 0.70, green: 0.67, blue: 0.655)] : [Color(red: 0.985, green: 0.985, blue: 0.99), Color(red: 0.90, green: 0.915, blue: 0.945)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height * 0.7)))
            // 腰板
            let top = s.height * 0.55
            ctx.fill(Path(CGRect(x: 0, y: top, width: s.width, height: s.height - top)), with: .color(wood.dark))
            ctx.fill(Path(CGRect(x: 0, y: top, width: s.width, height: 5)), with: .color(wood.light.opacity(0.7)))
            for x in stride(from: CGFloat(0), to: s.width, by: 46) {
                ctx.fill(Path(CGRect(x: x, y: top + 5, width: 1.5, height: s.height)), with: .color(.black.opacity(night ? 0.35 : 0.08)))
            }
            if night { dusk(ctx, s) }
        }
    }
}

/// 窓枠・棚・ランプ
private struct Furniture: View {
    let night: Bool
    private var wood: Wood { Wood(night: night) }
    var body: some View {
        Canvas { base, s in base.drawLayer { ctx in
            frame(ctx, RoomView.window(s))
            shelves(ctx, CGRect(x: s.width * 0.67, y: s.height * 0.13, width: s.width * 0.28, height: s.height * 0.38))
            if night { dusk(ctx, s) }
            }
            // ランプは暗くしたあとに描いて、灯りだけを明るく残す
            for x in [0.22, 0.53, 0.81] { lamp(base, CGPoint(x: s.width * x, y: s.height * 0.115), s) }
        }
        .allowsHitTesting(false)
    }

    private func lamp(_ ctx: GraphicsContext, _ c: CGPoint, _ s: CGSize) {
        ctx.fill(Path(CGRect(x: c.x - 1, y: 0, width: 2, height: c.y - 16)), with: .color(night ? .black.opacity(0.6) : Color(red: 0.55, green: 0.58, blue: 0.64)))
        let R = s.height * 0.46
        var glow = ctx
        glow.blendMode = .plusLighter
        // 昼は灯りを消しておく
        if night { glow.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)),
                  with: .radialGradient(Gradient(colors: [Wood.lamp.opacity(0.42), Color(red: 1.0, green: 0.70, blue: 0.45).opacity(0.13), .clear]), center: c, startRadius: 4, endRadius: R)) }
        var shade = Path()
        shade.move(to: CGPoint(x: c.x - 8, y: c.y - 18))
        shade.addLine(to: CGPoint(x: c.x + 8, y: c.y - 18))
        shade.addQuadCurve(to: CGPoint(x: c.x + 32, y: c.y + 8), control: CGPoint(x: c.x + 28, y: c.y - 14))
        shade.addLine(to: CGPoint(x: c.x - 32, y: c.y + 8))
        shade.addQuadCurve(to: CGPoint(x: c.x - 8, y: c.y - 18), control: CGPoint(x: c.x - 28, y: c.y - 14))
        ctx.fill(shade, with: .linearGradient(Gradient(colors: night ? [Color(red: 0.62, green: 0.36, blue: 0.14), Color(red: 1, green: 0.80, blue: 0.46)] : [Color(red: 0.80, green: 0.62, blue: 0.42), Color(red: 0.93, green: 0.79, blue: 0.60)]), startPoint: CGPoint(x: c.x, y: c.y - 18), endPoint: CGPoint(x: c.x, y: c.y + 8)))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y + 2, width: 18, height: 13)), with: .color(night ? Color(red: 1, green: 0.95, blue: 0.82) : Color(red: 0.97, green: 0.96, blue: 0.94)))
    }

    private func frame(_ ctx: GraphicsContext, _ r: CGRect) {
        var p = Path()
        p.addRect(r.insetBy(dx: -5, dy: -5))
        p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        ctx.stroke(p, with: .color(wood.mid), lineWidth: 11)
        var thin = Path()
        for y in [r.minY + r.height * 0.34] { thin.move(to: CGPoint(x: r.minX, y: y)); thin.addLine(to: CGPoint(x: r.maxX, y: y)) }
        ctx.stroke(thin, with: .color(wood.mid), lineWidth: 6)
        ctx.stroke(Path(r.insetBy(dx: -10, dy: -10)), with: .color(wood.light.opacity(0.55)), lineWidth: 1.5)
        // 窓台と、外側に積もった雪
        var snow = Path()
        snow.move(to: CGPoint(x: r.minX, y: r.maxY))
        for x in stride(from: r.minX, through: r.maxX, by: 8) { snow.addLine(to: CGPoint(x: x, y: r.maxY - 9 - sin(x / 37) * 3 - sin(x / 13) * 1.2)) }
        snow.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); snow.closeSubpath()
        ctx.fill(snow, with: .color(night ? Color(red: 0.74, green: 0.79, blue: 0.90) : .white))
        ctx.fill(Path(roundedRect: CGRect(x: r.minX - 22, y: r.maxY + 4, width: r.width + 44, height: 13), cornerRadius: 2), with: .color(wood.light))
    }

    private func shelves(_ ctx: GraphicsContext, _ r: CGRect) {
        ctx.fill(Path(r), with: .color(wood.dark.opacity(0.92)))
        ctx.stroke(Path(r), with: .color(wood.mid), lineWidth: 9)
        var rng = SeededRandom(seed: 5)
        let rows = 3
        for row in 1...rows {
            let y = r.minY + r.height * CGFloat(row) / CGFloat(rows)
            ctx.fill(Path(CGRect(x: r.minX, y: y - 8, width: r.width, height: 8)), with: .color(wood.light.opacity(0.85)))
            var x = r.minX + 16
            while x < r.maxX - 34 {
                let tone = [Color(red: 0.86, green: 0.82, blue: 0.74), Color(red: 0.36, green: 0.44, blue: 0.56), Color(red: 0.56, green: 0.27, blue: 0.20), Color(red: 0.62, green: 0.60, blue: 0.50)]
                    .randomElement(using: &rng)!.opacity(0.72)
                if row == 2 { // 豆の瓶
                    let h = r.height * 0.20
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y - 8 - h, width: 25, height: h), cornerRadius: 4), with: .color(.white.opacity(night ? 0.13 : 0.35)))
                    ctx.fill(Path(roundedRect: CGRect(x: x + 2, y: y - 10 - h * 0.66, width: 21, height: h * 0.66), cornerRadius: 3), with: .color(Color(red: 0.25, green: 0.13, blue: 0.07)))
                    ctx.fill(Path(roundedRect: CGRect(x: x + 3, y: y - 14 - h, width: 19, height: 8), cornerRadius: 2), with: .color(wood.light))
                    x += 33
                } else {
                    cup(ctx, CGPoint(x: x + 12, y: y - 8), 1, tone)
                    x += 42
                }
            }
        }
    }

    static func cupPath(_ foot: CGPoint, _ k: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: foot.x - 12 * k, y: foot.y - 18 * k))
        p.addLine(to: CGPoint(x: foot.x + 12 * k, y: foot.y - 18 * k))
        p.addCurve(to: CGPoint(x: foot.x + 5 * k, y: foot.y - 2 * k), control1: CGPoint(x: foot.x + 12 * k, y: foot.y - 8 * k), control2: CGPoint(x: foot.x + 9 * k, y: foot.y - 3 * k))
        p.addLine(to: CGPoint(x: foot.x - 5 * k, y: foot.y - 2 * k))
        p.addCurve(to: CGPoint(x: foot.x - 12 * k, y: foot.y - 18 * k), control1: CGPoint(x: foot.x - 9 * k, y: foot.y - 3 * k), control2: CGPoint(x: foot.x - 12 * k, y: foot.y - 8 * k))
        return p
    }
    private func cup(_ ctx: GraphicsContext, _ foot: CGPoint, _ k: CGFloat, _ color: Color) { drawCup(ctx, foot, k, color) }

}

func drawCup(_ ctx: GraphicsContext, _ foot: CGPoint, _ k: CGFloat, _ color: Color) {
    ctx.stroke(Path(ellipseIn: CGRect(x: foot.x + 8 * k, y: foot.y - 16 * k, width: 10 * k, height: 9 * k)), with: .color(color), lineWidth: 2.4 * k)
    ctx.fill(Furniture.cupPath(foot, k), with: .color(color))
    ctx.fill(Path(ellipseIn: CGRect(x: foot.x - 15 * k, y: foot.y - 4 * k, width: 30 * k, height: 5 * k)), with: .color(color))
}

/// 手前のカウンター。サイフォンと、湯気の立つカップ。
struct CounterView: View {
    var night = true
    private var wood: Wood { Wood(night: night) }
    static let top: CGFloat = 0.60
    var body: some View {
        if Art.room == nil {
            GeometryReader { geo in
                let s = geo.size
                Canvas { base, s in base.drawLayer { ctx in
                    let y = s.height * Self.top
                    ctx.fill(Path(CGRect(x: 0, y: y, width: s.width, height: s.height - y)), with: .linearGradient(
                        Gradient(colors: [night ? Color(red: 0.27, green: 0.155, blue: 0.10) : Color(red: 0.81, green: 0.73, blue: 0.655), wood.dark]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: s.height)))
                    ctx.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 20)), with: .linearGradient(
                        Gradient(colors: night ? [Color(red: 0.58, green: 0.36, blue: 0.21), Color(red: 0.40, green: 0.24, blue: 0.15)] : [Color(red: 0.90, green: 0.83, blue: 0.75), Color(red: 0.82, green: 0.73, blue: 0.64)]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + 20)))
                    siphon(ctx, CGPoint(x: s.width * 0.72, y: y + 6))
                    drawCup(ctx, CGPoint(x: s.width * 0.36, y: y + 12), 1.7, Color(red: 0.93, green: 0.90, blue: 0.84))
                    if night { dusk(ctx, s, 0.75) }
                } }
                Steam(night: night).id(night).frame(width: 40, height: 70).position(x: s.width * 0.36, y: s.height * Self.top - 52)
            }
            .allowsHitTesting(false)
        }
    }
    private func siphon(_ ctx: GraphicsContext, _ f: CGPoint) {
        let metal = Color(red: 0.72, green: 0.56, blue: 0.34), glass = night ? Color.white.opacity(0.20) : Color(red: 0.50, green: 0.60, blue: 0.74).opacity(0.24)
        let coffee = Color(red: 0.24, green: 0.11, blue: 0.05)
        ctx.fill(Path(roundedRect: CGRect(x: f.x - 34, y: f.y - 6, width: 78, height: 8), cornerRadius: 3), with: .color(metal))
        ctx.fill(Path(CGRect(x: f.x + 34, y: f.y - 112, width: 5, height: 108)), with: .color(metal))
        ctx.fill(Path(CGRect(x: f.x, y: f.y - 76, width: 38, height: 5)), with: .color(metal))
        let bulb = CGRect(x: f.x - 25, y: f.y - 72, width: 50, height: 50)
        var lower = ctx
        lower.clip(to: Path(ellipseIn: bulb))
        lower.fill(Path(CGRect(x: bulb.minX, y: bulb.midY - 2, width: 50, height: 30)), with: .color(coffee))
        ctx.fill(Path(ellipseIn: bulb), with: .color(glass))
        ctx.fill(Path(roundedRect: CGRect(x: f.x - 18, y: f.y - 122, width: 36, height: 44), cornerRadius: 12), with: .color(glass))
        ctx.fill(Path(roundedRect: CGRect(x: f.x - 15, y: f.y - 104, width: 30, height: 24), cornerRadius: 9), with: .color(coffee.opacity(0.9)))
        ctx.stroke(Path { $0.addArc(center: CGPoint(x: f.x, y: f.y - 47), radius: 19, startAngle: .degrees(200), endAngle: .degrees(250), clockwise: false) }, with: .color(.white.opacity(0.6)), lineWidth: 2)
        // アルコールランプの火
        ctx.fill(Path(ellipseIn: CGRect(x: f.x - 4, y: f.y - 19, width: 8, height: 14)), with: .color(Color(red: 1, green: 0.72, blue: 0.30)))
    }
}

