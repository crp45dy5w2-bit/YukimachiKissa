import SwiftUI

/// 読みかけの本。どこまで読んだかを覚えておく
struct Bookmark: Codable, Identifiable {
    let work: Work
    var at: Int         // 本文の頭からの文字の位置
    var total: Int
    var date: Date
    var id: String { work.id }
    var percent: Int { total > 0 ? min(99, at * 100 / total) : 0 }
}

/// 朗読。青空文庫の本を読み、ときどき本を置いてひとこと話す。
@MainActor
final class Reader: ObservableObject {
    enum Phase {
        case shut       // 本を開いていない
        case fetching   // 本を取りに行っている
        case reading
        case resting    // 本を置いて、ひと休み（または客と話している）。しばらくすると続きを読む
        case held       // 客が止めた。ボタンを押すまで待つ
    }
    @Published private(set) var phase = Phase.shut
    @Published private(set) var work: Work?
    @Published private(set) var phrases: [Phrase] = []
    @Published private(set) var index = 0
    /// 本文を画面に出すか（「続けます」などと話しているあいだは出さない）
    @Published private(set) var showing = false
    @Published private(set) var marks: [Bookmark] = []
    @Published var trouble: String?

    let catalog = Catalog()
    /// 客が入力中なら、続きを読むのを待つ
    var guestTyping = false
    private unowned let cafe: Cafe
    private var voice: Voice { cafe.voice }
    private var stopAt = 0          // ここまで読んだら休む
    private var endsBook = false
    private var waiting: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private var awake: NSObjectProtocol?
    private var finished: (work: Work, tail: String)?

    /// 休憩でひとこと話したあと、続きを読むまでの静かな時間
    static let quiet = 10.0

    init(cafe: Cafe) {
        self.cafe = cafe
        if let d = try? Data(contentsOf: Self.marksURL), let m = try? JSONDecoder().decode([Bookmark].self, from: d) { marks = m }
    }

    var isOpen: Bool { phase != .shut && phase != .fetching }
    var minutesLeft: Int { phrases.indices.contains(index) ? Script.minutes(phrases[index...]) : 0 }
    var percent: Int { phrases.indices.contains(index) ? phrases[index].start * 100 / max(1, total) : 0 }
    private var total: Int { phrases.last.map { $0.start + $0.shown.count } ?? 0 }

    // MARK: 本を開く・閉じる

    func open(_ work: Work) {
        opening?.cancel()
        leave()
        trouble = nil
        finished = nil
        self.work = work
        phase = .fetching
        cafe.beginBook()
        cafe.warm()
        opening = Task {
            do {
                let found = Script.make(try await AozoraLoader.load(work).paragraphs)
                guard !Task.isCancelled else { return }
                guard !found.isEmpty else { throw Trouble("読めるところが見つかりませんでした") }
                phrases = found
                let mark = marks.first { $0.id == work.id }
                index = mark.flatMap { m in found.lastIndex { $0.start <= m.at } } ?? 0
                let said = index > 0 ? "\(work.title)。……この前の続きから、読みます。" : "\(work.author.replacingOccurrences(of: " ", with: ""))、『\(work.title)』。……読みます。"
                let sound = index > 0 ? "\(work.titleYomi)。この前の続きから、読みます。" : "\(work.authorYomi)、\(work.titleYomi)。読みます。"
                cafe.tell(said)
                read(cue: sound)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .shut
                self.work = nil
                trouble = "本を開けませんでした（\(error.localizedDescription)）"
            }
        }
    }

    func close() {
        opening?.cancel()
        guard phase != .shut else { return }
        voice.hush()
        leave()
        cafe.tell("……ここまで、ですね。しおり、はさんでおきます。")
        voice.say(cafe.spoken)
    }

    private func leave() {
        waiting?.cancel()
        if isOpen { saveMark() }
        phase = .shut
        work = nil
        phrases = []
        index = 0
        showing = false
        keepAwake(false)
    }

    // MARK: 読む

    /// いまのところから読む
    func read(cue: String? = nil) {
        guard phrases.indices.contains(index) else { return }
        waiting?.cancel()
        cafe.cutOff()
        voice.muted = false
        phase = .reading
        showing = cue == nil
        keepAwake(true)
        cafe.warm()
        let pause = Script.rest(phrases, from: index)
        stopAt = pause ?? phrases.count - 1
        endsBook = pause == nil
        if let cue { voice.say(cue, gap: 0.9) }
        // 声は少し先まで作っておく
        for i in index...min(index + 2, stopAt) { line(i) }
    }

    private func line(_ i: Int) {
        voice.say(phrases[i].spoken, kanji: phrases[i].heading ? nil : phrases[i].kanji, gap: phrases[i].gap, began: { [weak self] in
            guard let self, phase == .reading else { return }
            index = i
            showing = true
            saveMark()
            if i + 3 <= stopAt { line(i + 3) }
        }, ended: { [weak self] in
            guard let self, phase == .reading, i == stopAt else { return }
            endsBook ? finish() : rest()
        })
    }

    /// 止める。もう一度ボタンを押すまで待つ
    func hold() {
        guard isOpen else { return }
        waiting?.cancel()
        voice.hush()
        phase = .held
        showing = true
        keepAwake(false)
    }

    /// 聞きのがしたときに、3文もどる
    func back() {
        guard isOpen else { return }
        index = max(0, index - 3)
        read()
    }

    /// 声をかえたときは、いまの文から読みなおす
    func voiceChanged() -> Bool {
        guard phase == .reading else { return false }
        read()
        return true
    }

    // MARK: 休憩

    private func rest() {
        index = stopAt + 1
        saveMark()
        phase = .resting
        showing = false
        Task {
            await cafe.remark("""
            （朗読の途中で、本を置いてひと息ついたところです。客に、ぽつりとひとことだけ話してください。
            いま読んだ終わりの部分：「\(passage(upTo: index, 260))」
            ・この中の人物、もの、出来事をひとつだけ選んで、それについてあなたが思ったことを、短い1文か2文で言う。
            ・意味のはっきりした、ふつうの話し言葉で言う。「少し」という言葉、詩のような言い方、本文の引き写し、あらすじの説明、質問、先の展開の話はしない。
            ・「続きを読みます」とは言わない。
            ・言い方の例：「……この人、不器用ですね。」「雪の日の手袋は、ありがたいです。」）
            """)
            waitAndGoOn(["……続けます。", "……では、続きを。", "続き、読みます。"].randomElement()!)
        }
    }

    /// 客が話しかけてきたので、本を置く
    func interrupted() {
        waiting?.cancel()
        if phase == .reading { phase = .resting; showing = false }
    }
    /// 客との話がひと区切りついた
    func answered() { if phase == .resting { waitAndGoOn("……続き、読みますね。") } }

    /// 話し終えてから、しばらく静かなら続きを読む
    private func waitAndGoOn(_ cue: String) {
        waiting?.cancel()
        waiting = Task {
            var calm = 0.0
            while calm < Self.quiet {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled || phase != .resting { return }
                calm = voice.busy || cafe.busy || guestTyping ? 0 : calm + 0.5
            }
            read(cue: cue)
        }
    }

    private func finish() {
        guard let work else { return }
        finished = (work, passage(upTo: phrases.count, 900))
        marks.removeAll { $0.id == work.id }
        writeMarks()
        phase = .shut       // しおりは残さない
        leave()
        cafe.tell("……おしまいです。")
        voice.say("……おしまいです。", gap: 1.2)
        Task {
            await cafe.remark("（あなたは『\(work.title)』を最後まで朗読し終えて、本を閉じたところです。読み終えて感じたことを、客にぽつりと1〜2文で話してください。あらすじの説明や質問はしない。）", keepTalking: true)
        }
    }

    // MARK: 会話とのつながり

    /// 会話のときに店員が覚えている、いま読んでいる本のこと
    var memory: String {
        if let work, isOpen {
            return "\n\nいま、客に \(work.author) の『\(work.title)』を朗読している途中です。本文はここまで読みました（これより先の展開は、知っていても話さない。本文にないことを作らない）：\n「\(passage(upTo: index, 900))」"
        }
        if let f = finished { return "\n\nさっき、客に \(f.work.author) の『\(f.work.title)』を最後まで朗読しました。終わりの部分：\n「\(f.tail)」" }
        return ""
    }
    private func passage(upTo end: Int, _ limit: Int) -> String { String(phrases.prefix(end).map(\.shown).joined().suffix(limit)) }
    func forget() { finished = nil }

    /// 「◯◯を読んで」「ストップ」「続き」など、朗読の頼みごとなら引き受ける
    func take(_ text: String) -> Bool {
        let t = text.replacingOccurrences(of: "[。、！？!?…\\s]", with: "", options: .regularExpression)
        if isOpen, t.count <= 14 {
            if t.contains(#/^(ちょっと)?(止めて|とめて|ストップ|待って|まって|休憩|一旦|いったん)/#) { hold(); cafe.tell("……はい。待ってます。"); voice.say(cafe.spoken); showing = false; return true }
            if t.contains(#/^(もう)?(やめて|やめよう|おしまい|終わりにして|本を閉じて)/#) { close(); return true }
            if t.contains(#/(続き|つづき|続けて|つづけて|再開)/#) { read(cue: "……はい。"); return true }
        }
        guard let ask = t.firstMatch(of: #/^(.+?)(を)?(読んで|よんで|朗読して|読み聞かせて)(ください|下さい|ほしい|欲しい|くれる|くれますか|もらえますか|もらえる|よ|ね)*$/#) else { return false }
        let name = String(ask.1).replacingOccurrences(of: "[『』「」]", with: "", options: .regularExpression)
        if name.contains(#/^(何|なに|なん|適当|おすすめ|お勧め|おまかせ|本|短い)/#) {
            guard let w = suggestions.filter({ $0.id != finished?.work.id }).randomElement() else { return false }
            open(w)
            return true
        }
        guard let w = catalog.named(name) else { return false }
        open(w)
        return true
    }

    /// 店の本棚。声で聞いてちょうどいい短いもの
    static let shelf: [(id: String, minutes: Int)] = [
        ("000637", 11), ("000628", 15), ("004724", 4), ("051034", 7), ("054372", 20), ("000473", 16), ("043754", 17), ("045679", 20), ("043757", 17),
        ("000092", 9), ("000095", 22), ("043017", 10), ("001564", 5), ("001567", 30), ("000427", 5), ("000424", 15), ("000624", 18), ("000641", 31), ("000799", 48), ("002381", 20),
    ]
    var suggestions: [Work] { Self.shelf.compactMap { catalog.work($0.id) } }

    // MARK: しおり

    private static var marksURL: URL { Storage.dir.appendingPathComponent("bookmarks.json") }
    private func saveMark() {
        guard let work, index > 0, phrases.indices.contains(index) else { return }
        marks.removeAll { $0.id == work.id }
        marks.insert(Bookmark(work: work, at: phrases[index].start, total: total, date: .now), at: 0)
        writeMarks()
    }
    func remove(_ m: Bookmark) { marks.removeAll { $0.id == m.id }; writeMarks() }
    private func writeMarks() { try? JSONEncoder().encode(marks).write(to: Self.marksURL, options: .atomic) }

    /// 読んでいるあいだは、Mac がひとりでに眠らないようにする
    private func keepAwake(_ on: Bool) {
        if on, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "朗読中") }
        if !on, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }
}
