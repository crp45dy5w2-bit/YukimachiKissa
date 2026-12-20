import AVFoundation
import SwiftUI

/// 口の開き具合。変わるたびに画面全体を描きなおさないように、ここだけ分けておく。
@MainActor
final class Mouth: ObservableObject {
    @Published var open: CGFloat = 0
}

/// 読み上げ。AivisSpeech で話し、使えないときは Mac の声で話す。どちらもこのMacの中だけで動く。
@MainActor
final class Voice: ObservableObject {
    struct Choice: Identifiable, Hashable { let id: Int; let name: String }

    @Published private(set) var choices: [Choice] = []
    @Published private(set) var speaking = false
    @AppStorage("voice") var chosen = 888753763      // まお（おちつき）
    @AppStorage("muted") var muted = false { didSet { if muted { hush() } } }

    let mouth = Mouth()
    private let host = URL(string: "http://127.0.0.1:10101")!
    /// AivisSpeech が入っているか（別の方法で動かしていれば、それも使う）
    static var installed: Bool { FileManager.default.isExecutableFile(atPath: engine) }
    private static let engine = "/Applications/AivisSpeech.app/Contents/Resources/AivisSpeech-Engine/run"
    private var process: Process?

    private struct Item { let text: String; let sound: Task<Data?, Never>; let gap: Double; let began, ended: (() -> Void)? }
    private var queue: [Item] = []
    /// 話している途中か、これから話すことがある
    var busy: Bool { running != nil }
    private var last: Task<Data?, Never>?
    private var running: Task<Void, Never>?
    private var round = 0
    private var player: AVAudioPlayer?
    private let mac = MacVoice()

    // MARK: 準備と片づけ

    func prepare() async {
        if await !Local.alive(host.appending(path: "version")) {
            guard FileManager.default.isExecutableFile(atPath: Self.engine) else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: Self.engine)
            p.arguments = ["--host", "127.0.0.1", "--port", "10101", "--disable_sentry"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            process = p
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(500))
                if await Local.alive(host.appending(path: "version")) { break }
            }
            // 入れたばかりのときは、声のデータの用意に何分かかかる。そのあいだは Mac の声で話し、できたら切りかえる
            if await !Local.alive(host.appending(path: "version")) {
                Task {
                    while p.isRunning, process === p {
                        try? await Task.sleep(for: .seconds(3))
                        if await Local.alive(host.appending(path: "version")) { await loadVoices(); return }
                    }
                }
                return
            }
        }
        await loadVoices()
    }

    private func loadVoices() async {
        struct Speaker: Decodable { struct Style: Decodable { let name: String; let id: Int }; let name: String; let styles: [Style] }
        guard let (data, _) = try? await URLSession.shared.data(from: host.appending(path: "speakers")),
              let found = try? JSONDecoder().decode([Speaker].self, from: data) else { return }
        choices = found.flatMap { s in s.styles.map { Choice(id: $0.id, name: "\(s.name)（\($0.name)）") } }
        if !choices.contains(where: { $0.id == chosen }), let first = choices.first { chosen = first.id }
    }

    private var reviving: Task<Void, Never>?
    private func revive() async {
        if reviving == nil { reviving = Task { await prepare(); reviving = nil } }
        await reviving?.value
    }

    /// 自分で起動した音声エンジンだけを止める
    func shutdown() {
        hush()
        process?.terminate()
        process = nil
    }

    // MARK: 話す

    /// gap は話し終わったあとの間（秒）。began と ended は、この言葉を話しはじめたとき・話し終えたときに呼ばれる
    /// kanji には、ふりがなにする前の文を渡す。漢字のままでも同じ読みになるなら、抑揚の自然なそちらで読む
    func say(_ raw: String, kanji: String? = nil, gap: Double = 0, began: (() -> Void)? = nil, ended: (() -> Void)? = nil) {
        let text = Speech.clean(raw)
        guard !muted, text.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        let before = last, id = chosen, usable = !choices.isEmpty
        // 声は1文ずつ順番に作る。前の文を話しているあいだに次ができあがる
        let sound = Task { () -> Data? in
            _ = await before?.value
            guard usable, !Task.isCancelled else { return nil }
            if let made = try? await synthesize(text, kanji, id) { return made }
            // 音声エンジンが落ちていたら、立てなおしてもう一度だけ試す
            guard !Task.isCancelled, await !Local.alive(host.appending(path: "version")) else { return nil }
            await revive()
            return try? await synthesize(text, kanji, id)
        }
        last = sound
        queue.append(Item(text: text, sound: sound, gap: gap, began: began, ended: ended))
        if running == nil { let r = round; running = Task { await play(r) } }
    }

    func hush() {
        round += 1
        queue.forEach { $0.sound.cancel() }
        queue = []
        last?.cancel()
        last = nil
        running?.cancel()
        running = nil
        player?.stop()
        player = nil
        mac.stop()
        mouth.open = 0
        speaking = false
    }

    private func play(_ r: Int) async {
        while r == round, !queue.isEmpty {
            let item = queue.removeFirst()
            let data = await item.sound.value
            guard r == round else { return }
            speaking = true
            item.began?()
            guard r == round else { return }
            if let data, let p = try? AVAudioPlayer(data: data) {
                p.isMeteringEnabled = true
                player = p
                p.play()
                while r == round, p.isPlaying {
                    p.updateMeters()
                    let level = max(0, min(1, (CGFloat(p.averagePower(forChannel: 0)) + 38) / 26))
                    mouth.open = (mouth.open * 0.35 + level * 0.65)
                    try? await Task.sleep(for: .milliseconds(45))
                }
            } else {
                mac.start(item.text)
                while r == round, mac.speaking {
                    mouth.open = .random(in: 0.1...0.8)
                    try? await Task.sleep(for: .milliseconds(90))
                }
            }
            guard r == round else { return }
            mouth.open = 0
            if item.gap > 0 { try? await Task.sleep(for: .seconds(item.gap)) }
            guard r == round else { return }
            item.ended?()
            guard r == round else { return }
        }
        speaking = false
        running = nil
    }

    private func synthesize(_ text: String, _ kanji: String?, _ id: Int) async throws -> Data {
        var query = try await plan(text, id)
        if let kanji, kanji != text, let other = try? await plan(kanji, id), let a = Speech.reading(query), a == Speech.reading(other) { query = other }
        var make = URLRequest(url: host.appending(path: "synthesis").appending(queryItems: [.init(name: "speaker", value: "\(id)")]), timeoutInterval: 60)
        make.httpMethod = "POST"
        make.setValue("application/json", forHTTPHeaderField: "Content-Type")
        make.httpBody = query
        return try await Self.ok(make)
    }
    /// 読みと抑揚を決めてもらう
    private func plan(_ text: String, _ id: Int) async throws -> Data {
        var url = URLComponents(url: host.appending(path: "audio_query"), resolvingAgainstBaseURL: false)!
        url.queryItems = [.init(name: "speaker", value: "\(id)"), .init(name: "text", value: text)]
        var ask = URLRequest(url: url.url!, timeoutInterval: 20)
        ask.httpMethod = "POST"
        return try await Self.ok(ask)
    }
    private static func ok(_ r: URLRequest) async throws -> Data {
        let (data, res) = try await URLSession.shared.data(for: r)
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble("声を作れませんでした") }
        return data
    }
}

/// Mac に入っている声（AivisSpeech がないときの代わり）
@MainActor
final class MacVoice {
    private let synth = AVSpeechSynthesizer()
    private var began = Date.distantPast
    /// 話しはじめるまでに一瞬間があるので、始めた直後も話している扱いにする
    var speaking: Bool { synth.isSpeaking || Date.now.timeIntervalSince(began) < 0.4 }
    func start(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "ja-JP")
        began = .now
        synth.speak(u)
    }
    func stop() { began = .distantPast; synth.stopSpeaking(at: .immediate) }
}

enum Speech {
    /// 読みだけを取り出す（「オオ」と「オー」のような書き方の違いはそろえる）
    static func reading(_ query: Data) -> String? {
        struct Q: Decodable { struct Phrase: Decodable { struct Mora: Decodable { let text: String }; let moras: [Mora] }; let accent_phrases: [Phrase] }
        guard let q = try? JSONDecoder().decode(Q.self, from: query) else { return nil }
        let same: [Character: Character] = ["ハ": "ワ", "ヘ": "エ", "ヲ": "オ", "ヅ": "ズ", "ヂ": "ジ"]
        var out = ""
        for c in q.accent_phrases.flatMap(\.moras).map(\.text).joined() where c.isLetter || c == "ー" {
            let latin = out.last.flatMap { String($0).applyingTransform(.toLatin, reverse: false)?.last }
            if c == "ー", let l = latin, let v = ["a": "ア", "i": "イ", "u": "ウ", "e": "エ", "o": "オ"][String(l)] { out += v }
            else if c == "ウ", latin == "o" { out += "オ" }
            else if c == "イ", latin == "e" { out += "エ" }
            else { out.append(same[c] ?? c) }
        }
        return out
    }

    /// 飾りの記号や絵文字を取る
    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[*`#_]", with: "", options: .regularExpression)
        t = String(String.UnicodeScalarView(t.unicodeScalars.filter { !$0.properties.isEmojiPresentation && $0.value != 0xFE0F && $0.value != 0x200D }))
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 届いた文章から、言い終わった文だけを順に取り出す
struct SentenceReader {
    private var used = 0
    mutating func take(_ full: String, final: Bool) -> [String] {
        let chars = Array(full)
        var out: [String] = [], start = used, i = used
        while i < chars.count {
            if "。！？!?\n".contains(chars[i]) {
                // 「！？」や、閉じかっこまでをひとまとまりにする
                while i + 1 < chars.count, "。！？!?」』）".contains(chars[i + 1]) { i += 1 }
                if i + 1 == chars.count, !final, chars[i] != "\n" { break }
                out.append(String(chars[start...i]))
                start = i + 1
            }
            i += 1
        }
        if final, start < chars.count { out.append(String(chars[start...])); start = chars.count }
        used = start
        return out
    }
}
