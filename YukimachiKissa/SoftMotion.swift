import SwiftUI
import QuartzCore

// ずっと続く動きを SwiftUI にまかせると、毎コマ描きなおして CPU を使う。
// 雪と同じように Core Animation に渡して、GPU にまかせる。

/// 中身を独立した NSView にのせる。SwiftUI の絵と NSView が混ざると重なり順が入れかわることがあるので、
/// 前後が大事なものは、どれもこれに入れて並べる。breathing なら、息をするようにゆっくり上下する。
struct Plate<Content: View>: NSViewRepresentable {
    var breathing = false
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> PlateView<Content> { PlateView(content(), breathing) }
    func updateNSView(_ view: PlateView<Content>, context: Context) { view.host.rootView = content() }
}

final class PlateView<Content: View>: NSView {
    private let breathing: Bool
    let host: NSHostingView<Content>
    init(_ content: Content, _ breathing: Bool) {
        self.breathing = breathing
        host = NSHostingView(rootView: content)
        host.sizingOptions = []
        host.safeAreaRegions = []   // タイトルバーの下まで絵を広げる
        super.init(frame: .zero)
        wantsLayer = true
        host.wantsLayer = true
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); host.frame = bounds }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard breathing, window != nil else { return }
        let a = CABasicAnimation(keyPath: "transform.translation.y")
        a.fromValue = -1.5
        a.toValue = 1.5
        a.duration = 2.6
        a.autoreverses = true
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        host.layer?.add(a, forKey: "breath")
    }
}

/// カップの湯気
struct Steam: NSViewRepresentable {
    var night = true
    func makeNSView(context: Context) -> SteamView { let v = SteamView(); v.night = night; return v }
    func updateNSView(_ view: SteamView, context: Context) {}
}

final class SteamView: NSView {
    var night = true
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layer?.sublayers = nil
        guard window != nil else { return }
        for i in 0..<3 {
            // ふちがぼやけた、細長い光のかたまり
            let l = CAGradientLayer()
            l.type = .radial
            l.colors = night ? [CGColor(gray: 1, alpha: 0.34), CGColor(gray: 1, alpha: 0)]
                : [CGColor(red: 0.55, green: 0.62, blue: 0.74, alpha: 0.34), CGColor(red: 0.55, green: 0.62, blue: 0.74, alpha: 0)]   // 白い壁の前でも見えるように
            l.startPoint = CGPoint(x: 0.5, y: 0.5)
            l.endPoint = CGPoint(x: 1, y: 1)
            l.frame = CGRect(x: 4 + CGFloat(i) * 9, y: 0, width: 15, height: 46)
            l.opacity = 0
            let rise = CABasicAnimation(keyPath: "transform.translation.y")
            rise.fromValue = -8
            rise.toValue = 34
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 0]
            fade.keyTimes = [0, 0.35, 1]
            let g = CAAnimationGroup()
            g.animations = [rise, fade]
            g.duration = 3.4
            g.repeatCount = .infinity
            g.timeOffset = Double(i) * 1.13
            g.isRemovedOnCompletion = false
            l.add(g, forKey: "steam")
            layer?.addSublayer(l)
        }
    }
}
