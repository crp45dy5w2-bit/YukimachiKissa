import SwiftUI
import QuartzCore

/// 降ってくる雪。しんしんと、途切れず降る。
/// 毎フレーム自分で描くと重くなるので、一粒ごとに「落ちる動き」を
/// Core Animation に渡して、あとの描画は GPU にまかせる。
struct SnowView: NSViewRepresentable {
    /// 増えるたびに雪が舞う
    let gusts: Int
    var night = false

    func makeNSView(context: Context) -> SnowLayerView { SnowLayerView() }

    func updateNSView(_ view: SnowLayerView, context: Context) {
        view.gusts = gusts
        view.night = night
    }
}

final class SnowLayerView: NSView {
    var gusts = 0 { didSet { if gusts > oldValue { flurry = 1 } } }
    var night = false

    /// 舞っている強さ。合図で1になって、だんだん静まる
    private var flurry = 0.0
    private var carry = 0.0
    private var flakes: [(layer: CALayer, end: CFTimeInterval)] = []
    private var timer: Timer?
    private let fade = CAGradientLayer()
    private let interval = 0.25

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // 町のあたりで、溶けるように消える
        fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1)]
        fade.locations = [0, 0.2, 1]
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        layer?.mask = fade
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    /// 雪ごしに、下のボタンを押せるように
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        // 落ちきった粒を片づける
        flakes.removeAll { flake in
            guard flake.end < now else { return false }
            flake.layer.removeFromSuperlayer()
            return true
        }
        // ほかの窓に隠れて見えないあいだは、降らせない
        guard let window, window.occlusionState.contains(.visible), bounds.width > 0 else { return }

        // 幅360の窓で、いつもは1秒に9粒、舞った直後は約40粒
        carry += interval * Double(bounds.width) / 360 * (9 + 30 * flurry)
        flurry = flurry < 0.02 ? 0 : flurry * 0.8
        while carry >= 1 {
            carry -= 1
            if flakes.count < 700 { drop(at: now + .random(in: 0...interval)) }
        }
    }

    private func drop(at start: CFTimeInterval) {
        let r = CGFloat.random(in: 1.3...3.2)
        let speed = (28 + r * 14 + .random(in: 0...18)) * (1 + CGFloat(flurry) * 0.4)   // 大きい粒ほど少し速く
        let top = bounds.height + 6, bottom: CGFloat = -8
        let duration = CFTimeInterval((top - bottom) / speed)

        let flake = CALayer()
        flake.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
        flake.position = CGPoint(x: .random(in: 0...bounds.width), y: bottom)
        flake.contents = night ? Self.nightDot : Self.dayDot
        flake.opacity = .random(in: 0.4...0.8)

        let fall = CABasicAnimation(keyPath: "position.y")
        fall.fromValue = top
        fall.toValue = bottom
        fall.duration = duration
        fall.beginTime = start

        let sway = CABasicAnimation(keyPath: "position.x")
        let width = CGFloat.random(in: 6...18) * (Bool.random() ? 1 : -1)
        sway.isAdditive = true
        sway.fromValue = -width
        sway.toValue = width
        sway.duration = .random(in: 2.0...4.5)
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timeOffset = .random(in: 0...4)

        flake.add(fall, forKey: "fall")
        flake.add(sway, forKey: "sway")
        layer?.addSublayer(flake)
        flakes.append((flake, start + duration))
    }

    private static let dayDot = dot(Palette(night: false).snow)
    private static let nightDot = dot(Palette(night: true).snow)

    private static func dot(_ color: Color) -> CGImage? {
        let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.setFillColor(NSColor(color).cgColor)
        ctx?.fillEllipse(in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return ctx?.makeImage()
    }
}
