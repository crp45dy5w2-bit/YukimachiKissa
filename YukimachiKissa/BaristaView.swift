import SwiftUI

/// カウンターの向こうの店員。ときどきまばたきして、話すと口が動く。
struct BaristaView: View {
    @ObservedObject var mouth: Mouth
    var mood = Mood.plain
    var book = false
    var night = true
    @State private var blink = false

    var body: some View {
        Group {
            if let picture = Art.barista {
                Image(nsImage: picture).resizable().scaledToFit()
            } else {
                ZStack {
                    Portrait(night: night)
                    Face(mouth: mouth.open, blink: blink, mood: mood)
                    if book { OpenBook().transition(.opacity) }
                }
                .animation(.easeInOut(duration: 0.5), value: book)
                .aspectRatio(Portrait.size, contentMode: .fit)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(.random(in: 2.2...6)))
                blink = true
                try? await Task.sleep(for: .milliseconds(130))
                blink = false
            }
        }
        .accessibilityLabel("銀色の髪の店員")
    }
}

private func scaled(_ ctx: GraphicsContext, _ size: CGSize) -> GraphicsContext {
    var c = ctx
    c.scaleBy(x: size.width / Portrait.size.width, y: size.height / Portrait.size.height)
    return c
}
private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
/// 左半分の輪郭から、左右対称の形を作る
private func mirrored(_ build: (inout Path) -> Void) -> Path {
    var half = Path()
    build(&half)
    // 左右をほんの少し重ねて、ひとつの形にまとめる（重ねないと、つなぎ目に細い線が見える）
    let left = half.applying(CGAffineTransform(translationX: 0.75, y: 0))
    let right = left.applying(CGAffineTransform(translationX: 400, y: 0).scaledBy(x: -1, y: 1))
    return Path(left.cgPath.union(right.cgPath))
}

private enum Ink {
    static let hair = Color(red: 0.79, green: 0.79, blue: 0.87), hairDeep = Color(red: 0.53, green: 0.53, blue: 0.65), hairLight = Color(red: 0.94, green: 0.94, blue: 0.98)
    static let skin = Color(red: 1.0, green: 0.90, blue: 0.83), skinShade = Color(red: 0.93, green: 0.74, blue: 0.65)
    static let shirt = Color(red: 0.97, green: 0.96, blue: 0.95), shirtShade = Color(red: 0.78, green: 0.77, blue: 0.80)
    static let kimono = Color(red: 0.29, green: 0.36, blue: 0.56), kimonoDeep = Color(red: 0.17, green: 0.21, blue: 0.37)
    static let eye = Color(red: 0.20, green: 0.28, blue: 0.44), mouth = Color(red: 0.72, green: 0.36, blue: 0.38)
}
private func soft(_ a: Color, _ b: Color, _ center: CGPoint, _ r: CGFloat) -> GraphicsContext.Shading {
    .radialGradient(Gradient(colors: [a, a, b]), center: center, startRadius: 0, endRadius: r)
}

/// 動かない部分。頭が大きくて体の小さい、人形のような姿。
struct Portrait: View {
    static let size = CGSize(width: 400, height: 520)
    var night = true

    var body: some View {
        Canvas { base, size in base.drawLayer { layer in
            let c = scaled(layer, size)
            backHair(c)
            clothes(c)
            face(c)
            frontHair(c)
            snowflake(c, P(312, 146))
            // 店の暗さになじませる
            guard night else { return }
            var dim = c
            dim.blendMode = .sourceAtop
            dim.fill(Path(CGRect(x: 0, y: 0, width: 400, height: 520)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.16, green: 0.07, blue: 0.05).opacity(0.03), Color(red: 0.10, green: 0.04, blue: 0.05).opacity(0.24)]), startPoint: P(200, 60), endPoint: P(200, 430)))
        } }
    }

    private func backHair(_ c: GraphicsContext) {
        // あごの長さのショートボブ。えりあしは短く、毛先はふぞろい
        c.fill(mirrored { p in
            p.move(to: P(200, 40))
            p.addCurve(to: P(58, 200), control1: P(112, 40), control2: P(54, 104))
            p.addCurve(to: P(88, 322), control1: P(56, 256), control2: P(66, 298))
            p.addQuadCurve(to: P(110, 306), control: P(104, 320))
            p.addQuadCurve(to: P(128, 334), control: P(114, 324))
            p.addQuadCurve(to: P(152, 312), control: P(146, 330))
            p.addQuadCurve(to: P(172, 330), control: P(158, 326))
            p.addLine(to: P(200, 308)); p.closeSubpath()
        }, with: .linearGradient(Gradient(colors: [Ink.hairDeep, Ink.hairDeep, Color(red: 0.40, green: 0.40, blue: 0.52)]), startPoint: P(200, 60), endPoint: P(200, 334)))
    }

    private func clothes(_ c: GraphicsContext) {
        let cloth = GraphicsContext.Shading.linearGradient(Gradient(colors: [Ink.kimono, Ink.kimonoDeep]), startPoint: P(200, 318), endPoint: P(200, 470))
        // 首
        c.fill(Path(roundedRect: CGRect(x: 182, y: 286, width: 36, height: 40), cornerRadius: 8), with: .color(Ink.skinShade))
        // 胴
        let body = mirrored { p in
            p.move(to: P(200, 312)); p.addLine(to: P(176, 313))
            p.addCurve(to: P(142, 350), control1: P(156, 318), control2: P(145, 330))
            p.addLine(to: P(140, 520)); p.addLine(to: P(200, 520)); p.closeSubpath()
        }
        c.fill(body, with: cloth)
        // 胸もと。のぞいた肌と、白い半えり
        c.fill(Path { p in p.move(to: P(182, 308)); p.addLine(to: P(218, 308)); p.addLine(to: P(200, 344)); p.closeSubpath() }, with: .color(Ink.skinShade))
        // えり。向かって左を下に、右を上に重ねる（右前）
        collar(c, [P(178, 306), P(201, 342)])
        collar(c, [P(222, 306), P(181, 370)])
        // 帯と、帯揚げ・帯締め
        let sash = mirrored { p in p.move(to: P(200, 361)); p.addLine(to: P(142, 360)); p.addLine(to: P(140, 440)); p.addLine(to: P(200, 442)); p.closeSubpath() }
        c.fill(sash, with: .linearGradient(Gradient(colors: [Color(red: 0.62, green: 0.20, blue: 0.24), Color(red: 0.42, green: 0.11, blue: 0.16)]), startPoint: P(200, 360), endPoint: P(200, 442)))
        c.stroke(Path { $0.move(to: P(142, 361)); $0.addQuadCurve(to: P(258, 361), control: P(200, 365)) }, with: .color(Color(red: 0.93, green: 0.87, blue: 0.80)), lineWidth: 5)
        c.stroke(Path { $0.move(to: P(141, 385)); $0.addLine(to: P(259, 385)) }, with: .color(Color(red: 0.88, green: 0.76, blue: 0.52)), lineWidth: 4)
        // 袖。からだの前で手を重ね、たもとが下がる
        let sleeves = mirrored { p in
            p.move(to: P(156, 322))
            p.addCurve(to: P(108, 396), control1: P(126, 332), control2: P(110, 360))
            p.addCurve(to: P(112, 492), control1: P(106, 430), control2: P(106, 468))
            p.addQuadCurve(to: P(152, 490), control: P(132, 500))
            p.addCurve(to: P(180, 426), control1: P(158, 462), control2: P(170, 438))
            p.addLine(to: P(180, 400))
            p.addCurve(to: P(146, 378), control1: P(166, 400), control2: P(150, 394))
            p.addQuadCurve(to: P(150, 340), control: P(144, 358))
            p.closeSubpath()
        }
        c.fill(sleeves, with: cloth)
        c.stroke(mirroredLine([P(146, 376), P(151, 396), P(180, 400)]), with: .color(Ink.kimonoDeep.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        // 袖口の白
        c.stroke(Path { $0.move(to: P(180, 401)); $0.addLine(to: P(179, 427)); $0.move(to: P(220, 401)); $0.addLine(to: P(221, 427)) }, with: .color(Ink.shirt), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        // 雪の柄
        for (x, y, r) in [(128, 362, 7), (120, 402, 5), (143, 418, 7), (122, 440, 6), (163, 340, 4), (271, 356, 5), (282, 388, 7), (262, 420, 5), (279, 432, 7), (240, 344, 5)] as [(CGFloat, CGFloat, CGFloat)] {
            c.stroke(Path { p in
                for i in 0..<3 {
                    let a = CGFloat(i) * .pi / 3 + x
                    p.move(to: P(x - cos(a) * r, y - sin(a) * r)); p.addLine(to: P(x + cos(a) * r, y + sin(a) * r))
                }
            }, with: .color(Color(red: 0.86, green: 0.91, blue: 1.0).opacity(0.75)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
        }
        // 重ねた手
        c.fill(Path(ellipseIn: CGRect(x: 176, y: 400, width: 30, height: 27)), with: soft(Ink.skin, Ink.skinShade, P(190, 410), 24))
        c.fill(Path(ellipseIn: CGRect(x: 194, y: 402, width: 30, height: 27)), with: soft(Ink.skin, Ink.skinShade, P(210, 412), 24))
    }
    /// 白い半えりに、着物のえりを重ねた帯
    private func collar(_ c: GraphicsContext, _ ends: [CGPoint]) {
        let line = Path { $0.move(to: ends[0]); $0.addLine(to: ends[1]) }
        let side: CGFloat = ends[0].x < ends[1].x ? -1 : 1      // 外がわ
        c.stroke(line, with: .color(Ink.shirt), style: StrokeStyle(lineWidth: 13))
        c.stroke(line.applying(CGAffineTransform(translationX: side * 10, y: 4)), with: .color(Ink.kimonoDeep), style: StrokeStyle(lineWidth: 12))
        c.stroke(line.applying(CGAffineTransform(translationX: side * 10.5, y: 4)), with: .color(Ink.kimono), style: StrokeStyle(lineWidth: 9.5))
    }
    private func mirroredLine(_ p: [CGPoint]) -> Path {
        Path { path in
            for flip in [false, true] {
                let q = p.map { flip ? P(400 - $0.x, $0.y) : $0 }
                path.move(to: q[0]); path.addQuadCurve(to: q[2], control: q[1])
            }
        }
    }

    private func face(_ c: GraphicsContext) {
        let head = mirrored { p in
            p.move(to: P(200, 90))
            p.addCurve(to: P(84, 206), control1: P(126, 90), control2: P(84, 140))
            p.addCurve(to: P(200, 306), control1: P(84, 272), control2: P(140, 306))
            p.closeSubpath()
        }
        c.fill(head, with: soft(Ink.skin, Ink.skinShade, P(200, 216), 168))
        // 前髪の影
        var shade = c
        shade.clip(to: head)
        shade.addFilter(.blur(radius: 9 * c.transform.a))
        shade.fill(Path(ellipseIn: CGRect(x: 70, y: 60, width: 260, height: 124)), with: .color(Ink.skinShade.opacity(0.75)))
        // ほお
        for x in [126, 274] as [CGFloat] {
            c.fill(Path(ellipseIn: CGRect(x: x - 24, y: 244, width: 48, height: 30)), with: .radialGradient(
                Gradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.52).opacity(0.36), Color(red: 0.98, green: 0.55, blue: 0.52).opacity(0)]), center: P(x, 259), startRadius: 0, endRadius: 24))
        }
    }

    private func frontHair(_ c: GraphicsContext) {
        let tone = Gradient(stops: [.init(color: Ink.hair, location: 0), .init(color: Ink.hairLight, location: 0.30), .init(color: Ink.hair, location: 0.60), .init(color: Ink.hairDeep, location: 1.15)])
        // 分け目の右がわ。耳の前へすとんと落ちる
        let right = Path { p in
            p.move(to: P(226, 35))
            p.addCurve(to: P(342, 204), control1: P(300, 34), control2: P(350, 110))
            p.addCurve(to: P(316, 326), control1: P(342, 258), control2: P(336, 302))
            p.addCurve(to: P(309, 274), control1: P(313, 310), control2: P(311, 292))
            p.addCurve(to: P(296, 302), control1: P(307, 286), control2: P(303, 296))
            p.addCurve(to: P(292, 176), control1: P(304, 262), control2: P(302, 212))
            p.addLine(to: P(236, 70)); p.closeSubpath()
        }
        c.fill(right, with: .linearGradient(tone, startPoint: P(200, 34), endPoint: P(200, 326)))
        // 分け目の左がわ。片目をかくして、ななめに流す
        let sweep = Path { p in
            p.move(to: P(240, 35))
            p.addCurve(to: P(57, 208), control1: P(124, 24), control2: P(48, 106))
            p.addCurve(to: P(82, 328), control1: P(57, 260), control2: P(62, 302))
            p.addCurve(to: P(99, 278), control1: P(93, 314), control2: P(99, 298))
            p.addCurve(to: P(120, 312), control1: P(103, 292), control2: P(110, 304))
            p.addCurve(to: P(138, 258), control1: P(131, 296), control2: P(137, 278))
            p.addCurve(to: P(160, 288), control1: P(143, 270), control2: P(150, 281))
            p.addCurve(to: P(180, 228), control1: P(172, 270), control2: P(178, 250))
            p.addCurve(to: P(199, 248), control1: P(184, 236), control2: P(190, 243))
            p.addCurve(to: P(224, 194), control1: P(211, 232), control2: P(220, 214))
            p.addCurve(to: P(247, 205), control1: P(230, 199), control2: P(238, 203))
            p.addCurve(to: P(266, 172), control1: P(256, 196), control2: P(262, 185))
            p.addCurve(to: P(304, 196), control1: P(276, 183), control2: P(289, 191))
            p.addCurve(to: P(240, 35), control1: P(306, 130), control2: P(288, 58))
        }
        // 前髪が落とす、うすい影
        var under = c
        under.addFilter(.shadow(color: Color(red: 0.45, green: 0.25, blue: 0.28).opacity(0.35), radius: 5 * c.transform.a, x: 2 * c.transform.a, y: 4 * c.transform.a))
        under.fill(sweep, with: .linearGradient(tone, startPoint: P(230, 30), endPoint: P(150, 318)))
        // やわらかいつや
        var shine = c
        shine.clip(to: sweep)
        shine.addFilter(.blur(radius: 7 * c.transform.a))
        shine.stroke(Path { $0.move(to: P(84, 158)); $0.addQuadCurve(to: P(232, 84), control: P(138, 92)) }, with: .color(.white.opacity(0.65)), style: StrokeStyle(lineWidth: 15, lineCap: .round))
        // 毛の流れ。分け目から、毛束の境目へ
        for (tip, k, from) in [(P(99, 278), P(92, 170), P(170, 78)), (P(138, 258), P(136, 166), P(198, 84)), (P(180, 228), P(184, 150), P(222, 84)), (P(224, 194), P(228, 138), P(238, 80)), (P(266, 172), P(268, 124), P(250, 72))] {
            c.stroke(Path { $0.move(to: tip); $0.addQuadCurve(to: from, control: k) }, with: .linearGradient(Gradient(colors: [Ink.hairDeep.opacity(0.75), Ink.hairDeep.opacity(0)]), startPoint: tip, endPoint: from), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        }
        c.stroke(Path { $0.move(to: P(309, 274)); $0.addQuadCurve(to: P(300, 120), control: P(322, 196)) }, with: .color(Ink.hairDeep.opacity(0.45)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    }

    private func snowflake(_ c: GraphicsContext, _ o: CGPoint) {
        for i in 0..<6 {
            let a = CGFloat(i) * .pi / 3 + .pi / 6
            c.stroke(Path { p in
                p.move(to: o); p.addLine(to: P(o.x + cos(a) * 19, o.y + sin(a) * 19))
                for d in [-0.8, 0.8] as [CGFloat] {
                    let m = P(o.x + cos(a) * 11, o.y + sin(a) * 11)
                    p.move(to: m); p.addLine(to: P(m.x + cos(a + d) * 7, m.y + sin(a + d) * 7))
                }
            }, with: .color(Color(red: 0.32, green: 0.50, blue: 0.80)), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
        }
    }
}

/// 動く部分（目・眉・口）。表情は、この組み合わせで作る。
struct Face: View {
    let mouth: CGFloat
    let blink: Bool
    var mood = Mood.plain

    var body: some View {
        Canvas { base, size in
            let c = scaled(base, size)
            if mood == .shy { blush(c) }
            // 片目は前髪のかげ。見えているほうだけ描く
            eye(c, 257)
            brow(c, 257, 1)
            lips(c)
        }
    }

    private func curve(_ c: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ k: CGPoint, _ color: Color, _ w: CGFloat) {
        c.stroke(Path { $0.move(to: a); $0.addQuadCurve(to: b, control: k) }, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
    }

    private func eye(_ c: GraphicsContext, _ x: CGFloat) {
        // 笑うと、目は上向きの弓なり
        if mood == .smile { return curve(c, P(x - 13, 234), P(x + 13, 234), P(x, 214), Ink.eye, 4.4) }
        if blink { return curve(c, P(x - 12, 231), P(x + 12, 231), P(x, 240), Ink.eye, 4) }
        let h: CGFloat = mood == .surprised ? 37 : mood == .worried || mood == .shy ? 27 : 32
        let w: CGFloat = mood == .surprised ? 24 : 22
        // 考えるときは斜め上、照れるときは横下を見る
        let look = mood == .thinking ? CGSize(width: 5, height: -3) : mood == .shy ? CGSize(width: -5, height: 3) : .zero
        let r = CGRect(x: x - w / 2 + look.width, y: 230 - h / 2 + look.height, width: w, height: h)
        c.fill(Path(ellipseIn: r), with: .linearGradient(
            Gradient(colors: [Color(red: 0.11, green: 0.15, blue: 0.28), Color(red: 0.32, green: 0.47, blue: 0.70)]), startPoint: P(x, r.minY + 4), endPoint: P(x, r.maxY + 2)))
        c.fill(Path(ellipseIn: CGRect(x: r.minX + 5, y: r.minY + 5, width: 8, height: 9)), with: .color(.white.opacity(0.92)))
    }

    /// 眉は、そろった前髪ごしにうっすら見せる
    private func brow(_ c: GraphicsContext, _ x: CGFloat, _ side: CGFloat) {
        let ink = Color(red: 0.40, green: 0.43, blue: 0.55).opacity(0.85)
        let inner = x - 12 * side, outer = x + 13 * side
        switch mood {
        case .worried: curve(c, P(inner, 196), P(outer, 206), P(x, 198), ink, 4)
        case .surprised: curve(c, P(inner, 192), P(outer, 194), P(x, 183), ink, 4)
        case .shy: curve(c, P(inner, 199), P(outer, 205), P(x, 198), ink, 3.6)
        case .thinking: curve(c, P(inner, side > 0 ? 195 : 203), P(outer, side > 0 ? 193 : 201), P(x, side > 0 ? 187 : 200), ink, 4)
        case .plain, .smile: break
        }
    }

    private func blush(_ c: GraphicsContext) {
        let x: CGFloat = 274
            c.fill(Path(ellipseIn: CGRect(x: x - 30, y: 240, width: 60, height: 38)), with: .radialGradient(
                Gradient(colors: [Color(red: 0.98, green: 0.42, blue: 0.42).opacity(0.55), Color(red: 0.98, green: 0.42, blue: 0.42).opacity(0)]), center: P(x, 259), startRadius: 0, endRadius: 30))
    }

    private func lips(_ c: GraphicsContext) {
        let y: CGFloat = 274
        if mouth < 0.12 {
            switch mood {
            case .worried: curve(c, P(192, y + 4), P(208, y + 4), P(200, y - 3), Ink.mouth, 3.2)
            case .thinking: curve(c, P(194, y + 1), P(206, y + 1), P(200, y + 1), Ink.mouth, 3.2)
            case .surprised: c.fill(Path(ellipseIn: CGRect(x: 195, y: y - 4, width: 10, height: 12)), with: .color(Color(red: 0.60, green: 0.24, blue: 0.28)))
            case .smile: curve(c, P(187, y - 2), P(213, y - 2), P(200, y + 12), Ink.mouth, 3.4)
            case .shy: curve(c, P(193, y), P(207, y), P(200, y + 6), Ink.mouth, 3.2)
            case .plain: curve(c, P(192, y + 1), P(208, y + 1), P(200, y - 1), Ink.mouth, 3.2)   // ふだんは笑わず、すっと結ぶ
            }
            return
        }
        let w = (mood == .smile ? 10 : 7) + mouth * 3, h = 6 + mouth * 12
        let open = Path { p in
            p.move(to: P(200 - w, y - 2)); p.addQuadCurve(to: P(200 + w, y - 2), control: P(200, y))
            p.addCurve(to: P(200 - w, y - 2), control1: P(200 + w, y - 2 + h * 1.3), control2: P(200 - w, y - 2 + h * 1.3))
        }
        c.fill(open, with: .color(Color(red: 0.60, green: 0.24, blue: 0.28)))
        var tongue = c
        tongue.clip(to: open)
        tongue.fill(Path(ellipseIn: CGRect(x: 193, y: y - 2 + h * 0.6, width: 14, height: 12)), with: .color(Color(red: 0.93, green: 0.54, blue: 0.54)))
    }
}

/// 朗読のときに持つ、ひらいた本。こちらからは表紙の裏がわが見える
private struct OpenBook: View {
    var body: some View {
        Canvas { base, size in
            let c = scaled(base, size)
            let cloth = Color(red: 0.47, green: 0.36, blue: 0.27), dark = Color(red: 0.27, green: 0.19, blue: 0.14)
            // 紙
            c.fill(mirrored { p in
                p.move(to: P(200, 362)); p.addQuadCurve(to: P(138, 354), control: P(168, 346))
                p.addLine(to: P(138, 372)); p.addLine(to: P(200, 378)); p.closeSubpath()
            }, with: .color(Color(red: 0.90, green: 0.86, blue: 0.78)))
            // 表紙
            c.fill(mirrored { p in
                p.move(to: P(200, 370)); p.addQuadCurve(to: P(132, 362), control: P(166, 356))
                p.addLine(to: P(136, 428)); p.addQuadCurve(to: P(200, 438), control: P(168, 424)); p.closeSubpath()
            }, with: .linearGradient(Gradient(colors: [cloth, dark]), startPoint: P(200, 356), endPoint: P(200, 440)))
            c.fill(Path(roundedRect: CGRect(x: 195, y: 367, width: 10, height: 71), cornerRadius: 3), with: .color(dark))
            // 表紙の枠
            c.stroke(Path { p in p.move(to: P(144, 371)); p.addQuadCurve(to: P(188, 375), control: P(166, 367)); p.addLine(to: P(188, 425)); p.addQuadCurve(to: P(147, 420), control: P(166, 418)); p.closeSubpath() }, with: .color(Color(red: 0.80, green: 0.68, blue: 0.45).opacity(0.6)), lineWidth: 1.4)
            c.stroke(Path { p in p.move(to: P(256, 371)); p.addQuadCurve(to: P(212, 375), control: P(234, 367)); p.addLine(to: P(212, 425)); p.addQuadCurve(to: P(253, 420), control: P(234, 418)); p.closeSubpath() }, with: .color(Color(red: 0.80, green: 0.68, blue: 0.45).opacity(0.6)), lineWidth: 1.4)
            // 本をささえる手
            for x in [124, 250] as [CGFloat] {
                c.fill(Path(ellipseIn: CGRect(x: x, y: 396, width: 26, height: 30)), with: .radialGradient(Gradient(colors: [Ink.skin, Ink.skinShade]), center: P(x + 13, 406), startRadius: 2, endRadius: 24))
            }
        }
    }
}
