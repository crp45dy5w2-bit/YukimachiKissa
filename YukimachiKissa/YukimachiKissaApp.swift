import SwiftUI

@main
struct YukimachiKissaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @ObservedObject private var mini = MiniMode.shared

    var body: some Scene {
        Window("Yukimachi Kissa", id: "main") {
            CafeScreen(cafe: appDelegate.cafe, voice: appDelegate.cafe.voice, reader: appDelegate.cafe.reader, setup: appDelegate.cafe.setup)
                .frame(minWidth: mini.on ? 360 : 820, maxWidth: mini.on ? 640 : .infinity, minHeight: mini.on ? MiniMode.height - mini.titleBar : 600, maxHeight: mini.on ? MiniMode.height - mini.titleBar : .infinity)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 720)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(before: .windowArrangement) {
                Button(mini.on ? "もとの大きさにもどす" : "小さい窓にする") { mini.toggle() }.keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let cafe = Cafe()
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidBecomeActive(_ notification: Notification) { cafe.warm() }
    func applicationWillTerminate(_ notification: Notification) { MiniMode.shared.remember(); cafe.voice.shutdown() }
}

func mincho(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: size) }

/// 画面の部品の色。ゆきまちシリーズの昼と夜にそろえる（昼は雪の白と青みの灰色、夜は紺と淡い青）
struct Paper {
    let night: Bool
    private func pick(_ n: (Double, Double, Double), _ d: (Double, Double, Double)) -> Color {
        let c = night ? n : d
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    var sheet: Color { pick((0.105, 0.125, 0.195), (1, 1, 1)) }
    var ink: Color { pick((0.90, 0.92, 0.96), (0.24, 0.26, 0.31)) }
    var edge: Color { night ? .white.opacity(0.13) : Color(red: 0.40, green: 0.50, blue: 0.66).opacity(0.28) }
    var well: Color { pick((0.17, 0.20, 0.29), (0.925, 0.94, 0.965)) }
    // 店員と客の名前。モニターの輪と同じ、青と橙
    var blue: Color { pick((0.70, 0.80, 0.97), (0.36, 0.47, 0.66)) }
    var orange: Color { pick((0.99, 0.74, 0.46), (0.78, 0.43, 0.18)) }
    /// 画面の下を溶けこませる空の色
    var floor: Color { pick((0.05, 0.07, 0.13), (0.87, 0.905, 0.97)) }
}

struct CafeScreen: View {
    @ObservedObject var cafe: Cafe
    @ObservedObject var voice: Voice
    @ObservedObject var reader: Reader
    @ObservedObject var setup: Setup
    @ObservedObject private var mini = MiniMode.shared
    @AppStorage("night") private var night = true
    @State private var draft = ""
    @State private var showLog = false
    @State private var showShelf = false
    @FocusState private var typing: Bool
    private var paper: Paper { Paper(night: night) }

    var body: some View {
        Group {
            if mini.on { MiniScreen(cafe: cafe, voice: voice, reader: reader, night: night, draft: $draft, canSend: canSend, send: send) } else { full }
        }
        .background(WindowFinder())
        .ignoresSafeArea()
        .environment(\.night, night)
        .preferredColorScheme(night ? .dark : .light)
        .onAppear { cafe.open() }
        .onChange(of: draft) { reader.guestTyping = !draft.isEmpty; if !draft.isEmpty { cafe.warm() } }
        // 準備の案内は、大きい窓で出す
        .onChange(of: setup.show) { if setup.show { mini.expand() } }
    }

    private var full: some View {
        GeometryReader { geo in
            ZStack {
                CafeScene(mouth: voice.mouth, mood: cafe.mood, book: reader.phase == .reading, night: night)
                // 下のほうは、空の色に溶けこませる
                LinearGradient(colors: [paper.floor.opacity(0), paper.floor.opacity(night ? 0.80 : 0.92)], startPoint: UnitPoint(x: 0.5, y: 0.62), endPoint: UnitPoint(x: 0.5, y: 0.92)).allowsHitTesting(false)
                VStack(spacing: 10) {
                    topBar
                    Spacer()
                    dialog.frame(maxWidth: 820).frame(height: min(170, geo.size.height * 0.205))
                    entry.frame(maxWidth: 820)
                }
                .padding(.horizontal, 22).padding(.top, 34).padding(.bottom, 18)
                if showLog { log }
                if showShelf { ShelfView(reader: reader, catalog: reader.catalog) { showShelf = false; typing = true } }
                if setup.show { SetupView(setup: setup, start: { cafe.setupDone(); typing = true }, later: { setup.show = false }) }
            }
        }
        .onAppear { typing = true }
    }

    // MARK: 上のボタン

    private var topBar: some View {
        HStack(spacing: 8) {
            Spacer()
            round("books.vertical", "本棚（朗読してもらう）") { showShelf = true }.disabled(cafe.state == .opening)
            round("text.bubble", "これまでの話") { showLog.toggle() }
            Menu {
                Picker("声", selection: $voice.chosen) { ForEach(voice.choices) { Text($0.name).tag($0.id) } }.pickerStyle(.inline)
                if voice.choices.isEmpty {
                    Text(Voice.installed ? "AivisSpeech を準備中（いまは Mac の声）" : "いまは Mac の声で話しています")
                    if !Voice.installed { Button("もっと自然な声を入れる…") { setup.show = true } }
                }
            } label: { icon("person.wave.2") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("声をえらぶ")
                .onChange(of: voice.chosen) { if !reader.voiceChanged() { voice.hush(); voice.say("はい。この声でお話しします。") } }
            round(voice.muted ? "speaker.slash" : "speaker.wave.2", voice.muted ? "声を出す" : "声を消す") {
                if !voice.muted, reader.phase == .reading { reader.hold() }
                voice.muted.toggle()
            }
            round("arrow.counterclockwise", "話を最初から") { cafe.startOver() }.disabled(cafe.busy)
            round(night ? "moon.stars" : "sun.max", night ? "昼にする" : "夜にする") { night.toggle() }
            round("arrow.down.right.and.arrow.up.left", "小さい窓にする（⇧⌘M）") { showLog = false; showShelf = false; mini.shrink() }
        }
    }
    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(paper.ink.opacity(0.9))
            .frame(width: 32, height: 32).background(paper.sheet.opacity(0.92), in: Circle()).overlay(Circle().stroke(paper.edge, lineWidth: 1)).contentShape(Circle())
    }
    private func round(_ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(name) }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    // MARK: 会話

    private var dialog: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("店員").font(.system(size: 13, weight: .semibold)).foregroundStyle(paper.blue)
                if let w = reader.work {
                    Text("『\(w.title)』 \(w.author.replacingOccurrences(of: " ", with: ""))").font(.system(size: 12)).lineLimit(1).foregroundStyle(paper.ink.opacity(0.65))
                } else if let asked = cafe.asked { Text("「\(asked)」").font(.system(size: 12)).lineLimit(1).foregroundStyle(paper.ink.opacity(0.6)) }
                Spacer()
                if reader.phase == .fetching { ProgressView().controlSize(.mini) }
                if reader.isOpen { bookButtons }
            }
            .frame(height: 20)
            ScrollViewReader { proxy in
                ScrollView {
                    words
                        .font(mincho(17)).lineSpacing(9).foregroundStyle(paper.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: cafe.spoken) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: reader.index) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 15)
        .background(paper.sheet.opacity(0.97), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(paper.edge, lineWidth: 1))
    }

    /// 店員の言葉。朗読中は本文を出し、いま読んでいる文だけを明るくする
    private var words: Text {
        guard reader.isOpen, reader.showing, reader.phrases.indices.contains(reader.index) else {
            return Text(cafe.state == .thinking ? (cafe.waking ? "……すみません。少し、待ってください。" : "……") : cafe.spoken)
        }
        let i = reader.index, all = reader.phrases
        var before = ""
        // 同じ段落の、ひとつ前の文も薄く残す
        if i > 0, all[i - 1].end == .sentence { before = all[i - 1].shown.trimmingCharacters(in: .whitespaces) }
        return Text(before).foregroundStyle(paper.ink.opacity(0.45)) + Text(before.isEmpty ? all[i].shown.trimmingCharacters(in: .whitespaces) : all[i].shown)
    }

    private var bookButtons: some View {
        HStack(spacing: 4) {
            Text("\(reader.percent)%　残り約\(reader.minutesLeft)分").font(.system(size: 11)).monospacedDigit().foregroundStyle(paper.ink.opacity(0.6)).padding(.trailing, 6)
            small("gobackward", "少しもどる") { reader.back() }
            if reader.phase == .reading { small("pause.fill", "朗読を止める") { reader.hold() } }
            else { small("play.fill", "続きを読む") { reader.read() }.disabled(cafe.state == .thinking) }
            small("bookmark.fill", "しおりをはさんで、本を閉じる") { reader.close() }
        }
    }
    private func small(_ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(paper.ink.opacity(0.85)).help(help).accessibilityLabel(help)
    }

    private var entry: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TextField("", text: $draft, prompt: Text(hint).foregroundStyle(paper.ink.opacity(0.5)))
                    .textFieldStyle(.plain).font(.system(size: 15)).foregroundStyle(paper.ink)
                    .focused($typing).onSubmit(send)
                if reader.phase != .reading, cafe.busy || voice.speaking {
                    Button { cafe.stop() } label: { Image(systemName: "stop.fill").frame(width: 30, height: 28).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("話を止める").accessibilityLabel("話を止める")
                }
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).frame(width: 30, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).disabled(!canSend).opacity(canSend ? 1 : 0.3).help("話しかける（Return）").accessibilityLabel("話しかける")
            }
            .foregroundStyle(paper.ink)
            .padding(.leading, 18).padding(.trailing, 9).frame(height: 44)
            .background(paper.sheet.opacity(0.97), in: Capsule())
            .overlay(Capsule().stroke(paper.edge, lineWidth: 1))
            if let t = cafe.trouble ?? reader.trouble {
                HStack {
                    Text(t).foregroundStyle(paper.orange)
                    if cafe.state == .closed { Button(setup.canTalk ? "もう一度つなぐ" : "準備をする") { if setup.canTalk { cafe.reopen() } else { setup.show = true } }.buttonStyle(.link) }
                }
                .font(.system(size: 12)).padding(.horizontal, 18)
            }
        }
    }
    private var hint: String {
        switch cafe.state {
        case .opening: "開店の準備をしています…"
        case .closed: "いまは話せません"
        case _ where reader.phase == .reading: "話しかけると、本を置いて聞いてくれます"
        default: "話しかける"
        }
    }
    private var canSend: Bool { cafe.state == .ready && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func send() {
        guard canSend else { return }
        cafe.say(draft)
        draft = ""
        typing = true
    }

    // MARK: これまでの話

    private var log: some View {
        ZStack {
            Color.black.opacity(0.35).onTapGesture { showLog = false }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("これまでの話").font(mincho(18, bold: true)).tracking(2)
                    Spacer()
                    round("xmark", "閉じる") { showLog = false }.keyboardShortcut(.cancelAction)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(cafe.lines) { l in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(l.fromGuest ? "あなた" : "店員").font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(l.fromGuest ? paper.orange : paper.blue)
                                Text(l.text).font(mincho(15)).lineSpacing(7).textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .defaultScrollAnchor(.bottom)
            }
            .foregroundStyle(paper.ink)
            .padding(24).frame(maxWidth: 640, maxHeight: 520)
            .background(paper.sheet, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(paper.edge, lineWidth: 1))
            .padding(30)
        }
    }
}
