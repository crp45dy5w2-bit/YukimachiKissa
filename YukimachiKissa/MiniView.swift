import SwiftUI

/// 窓を小さくたたむ・もどす。大きいときと小さいときの場所を、べつべつに覚えておく
@MainActor
final class MiniMode: ObservableObject {
    static let shared = MiniMode()
    static let height: CGFloat = 124

    @Published private(set) var on = UserDefaults.standard.bool(forKey: "mini")
    /// 見えないタイトルバーの高さ。窓の高さは、中身の高さにこれを足したものになる
    @Published private(set) var titleBar: CGFloat = 32
    fileprivate weak var window: NSWindow?

    func toggle() { on ? expand() : shrink() }
    func shrink() { if !on { change(to: true) } }
    func expand() { if on { change(to: false) } }

    private func change(to mini: Bool) {
        guard let w = window else { return }
        // 全画面のときは、ふつうの窓にもどしてから小さくする
        if mini, w.styleMask.contains(.fullScreen) {
            var seen: NSObjectProtocol?
            seen = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: w, queue: .main) { _ in
                if let s = seen { NotificationCenter.default.removeObserver(s) }
                MainActor.assumeIsolated { MiniMode.shared.change(to: true) }
            }
            w.toggleFullScreen(nil)
            return
        }
        let old = w.frame
        remember()
        on = mini
        UserDefaults.standard.set(mini, forKey: "mini")
        // 中身が入れかわってから、窓の大きさを決める
        DispatchQueue.main.async { [self] in
            dress()
            place(near: old)
        }
    }

    private func key(_ mini: Bool) -> String { mini ? "miniFrame" : "fullFrame" }
    func remember() {
        guard let w = window, !w.styleMask.contains(.fullScreen) else { return }
        UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: key(on))
    }

    private func place(near old: NSRect) {
        guard let w = window else { return }
        var r = UserDefaults.standard.string(forKey: key(on)).map(NSRectFromString) ?? .zero
        if on { r.size.height = Self.height }
        // はじめてのとき、または前の場所の画面がもうないときは、いまの窓の右上に合わせる
        if r.width < 100 || !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(r).width > 80 && $0.visibleFrame.intersection(r).height > 40 }) {
            r.size = on ? NSSize(width: 420, height: Self.height) : NSSize(width: 1080, height: 720)
            r.origin = NSPoint(x: old.maxX - r.width, y: old.maxY - r.height)
            if let v = (w.screen ?? NSScreen.main)?.visibleFrame {
                r.origin.x = max(v.minX, min(r.minX, v.maxX - r.width))
                r.origin.y = max(v.minY, min(r.minY, v.maxY - r.height))
            }
        }
        w.setFrame(r, display: true)
    }

    fileprivate func attach(_ w: NSWindow) {
        guard window !== w else { return }
        window = w
        let bar = w.frame.height - w.contentLayoutRect.height
        if bar > 0, bar != titleBar { DispatchQueue.main.async { self.titleBar = bar } }
        dress()
        if on { DispatchQueue.main.async { self.place(near: w.frame) } }
    }

    private func dress() {
        guard let w = window else { return }
        w.isMovableByWindowBackground = on
        w.collectionBehavior = on ? [.fullScreenNone] : [.fullScreenPrimary]
        w.standardWindowButton(.zoomButton)?.isHidden = on
        showButtons(!on)
    }
    /// 小さい窓では、閉じるボタンなどはマウスをのせたときだけ出す
    func showButtons(_ show: Bool) {
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton] { window?.standardWindowButton(b)?.isHidden = !show }
    }
}

/// 自分がのっている窓を MiniMode に知らせる
struct WindowFinder: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if let w = window { MiniMode.shared.attach(w) } }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}
}

/// 小さい窓。店員の姿、本の題名、進みぐあい、止める・続ける、話しかける欄だけ
struct MiniScreen: View {
    @ObservedObject var cafe: Cafe
    @ObservedObject var voice: Voice
    @ObservedObject var reader: Reader
    let night: Bool
    @Binding var draft: String
    let canSend: Bool
    let send: () -> Void
    @FocusState private var typing: Bool
    private var paper: Paper { Paper(night: night) }
    /// 本を開いていないときは、いちばん新しい読みかけの本
    private var last: Bookmark? { reader.phase == .shut ? reader.marks.first : nil }

    var body: some View {
        HStack(spacing: 14) {
            portrait
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(mincho(14, bold: true)).foregroundStyle(paper.ink).lineLimit(1).help(title)
                        Text(note).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(paper.ink.opacity(0.6)).lineLimit(1).help(note)
                    }
                    Spacer(minLength: 0)
                    button("arrow.up.left.and.arrow.down.right", "もとの大きさにもどす", 10) { MiniMode.shared.expand() }
                }
                Spacer(minLength: 4)
                HStack(spacing: 10) {
                    playButton
                    bar
                }
                Spacer(minLength: 4)
                entry
            }
            .padding(.vertical, 11)
        }
        .padding(.trailing, 14)
        .background(paper.sheet)
        .onHover { MiniMode.shared.showButtons($0) }
        .onAppear { typing = true }
    }

    // MARK: 店員

    private var portrait: some View {
        ZStack {
            Plate { LinearGradient(colors: night ? [Color(red: 0.07, green: 0.09, blue: 0.16), Color(red: 0.20, green: 0.24, blue: 0.37)] : [Color(red: 0.95, green: 0.965, blue: 0.99), Color(red: 0.80, green: 0.86, blue: 0.94)], startPoint: .top, endPoint: .bottom) }
            SnowView(gusts: 0, night: night)
            Plate(breathing: true) {
                BaristaView(mouth: voice.mouth, mood: cafe.mood, book: reader.phase == .reading, night: night)
                    .frame(width: 100, height: 130).offset(y: 8)
            }
        }
        .frame(width: 108, height: MiniMode.height)
        .clipped()
    }

    // MARK: 本

    private var title: String {
        if let w = reader.work { return w.title }
        if let last { return last.work.title }
        return "ゆきまち喫茶"
    }
    private var note: String {
        // 声を消しているときは、返事を文字で出す
        if voice.muted, reader.phase != .reading, cafe.asked != nil, cafe.state != .thinking { return cafe.spoken }
        if reader.phase == .fetching { return "本を取ってきています…" }
        if let t = reader.trouble { return t }
        if reader.isOpen { return "\(reader.percent)%　残り約\(reader.minutesLeft)分" }
        if let last { return "\(last.percent)%まで読みました" }
        return "「ごん狐を読んで」と頼めます"
    }
    private var progress: Double { Double(reader.isOpen ? reader.percent : last?.percent ?? 0) / 100 }

    private var playButton: some View {
        let reading = reader.phase == .reading
        return Button {
            if reading { reader.hold() } else if reader.isOpen { reader.read() } else if let last { reader.open(last.work) }
        } label: {
            Image(systemName: reading ? "pause.fill" : "play.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(paper.sheet)
                .frame(width: 26, height: 26).background(paper.blue, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canPlay).opacity(canPlay ? 1 : 0.35)
        .help(reading ? "朗読を止める" : "続きを読む").accessibilityLabel(reading ? "朗読を止める" : "続きを読む")
    }
    private var canPlay: Bool { reader.isOpen ? cafe.state != .thinking : last != nil && cafe.state != .opening }

    private var bar: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(paper.well)
                Capsule().fill(paper.blue).frame(width: progress > 0 ? max(4, g.size.width * progress) : 0)
            }
        }
        .frame(height: 4)
        .accessibilityElement().accessibilityLabel("進みぐあい").accessibilityValue("\(Int(progress * 100))%")
    }

    // MARK: 話しかける

    private var entry: some View {
        HStack(spacing: 4) {
            TextField("", text: $draft, prompt: Text(hint).foregroundStyle(cafe.trouble == nil ? paper.ink.opacity(0.5) : paper.orange))
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(paper.ink)
                .focused($typing).onSubmit { send(); typing = true }
            button("arrow.up", "話しかける", 11) { send(); typing = true }.disabled(!canSend).opacity(canSend ? 1 : 0.3)
        }
        .padding(.leading, 11).padding(.trailing, 3).frame(height: 27)
        .background(paper.well.opacity(0.75), in: Capsule())
        .overlay(Capsule().stroke(paper.edge, lineWidth: 1))
    }
    private var hint: String {
        switch cafe.state {
        case .opening: "開店の準備をしています…"
        case .closed: "いまは話せません"
        case .thinking: "……"
        default: cafe.trouble ?? "話しかける"
        }
    }

    private func button(_ name: String, _ help: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: size, weight: .semibold)).frame(width: 24, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(paper.ink.opacity(0.75)).help(help).accessibilityLabel(help)
    }
}
