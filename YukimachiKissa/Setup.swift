import SwiftUI

/// 開店の準備。会話と声に必要なものがそろっているか調べて、足りないものを入れる手伝いをする。
@MainActor
final class Setup: ObservableObject {
    enum Brain: Equatable { case missing, asleep, ready }                    // Ollama：入っていない・起きていない・使える
    enum Model: Equatable { case waiting, missing, unplugged(String), loading, ready }   // Gemma

    @Published var show = false
    @Published private(set) var brain = Brain.missing
    @Published private(set) var model = Model.waiting
    @Published private(set) var hasVoice = false
    @Published private(set) var got: Int64 = 0
    @Published private(set) var size = Setup.expected
    @Published private(set) var note = ""
    @Published var trouble: String?

    static let host = URL(string: "http://127.0.0.1:11434")!
    static let name = "gemma4:e4b"
    /// Gemma のだいたいの大きさ（バイト）
    static let expected: Int64 = 9_500_000_000
    static let ollamaPage = URL(string: "https://ollama.com/download/mac")!
    static let voicePage = URL(string: "https://aivis-project.com/speech/")!

    private var pulling: Task<Void, Never>?
    var canTalk: Bool { brain == .ready && model == .ready }
    /// この Mac のメモリ（GB）
    let memory = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())

    static var ollamaApp: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama")
            ?? [URL(fileURLWithPath: "/Applications/Ollama.app")].first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// いまの様子を調べなおす
    func check() async {
        hasVoice = Voice.installed
        brain = await Local.alive(Self.host.appending(path: "api/version")) ? .ready : Self.ollamaApp == nil ? .missing : .asleep
        guard model != .loading else { return }
        guard brain == .ready else { model = .waiting; return }
        struct Tags: Decodable { struct M: Decodable { let name: String }; let models: [M]? }
        guard let (data, _) = try? await URLSession.shared.data(from: Self.host.appending(path: "api/tags")),
              let tags = try? JSONDecoder().decode(Tags.self, from: data) else { model = .waiting; return }
        guard model != .loading else { return }
        model = (tags.models ?? []).contains { $0.name == Self.name } ? .ready : Self.unpluggedDisk.map { .unplugged($0) } ?? .missing
    }

    /// モデルの置き場所が外付けディスクで、いまつながっていないなら、そのディスクの名前
    private static var unpluggedDisk: String? {
        let place = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ollama/models").path
        guard let to = try? FileManager.default.destinationOfSymbolicLink(atPath: place), !FileManager.default.fileExists(atPath: place) else { return nil }
        let parts = to.split(separator: "/")
        return parts.count > 1 && parts[0] == "Volumes" ? String(parts[1]) : to
    }

    /// モデルを置くディスクの空き（GB）
    var freeSpace: Int? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let place = home.appending(path: ".ollama/models")
        let at = FileManager.default.fileExists(atPath: place.path) ? place.resolvingSymlinksInPath() : home
        return (try? at.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
            .flatMap { $0 > 0 ? Int($0 / 1_000_000_000) : nil }
    }

    func openOllama() {
        guard let app = Self.ollamaApp else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    // MARK: Gemma のダウンロード

    func download() {
        guard model != .loading else { return }
        trouble = nil
        got = 0
        size = Self.expected
        note = "ダウンロードを始めています…"
        model = .loading
        pulling = Task {
            do {
                try await pull()
                model = .ready
            } catch {
                model = .missing
                if !Task.isCancelled { trouble = Self.explain(error) }
            }
            pulling = nil
        }
    }
    /// 止めても、つづきからダウンロードできる
    func pause() { pulling?.cancel() }

    private func pull() async throws {
        struct Step: Decodable { let status: String?; let digest: String?; let total: Int64?; let completed: Int64?; let error: String? }
        var r = URLRequest(url: Self.host.appending(path: "api/pull"), timeoutInterval: 600)
        r.httpMethod = "POST"
        r.httpBody = try JSONSerialization.data(withJSONObject: ["model": Self.name, "stream": true])
        let (bytes, _) = try await URLSession.shared.bytes(for: r)
        var parts: [String: (total: Int64, done: Int64)] = [:], drawn = Date.distantPast
        var began: (at: Date, got: Int64)?
        for try await row in bytes.lines {
            guard let s = try? JSONDecoder().decode(Step.self, from: Data(row.utf8)) else { continue }
            if let e = s.error { throw Trouble(e) }
            if let d = s.digest, let t = s.total {
                parts[d] = (t, s.completed ?? parts[d]?.done ?? 0)
                guard Date.now.timeIntervalSince(drawn) > 0.4 else { continue }     // 画面の更新はゆっくりでいい
                drawn = .now
                got = parts.values.reduce(0) { $0 + $1.done }
                size = max(Self.expected, parts.values.reduce(0) { $0 + $1.total })
                if began == nil { began = (.now, got) }
                let time = Date.now.timeIntervalSince(began!.at), speed = Double(got - began!.got) / max(1, time)
                note = time > 5 && speed > 1000 ? "残り\(Self.span(Double(size - got) / speed))" : "残り時間を計算しています…"
            } else if s.status == "success" {
                got = size
                return
            } else if s.status?.hasPrefix("verifying") == true { note = "こわれていないか確かめています…" }
        }
        try Task.checkCancellation()
        throw Trouble("ダウンロードが途中で終わりました")
    }
    private static func span(_ s: Double) -> String { s < 90 ? "1分くらい" : s < 5400 ? "\(Int((s / 60).rounded()))分くらい" : "\(Int((s / 3600).rounded()))時間くらい" }

    private static func explain(_ e: Error) -> String {
        let t = e.localizedDescription
        if t.contains("newer version") { return "Ollama が古いようです。新しいものに入れかえてから、もう一度ためしてください。" }
        if t.contains("no space") { return "ディスクの空きが足りません。" }
        if t.contains("no such host") || t.contains("dial tcp") { return "インターネットにつながっていないようです。つながったら、つづきからダウンロードできます。" }
        return "ダウンロードできませんでした（\(t)）。もう一度押すと、つづきから始まります。"
    }
}

struct SetupView: View {
    @ObservedObject var setup: Setup
    let start: () -> Void       // 開店する
    let later: () -> Void
    @Environment(\.night) private var night
    private var paper: Paper { Paper(night: night) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            VStack(alignment: .leading, spacing: 0) {
                Text("開店の準備").font(mincho(19, bold: true)).tracking(2)
                Text("店員さんと話すには、あといくつか必要なものがあります。どれもこの Mac の中だけで動き、会話が外に送られることはありません。")
                    .font(.system(size: 12)).lineSpacing(4).opacity(0.7).fixedSize(horizontal: false, vertical: true).padding(.top, 8).padding(.bottom, 14)
                row(1, "Ollama", brainText, done: setup.brain == .ready) {
                    switch setup.brain {
                    case .missing: Link(destination: Setup.ollamaPage) { label("ページを開く", strong: true) }
                    case .asleep: Button { setup.openOllama() } label: { label("起動する", strong: true) }
                    case .ready: EmptyView()
                    }
                }
                line
                row(2, "Gemma 4", modelText, done: setup.model == .ready) {
                    switch setup.model {
                    case .missing: Button { setup.download() } label: { label("ダウンロード", strong: true) }
                    case .loading: Button { setup.pause() } label: { label("止める") }
                    default: EmptyView()
                    }
                }
                if setup.model == .loading { progress }
                if let t = setup.trouble { Text(t).font(.system(size: 12)).foregroundStyle(paper.orange).fixedSize(horizontal: false, vertical: true).padding(.leading, 40).padding(.bottom, 12) }
                line
                row(3, "AivisSpeech", setup.hasVoice ? "自然な声で話します" : "店員さんの声。なくても、Mac に入っている声で話します", done: setup.hasVoice, optional: true) {
                    if !setup.hasVoice { Link(destination: Setup.voicePage) { label("ページを開く") } }
                }
                if setup.memory < 16 {
                    Text("この Mac のメモリは \(setup.memory)GB です。会話には 16GB くらい必要なので、とても遅くなったり、動かなかったりするかもしれません。")
                        .font(.system(size: 12)).foregroundStyle(paper.orange).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                }
                HStack(spacing: 10) {
                    if !setup.canTalk { Text("準備が終わるまでは、本棚の朗読だけ楽しめます").font(.system(size: 11)).opacity(0.6) }
                    Spacer()
                    if !setup.canTalk { Button(action: later) { label("あとで") }.keyboardShortcut(.cancelAction) }
                    else { Button(action: start) { label("開店する", strong: true) }.keyboardShortcut(.defaultAction) }
                }
                .padding(.top, 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(paper.ink)
            .padding(26).frame(maxWidth: 580)
            .background(paper.sheet, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(paper.edge, lineWidth: 1))
            .padding(30)
        }
        // 入れおわったら、自分で気づく
        .task { while !Task.isCancelled { await setup.check(); try? await Task.sleep(for: .seconds(2)) } }
    }

    private var line: some View { Rectangle().fill(paper.edge).frame(height: 1) }
    private var brainText: String {
        switch setup.brain {
        case .missing: "会話を動かす土台のアプリ。ダウンロードして「アプリケーション」に入れ、一度開いてください"
        case .asleep: "入っています。起動してください"
        case .ready: "動いています"
        }
    }
    private var modelText: String {
        switch setup.model {
        case .waiting: "店員さんの頭（約9.5GB）。先に Ollama を用意してください"
        case .missing:
            if let f = setup.freeSpace, f < 11 { "店員さんの頭（約9.5GB）。ディスクの空きが \(f)GB しかないので、先に空けてください" } else { "店員さんの頭（約9.5GB）。回線によっては時間がかかります" }
        case .unplugged(let disk): "「\(disk)」に入っているようです。ディスクをつないで、Ollama を開きなおしてください"
        case .loading: "ダウンロード中。終わるまで、アプリは開いたままにしてください"
        case .ready: "入っています"
        }
    }
    private var progress: some View {
        let part = min(1, Double(setup.got) / Double(max(1, setup.size)))
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                Capsule().fill(paper.well).overlay(alignment: .leading) { Capsule().fill(paper.blue).frame(width: max(6, g.size.width * part)) }
            }
            .frame(height: 6)
            HStack {
                Text(String(format: "%.1f / %.1f GB", Double(setup.got) / 1e9, Double(setup.size) / 1e9)).monospacedDigit()
                Spacer()
                Text(setup.note)
            }
            .font(.system(size: 11)).opacity(0.7)
        }
        .padding(.leading, 40).padding(.bottom, 14)
        .accessibilityElement(children: .ignore).accessibilityLabel("ダウンロード").accessibilityValue("\(Int(part * 100))パーセント")
    }

    private func row(_ n: Int, _ name: String, _ text: String, done: Bool, optional: Bool = false, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(done ? paper.blue : paper.well).frame(width: 26, height: 26)
                if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(paper.sheet) }
                else { Text("\(n)").font(.system(size: 12, weight: .semibold)).opacity(0.7) }
            }
            .accessibilityLabel(done ? "準備できています" : "まだです")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(name).font(.system(size: 14, weight: .semibold))
                    if optional { Text("なくても大丈夫").font(.system(size: 10)).padding(.horizontal, 7).padding(.vertical, 2).background(paper.well, in: Capsule()) }
                }
                Text(text).font(.system(size: 12)).lineSpacing(3).opacity(0.7).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            action()
        }
        .padding(.vertical, 13)
    }
    private func label(_ s: String, strong: Bool = false) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(strong ? paper.sheet : paper.ink)
            .padding(.horizontal, 15).frame(height: 30).background(strong ? paper.blue : paper.well, in: Capsule()).contentShape(Capsule()).fixedSize()
    }
}
