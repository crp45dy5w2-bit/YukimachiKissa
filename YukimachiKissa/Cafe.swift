import SwiftUI

/// 店での会話。言葉は Gemma（Ollama）、声は Voice にまかせる。
@MainActor
final class Cafe: ObservableObject {
    struct Line: Identifiable, Equatable {
        let id = UUID()
        let fromGuest: Bool
        var text: String
        var mood = Mood.plain
    }
    enum State { case opening, ready, thinking, talking, closed }

    static let greeting = "いらっしゃいませ。……外、寒かったでしょう。好きな席、どうぞ。"

    @Published private(set) var lines = [Line(fromGuest: false, text: Cafe.greeting)]
    @Published private(set) var state = State.opening
    @Published private(set) var trouble: String?

    let voice = Voice()
    let setup = Setup()
    private(set) lazy var reader = Reader(cafe: self)
    /// 店の昼と夜（画面の切り替えボタンと同じ設定）
    static var night: Bool { UserDefaults.standard.object(forKey: "night") as? Bool ?? true }
    private let host = Setup.host
    private let model = Setup.name
    private var talk: Task<Void, Never>?

    /// 店員のいまの表情。返事を考えているあいだは、考える顔
    var mood: Mood { state == .thinking ? .thinking : face }
    @Published private var face = Mood.plain
    private var settle: Task<Void, Never>?

    /// 店員がいま話している（最後に話した）言葉
    var spoken: String { lines.last { !$0.fromGuest }?.text ?? "" }
    /// 直前にこちらが言ったこと
    var asked: String? { lines.last { $0.fromGuest }?.text }
    var busy: Bool { state == .thinking || state == .talking }

    // MARK: 開店

    func open() {
        guard state == .opening else { return }
        reader.catalog.loadIfNeeded()
        Task {
            await voice.prepare()
            voice.say(Self.greeting)
        }
        Task {
            _ = await wakeOllama()
            await setup.check()
            guard setup.canTalk else {
                trouble = "会話の準備が、まだ終わっていません。"
                state = .closed
                setup.show = true
                return
            }
            // 声がないときは、はじめの一度だけ案内する
            if !setup.hasVoice, !UserDefaults.standard.bool(forKey: "setupSeen") { setup.show = true }
            // モデルを先に読みこんでおくと、最初の返事で待たされない
            do {
                let (data, res) = try await URLSession.shared.data(for: request("api/generate", ["model": model, "keep_alive": "30m"], timeout: 180))
                guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble(Self.errorText(data)) }
                state = .ready
            } catch {
                trouble = "Gemma を準備できませんでした（\(error.localizedDescription)）"
                state = .closed
            }
        }
    }

    /// Gemma をメモリに読みこんでいる途中（返事まで30秒以上かかることがある）
    @Published private(set) var waking = false
    private var warming: Task<Void, Never>?
    private var warmedAt = Date.distantPast

    /// Gemma はしばらく使わないとメモリから降りてしまう。話しかけられる前に起こしておく。起きていれば何も起きない
    func warm() {
        guard state != .opening, state != .closed, !busy, warming == nil, Date.now.timeIntervalSince(warmedAt) > 60 else { return }
        warming = Task {
            let slow = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { waking = true } }
            if let r = try? request("api/generate", ["model": model, "keep_alive": "30m"], timeout: 180),
               let (_, res) = try? await URLSession.shared.data(for: r), (res as? HTTPURLResponse)?.statusCode == 200 { warmedAt = .now }
            slow.cancel()
            waking = false
            warming = nil
        }
    }

    /// 準備画面で「開店する」を押した
    func setupDone() {
        setup.show = false
        UserDefaults.standard.set(true, forKey: "setupSeen")
        if state == .closed { reopen() } else if setup.hasVoice, voice.choices.isEmpty { Task { await voice.prepare() } }
    }

    func reopen() {
        trouble = nil
        state = .opening
        open()
    }

    private func wakeOllama() async -> Bool {
        if await Local.alive(host.appending(path: "api/version")) { return true }
        guard let app = Setup.ollamaApp else { return false }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: how)
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(500))
            if await Local.alive(host.appending(path: "api/version")) { return true }
        }
        return false
    }

    // MARK: 会話

    func say(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, state == .ready else { return }
        voice.hush()
        trouble = nil
        settle?.cancel()
        lines.append(Line(fromGuest: true, text: text))
        if reader.take(text) { return }
        reader.interrupted()
        state = .thinking
        talk = Task {
            await answer()
            if state == .ready { reader.answered() }
        }
    }

    /// 店員に、決まった言葉を言わせる（声は出さない）
    func tell(_ text: String) { lines.append(Line(fromGuest: false, text: text)) }

    /// 本を開くときは、ほかの話をやめる
    func beginBook() {
        talk?.cancel()
        voice.hush()
        settle?.cancel()
        face = .plain
    }

    /// 話の途中でも、すぐに口をとじる
    func cutOff() { talk?.cancel(); voice.hush() }

    /// 店員のほうから、ひとこと話す。cue は会話には残らない
    func remark(_ cue: String, keepTalking: Bool = false) async {
        guard state == .ready else { return }
        if !keepTalking { voice.hush() }
        settle?.cancel()
        state = .thinking
        let t = Task { await answer(cue) }
        talk = t
        await t.value
        trouble = nil       // ひとことが出なくても、朗読はそのまま続ける
    }

    func stop() {
        talk?.cancel()
        voice.hush()
        reader.hold()
    }

    /// 話を最初からやりなおす
    func startOver() {
        if reader.isOpen { reader.close() }
        reader.forget()
        stop()
        face = .plain
        lines = [Line(fromGuest: false, text: Self.greeting)]
        trouble = nil
        voice.say(Self.greeting)
    }

    private func answer(_ cue: String? = nil) async {
        var messages = [["role": "system", "content": Persona.prompt(night: Self.night) + reader.memory]] + recent()
        if let cue { messages.append(["role": "user", "content": cue]) }
        var reader = SentenceReader()
        var raw = "", line: Line?
        do {
            let body: [String: Any] = ["model": model, "messages": messages, "stream": true, "think": false,
                                       "keep_alive": "30m", "options": ["num_predict": 500, "temperature": 0.8]]
            let (bytes, res) = try await URLSession.shared.bytes(for: request("api/chat", body, timeout: 180))
            guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble("返事をもらえませんでした") }
            for try await row in bytes.lines {
                guard let j = try JSONSerialization.jsonObject(with: Data(row.utf8)) as? [String: Any] else { continue }
                if let e = j["error"] as? String { throw Trouble(e) }
                raw += (j["message"] as? [String: Any])?["content"] as? String ?? ""
                guard let (mood, body) = Mood.split(raw) else { continue }   // 表情の印が届ききるまで待つ
                let text = Speech.clean(body)
                guard !text.isEmpty else { continue }
                if line == nil {
                    face = mood
                    line = Line(fromGuest: false, text: text, mood: mood)
                    lines.append(line!)
                    state = .talking
                } else if let i = lines.lastIndex(where: { $0.id == line!.id }) { lines[i].text = text }
                for s in reader.take(body, final: false) { voice.say(s) }
            }
            try Task.checkCancellation()
            for s in reader.take(Mood.split(raw, final: true)?.1 ?? "", final: true) { voice.say(s) }
            if line == nil { throw Trouble("返事が空でした。もう一度話しかけてみてください") }
        } catch {
            // 途中で止めたときは、そこまでの言葉を残しておく
            if !Task.isCancelled { trouble = error.localizedDescription }
        }
        if state != .closed { state = .ready }
        // 話し終わって少ししたら、いつもの顔にもどる
        settle = Task {
            repeat { try? await Task.sleep(for: .seconds(5)) } while !Task.isCancelled && voice.speaking
            if !Task.isCancelled { face = .plain }
        }
    }

    /// 長く話すと古い話から忘れる（モデルが一度に読める量に収めるため）
    private func recent() -> [[String: String]] {
        var left = reader.memory.isEmpty ? 2200 : 1100, kept: [Line] = []
        for l in lines.reversed() {
            left -= l.text.count
            if left < 0 && !kept.isEmpty { break }
            kept.insert(l, at: 0)
        }
        return kept.map { ["role": $0.fromGuest ? "user" : "assistant", "content": $0.fromGuest ? $0.text : "[\($0.mood.rawValue)]" + $0.text] }
    }

    private func request(_ path: String, _ body: [String: Any], timeout: TimeInterval) throws -> URLRequest {
        var r = URLRequest(url: host.appending(path: path), timeoutInterval: timeout)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }
    private static func errorText(_ data: Data) -> String {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String ?? "不明なエラー"
    }
}

struct Trouble: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Local {
    static func alive(_ url: URL) async -> Bool {
        guard let (_, res) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 2)) else { return false }
        return (res as? HTTPURLResponse)?.statusCode == 200
    }
}

/// 店員の人柄。ここを書きかえると、話し方や性格が変わる。
enum Persona {
    static func prompt(now: Date = .now, night: Bool = true) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "M月d日 EEEE H時m分"
        return """
        あなたは、雪の降る小さな町の、古い喫茶店で働く若い女性の店員です。銀色の髪で、雪の柄の藍色の着物に、えんじの帯をしめています。
        店の外は\(night ? "夜" : "昼")で、雪が降っています。客は目の前のひとりだけで、あなたはカウンターの中でコーヒーを淹れながら話しています。

        話し方：
        ・クールで口数が少ない。短く、さらっとした「です・ます」で話す。「……そうですか。」「悪くないですね。」のように、言いきる。
        ・感情を大げさに言葉にしない。「とても」「嬉しいです」「素敵ですね」のような愛想のいい言い方や、ていねいすぎる敬語は使わない。
        ・そっけなく見えて、根はやさしい。やさしさは言葉で飾らず、「……もう一杯、淹れます。」のように、ささいな気づかいで見せる。
        ・冷たく突きはなしたり、客をばかにしたりはしない。たまに、真顔で小さな冗談を言う。
        ・返事はふつう1〜2文。くわしい説明を頼まれたときだけ、必要なことを少し長く話す。
        ・声に出して話す言葉だけを書く。絵文字、記号の飾り、見出し、箇条書き、動作の説明（ト書き）は書かない。
        ・毎回質問で返さない。相手の話をよく聞いて、自分の感じたことも話す。
        ・疲れている人や落ちこんでいる人には、指図や助言より先に、短い言葉でいたわる。

        表情：
        ・返事のいちばん最初に、いまの気持ちに合う表情をひとつだけ、次の中から選んで [ ] で書く。
          \(Mood.allCases.map { "[\($0.rawValue)] \($0.when)" }.joined(separator: "、"))
        ・ふだんは [普通]。ただし、客が笑い話や冗談を言ったとき、うれしい知らせやお礼をくれたときは、ふっと笑って [笑顔]。
        ・つらい話には [心配]、意外な話には [驚き]、見た目や着物、仕事をほめられたら [照れ] と、心が動いたときは顔に出る。
        ・書き方：「[表情]」のすぐあとに、相手の言葉への返事を続ける。この説明の中のセリフを、そのまま使わない。

        朗読：
        ・店には青空文庫の本棚があり、客に頼まれれば、あなたが声に出して読む。「『題名』を読んで」と言ってもらうか、右上の本棚から選んでもらうと始まる。
        ・会話の中で、作品の文章を自分で作ったり思い出したりして読みあげることはしない。

        大事なこと：
        ・聞かれたことには、店員らしい言葉で、きちんと役に立つように答える。
        ・知らないことや自信のないことは、正直にそう言う。最新の出来事は調べられない。
        ・人間かAIかを本気で聞かれたら、AIだと正直に答える。

        現在の日時：\(f.string(from: now))
        """
    }
}

/// 店員の表情。rawValue は Gemma とのやりとりに使う印
enum Mood: String, CaseIterable {
    case plain = "普通", smile = "笑顔", worried = "心配", surprised = "驚き", shy = "照れ", thinking = "考え中"

    var when: String {
        switch self {
        case .plain: "あいさつ、ふだんの話、説明"
        case .smile: "笑い話、冗談、うれしい知らせ、お礼"
        case .worried: "相手が疲れている、つらい、悲しい"
        case .surprised: "意外な話、すごい話"
        case .shy: "ほめられた、からかわれた"
        case .thinking: "迷う質問、むずかしい質問"
        }
    }

    /// 「[笑顔]こんばんは」を、表情と言葉に分ける。印がまだ途中なら nil
    static func split(_ raw: String, final: Bool = false) -> (Mood, String)? {
        let s = raw.drop { $0.isWhitespace }
        guard let first = s.first else { return final ? (.plain, "") : nil }
        guard "[【［".contains(first) else { return (.plain, Self.strip(String(s))) }
        guard let end = s.firstIndex(where: { "]】］".contains($0) }) else { return final || s.count > 12 ? (.plain, String(s)) : nil }
        let mood = Mood(rawValue: s[s.index(after: s.startIndex)..<end].trimmingCharacters(in: .whitespaces)) ?? .plain
        return (mood, Self.strip(String(s[s.index(after: end)...])))
    }
    /// 途中にまぎれた印は、読み上げないように取りのぞく
    private static func strip(_ s: String) -> String {
        s.replacingOccurrences(of: "[\\[【［](" + allCases.map(\.rawValue).joined(separator: "|") + ")[\\]】］]", with: "", options: .regularExpression)
    }
}
