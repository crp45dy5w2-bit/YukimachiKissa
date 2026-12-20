import Foundation
import CoreText
import AppKit

// MARK: - 本の中身（組む前の形）

/// 文字のひとかたまり。ルビや傍点などの飾りをもつ。
struct TextRun {
    var text: String
    var ruby: String? = nil
    var emphasis = false      // 傍点
    var heading = 0           // 0: ふつう / 1: 大見出し / 2: 中見出し / 3: 小見出し
    var bold = false
}

/// 1段落（青空文庫の1行）
struct Paragraph {
    var runs: [TextRun] = []
    var indent = 0            // 字下げ（文字数）
    var bottom = false        // 地付き（下にそろえる）
    var raise = 0             // 地からN字上げ
    var small = false         // 奥付など、小さく出すところ
    var pageBreak = false     // ここで改ページ

    var headingLevel: Int { runs.map(\.heading).filter { $0 > 0 }.min() ?? 0 }
}

struct Book {
    let work: Work?
    let paragraphs: [Paragraph]
}

// MARK: - ダウンロード

enum AozoraLoader {
    /// 作品を読み込む。一度読んだものは端末に保存してあるので、次からはすぐ開ける。
    static func load(_ work: Work) async throws -> Book {
        let cache = Storage.textsDir.appendingPathComponent("\(work.id).txt")
        let text: String
        if let cached = try? String(contentsOf: cache, encoding: .utf8) {
            text = cached
        } else {
            guard let url = URL(string: work.textURL) else { throw URLError(.badURL) }
            let (file, response) = try await URLSession.shared.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let data: Data
            if url.pathExtension.lowercased() == "zip" {
                data = try Unzip.firstFile(in: file, matching: "*.txt")
            } else {
                data = try Data(contentsOf: file)
            }
            try? FileManager.default.removeItem(at: file)
            text = decode(data, utf8: work.encoding.uppercased().contains("UTF"))
            try? text.write(to: cache, atomically: true, encoding: .utf8)
        }
        return Book(work: work, paragraphs: AozoraParser.parse(text))
    }

    /// 青空文庫の文字コード（ほとんどが Shift_JIS）を読む
    static func decode(_ data: Data, utf8: Bool) -> String {
        if utf8, let s = String(data: data, encoding: .utf8) { return s }
        // Windows の Shift_JIS（①などの記号も読める） → ふつうの Shift_JIS → JIS X 0213 の順に試す
        let candidates: [CFStringEncodings] = [.dosJapanese, .shiftJIS, .shiftJIS_X0213]
        for c in candidates {
            let enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(c.rawValue)))
            if let s = String(data: data, encoding: enc) { return s }
        }
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - 青空文庫の記法を読む

enum AozoraParser {
    static func parse(_ raw: String) -> [Paragraph] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var i = 0
        // 1. 冒頭の題名・作者名（最初の空行まで）は、本の扉として別に組むので読み飛ばす
        while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
        while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
        // 2. 「テキスト中に現れる記号について」の説明（-------- で囲まれたところ）を読み飛ばす
        if i < lines.count && lines[i].hasPrefix("----") {
            i += 1
            while i < lines.count && !lines[i].hasPrefix("----") { i += 1 }
            i += 1
        }

        var paragraphs: [Paragraph] = []
        var state = BlockState()
        var inColophon = false

        while i < lines.count {
            let line = lines[i]
            i += 1
            if line.hasPrefix("底本：") && !inColophon {
                inColophon = true
                // 本文と奥付のあいだを少しあける
                paragraphs.append(Paragraph())
                paragraphs.append(Paragraph())
            }
            if let p = parseLine(line, state: &state) {
                var p = p
                if inColophon { p.small = true }
                paragraphs.append(p)
            }
        }
        // 最後の空行は落とす
        while let last = paragraphs.last, last.runs.isEmpty, !last.pageBreak { paragraphs.removeLast() }
        return paragraphs
    }

    /// 複数行にまたがる指定（ここから２字下げ など）の状態
    struct BlockState {
        var indent = 0
        var bottom = false
        var raise = 0
        var heading = 0
        var emphasis = false
        var bold = false
    }

    /// 1行を読んで段落にする。行全体が指定だけ（ここから〜 など）のときは nil。
    static func parseLine(_ line: String, state: inout BlockState) -> Paragraph? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        // 行全体がひとつの指定だけのとき
        if let cmd = wholeCommand(trimmed) {
            if let n = number(in: cmd, pattern: #"^ここから(\d+)字下げ"#) { state.indent = n; return nil }
            if cmd.hasPrefix("ここで字下げ終わり") || cmd.hasPrefix("ここで字下げ終り") { state.indent = 0; return nil }
            if cmd.hasPrefix("ここから地付き") { state.bottom = true; return nil }
            if cmd.hasPrefix("ここで地付き終わり") { state.bottom = false; return nil }
            if let n = number(in: cmd, pattern: #"^ここから地から(\d+)字上げ"#) { state.bottom = true; state.raise = n; return nil }
            if cmd.hasPrefix("ここで字上げ終わり") { state.bottom = false; state.raise = 0; return nil }
            if ["改ページ", "改丁", "改段", "改見開き"].contains(cmd) {
                var p = Paragraph(); p.pageBreak = true; return p
            }
            if cmd.hasPrefix("ここから") || cmd.hasPrefix("ここで") { return nil }   // ほかの範囲指定は気にしない
        }

        var p = Paragraph()
        p.indent = state.indent
        p.bottom = state.bottom
        p.raise = state.raise

        var body = Substring(line)
        // 行頭の指定（３字下げ・地付き など）
        while body.hasPrefix("［＃"), let end = body.firstIndex(of: "］") {
            let cmd = normalizeDigits(String(body[body.index(body.startIndex, offsetBy: 2)..<end]))
            if let n = number(in: cmd, pattern: #"^(\d+)字下げ$"#) { p.indent = n }
            else if cmd == "地付き" { p.bottom = true }
            else if let n = number(in: cmd, pattern: #"^地から(\d+)字上げ$"#) { p.bottom = true; p.raise = n }
            else { break }   // 見出しなど、本文の中で読む指定
            body = body[body.index(after: end)...]
        }

        p.runs = parseInline(String(body), state: &state)
        return p
    }

    /// 本文の中のルビや注記を読む
    static func parseInline(_ s: String, state: inout BlockState) -> [TextRun] {
        var runs: [TextRun] = []
        var pending = ""                    // まだ区切っていない文字
        var rubyStart: String.Index? = nil  // ｜ の位置（pending の中）
        let chars = Array(s)
        var k = 0

        func flush() {
            if !pending.isEmpty {
                runs.append(TextRun(text: pending, emphasis: state.emphasis, heading: state.heading, bold: state.bold))
                pending = ""
            }
            rubyStart = nil
        }

        while k < chars.count {
            let c = chars[k]

            if c == "｜" {
                flush()
                rubyStart = pending.startIndex
                k += 1
                continue
            }

            if c == "《", let close = chars[k...].firstIndex(of: "》") {
                let ruby = String(chars[(k + 1)..<close])
                // ルビが付く文字（親文字）を決める
                var base = ""
                if let start = rubyStart {
                    base = String(pending[start...])
                    pending = String(pending[..<start])
                } else {
                    let (head, tail) = splitRubyBase(pending)
                    pending = head
                    base = tail
                }
                flush()
                if base.isEmpty {
                    // 親文字が見つからないときは、ルビを本文に括弧で残す
                    pending = "（\(ruby)）"
                } else {
                    runs.append(TextRun(text: base, ruby: ruby, heading: state.heading, bold: state.bold))
                }
                k = close + 1
                continue
            }

            if c == "［", k + 1 < chars.count, chars[k + 1] == "＃", let close = findClose(chars, from: k) {
                let note = normalizeDigits(String(chars[(k + 2)..<close]))
                k = close + 1
                // 外字：※［＃「さんずい＋闊」、第4水準2-79-45］ や U+XXXX
                if pending.hasSuffix("※"), let ch = Gaiji.character(from: note) {
                    pending.removeLast()
                    pending += ch
                    continue
                }
                flush()
                applyNote(note, runs: &runs, state: &state)
                continue
            }

            // くの字点 ／＼ ／″＼ を縦書き用の文字にする
            if c == "／" {
                if k + 2 < chars.count, chars[k + 1] == "″", chars[k + 2] == "＼" { pending += "〴〵"; k += 3; continue }
                if k + 1 < chars.count, chars[k + 1] == "＼" { pending += "〳〵"; k += 2; continue }
            }

            pending.append(c)
            k += 1
        }
        flush()
        return runs
    }

    /// ［＃ … ］ の閉じ括弧を探す（中に「」が入っていても大丈夫なように）
    static func findClose(_ chars: [Character], from start: Int) -> Int? {
        var depth = 0
        var k = start
        while k < chars.count {
            if chars[k] == "［" { depth += 1 }
            if chars[k] == "］" { depth -= 1; if depth == 0 { return k } }
            k += 1
        }
        return nil
    }

    /// 注記ひとつを反映する
    static func applyNote(_ note: String, runs: inout [TextRun], state: inout BlockState) {
        // 「X」に傍点 / 「X」は大見出し / 「X」は太字 など
        if let (target, what) = quotedTarget(note) {
            if what.contains("傍点") {
                markSuffix(target, in: &runs) { $0.emphasis = true }
            } else if what.contains("大見出し") {
                markSuffix(target, in: &runs) { $0.heading = 1 }
            } else if what.contains("中見出し") {
                markSuffix(target, in: &runs) { $0.heading = 2 }
            } else if what.contains("小見出し") || what.contains("見出し") {
                markSuffix(target, in: &runs) { $0.heading = 3 }
            } else if what.contains("太字") {
                markSuffix(target, in: &runs) { $0.bold = true }
            }
            return   // 傍線・縦中横・「X」に「Y」の注記 などは、本文をそのまま見せる
        }

        // 範囲の指定： ［＃大見出し］…［＃大見出し終わり］ など
        switch note {
        case "大見出し": state.heading = 1
        case "中見出し": state.heading = 2
        case "小見出し": state.heading = 3
        case "大見出し終わり", "中見出し終わり", "小見出し終わり": state.heading = 0
        case "傍点": state.emphasis = true
        case "傍点終わり": state.emphasis = false
        case "太字": state.bold = true
        case "太字終わり": state.bold = false
        default: break   // 挿絵・底本の注記などは出さない
        }
    }

    /// 「X」… の形なら X と残りを返す
    static func quotedTarget(_ note: String) -> (String, String)? {
        guard note.hasPrefix("「"), let end = note.range(of: "」", options: .backwards) else { return nil }
        let target = String(note[note.index(after: note.startIndex)..<end.lowerBound])
        let rest = String(note[end.upperBound...])
        // 「X」に「Y」の注記 のように、後ろにも「」があるものは X の範囲だけを見る
        if let firstClose = note.firstIndex(of: "」"), firstClose != end.lowerBound {
            let t = String(note[note.index(after: note.startIndex)..<firstClose])
            return (t, String(note[note.index(after: firstClose)...]))
        }
        return (target, rest)
    }

    /// 直前の文字列が X で終わっていれば、その部分に飾りを付ける
    static func markSuffix(_ target: String, in runs: inout [TextRun], _ apply: (inout TextRun) -> Void) {
        guard !target.isEmpty else { return }
        var collected = ""
        var idx = runs.count - 1
        while idx >= 0 && collected.count < target.count {
            collected = runs[idx].text + collected
            idx -= 1
        }
        guard collected.hasSuffix(target) else { return }
        let first = idx + 1
        // 最初のかたまりの、X より前の部分を切り離す
        let extra = collected.count - target.count
        if extra > 0 {
            var head = runs[first]
            var tail = runs[first]
            guard head.ruby == nil else { return }   // ルビの途中では切らない
            let split = head.text.index(head.text.startIndex, offsetBy: extra)
            head.text = String(head.text[..<split])
            tail.text = String(tail.text[split...])
            runs[first] = tail
            runs.insert(head, at: first)
            for j in (first + 1)..<runs.count { apply(&runs[j]) }
        } else {
            for j in first..<runs.count { apply(&runs[j]) }
        }
    }

    /// ｜ がないとき、ルビが付く親文字を後ろから決める（同じ種類の文字が続くところ）
    static func splitRubyBase(_ s: String) -> (String, String) {
        guard let last = s.last else { return ("", "") }
        let kind = charKind(last)
        var idx = s.endIndex
        while idx > s.startIndex {
            let prev = s.index(before: idx)
            if charKind(s[prev]) != kind { break }
            idx = prev
        }
        return (String(s[..<idx]), String(s[idx...]))
    }

    enum Kind { case kanji, hiragana, katakana, latin, other }

    static func charKind(_ c: Character) -> Kind {
        guard let u = c.unicodeScalars.first?.value else { return .other }
        switch u {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2FFFF, 0xF900...0xFAFF,
             0x3005, 0x3006, 0x3007, 0x303B, 0x30F6, 0x203B /* ※（外字） */: return .kanji
        case 0x3041...0x309F: return .hiragana
        case 0x30A0...0x30FF, 0x31F0...0x31FF: return .katakana
        case 0x41...0x5A, 0x61...0x7A, 0xFF21...0xFF3A, 0xFF41...0xFF5A, 0xC0...0x24F: return .latin
        default: return .other
        }
    }

    // MARK: 補助

    /// 行全体が ［＃…］ ひとつだけならその中身
    static func wholeCommand(_ s: String) -> String? {
        guard s.hasPrefix("［＃"), s.hasSuffix("］") else { return nil }
        let inner = s.dropFirst(2).dropLast()
        guard !inner.contains("［＃") else { return nil }
        return normalizeDigits(String(inner))
    }

    static func number(in s: String, pattern: String) -> Int? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return Int(s[r])
    }

    /// 全角数字を半角にする（［＃３字下げ］ など）
    static func normalizeDigits(_ s: String) -> String {
        String(s.map { c -> Character in
            if let u = c.unicodeScalars.first?.value, (0xFF10...0xFF19).contains(u) {
                return Character(UnicodeScalar(u - 0xFF10 + 0x30)!)
            }
            return c
        })
    }
}

// MARK: - 外字

enum Gaiji {
    /// 注記から文字を取り出す。「…、U+6DF8、…」か「…、第3水準1-85-25」の形。
    static func character(from note: String) -> String? {
        // 小書き平仮名ん など：その文字をそのまま使う
        for prefix in ["小書き平仮名", "小書き片仮名"] where note.hasPrefix(prefix) {
            let rest = note.dropFirst(prefix.count)
            if let c = rest.first, c != "、" { return String(c) }
        }
        if let r = note.range(of: #"U\+([0-9A-Fa-f]{4,6})"#, options: .regularExpression) {
            let hex = note[r].dropFirst(2)
            if let v = UInt32(hex, radix: 16), let scalar = UnicodeScalar(v) { return String(Character(scalar)) }
        }
        if let r = note.range(of: #"([12])-(\d{1,2})-(\d{1,2})"#, options: .regularExpression) {
            let parts = note[r].split(separator: "-").compactMap { Int($0) }
            if parts.count == 3 { return fromJISX0213(men: parts[0], ku: parts[1], ten: parts[2]) }
        }
        return nil
    }

    /// JIS X 0213 の面区点を、Shift_JIS-2004 のバイト列にしてから文字にする
    static func fromJISX0213(men: Int, ku: Int, ten: Int) -> String? {
        guard (1...94).contains(ku), (1...94).contains(ten) else { return nil }
        var s1: Int
        if men == 1 {
            s1 = ku <= 62 ? (ku + 0x101) / 2 : (ku + 0x181) / 2
        } else if men == 2 {
            if [1, 3, 4, 5, 8, 12, 13, 14, 15].contains(ku) {
                s1 = (ku + 0x1DF) / 2 - (ku / 8) * 3
            } else if ku >= 78 {
                s1 = (ku + 0x19B) / 2
            } else {
                return nil
            }
        } else {
            return nil
        }
        let s2: Int
        if ku % 2 == 1 {
            s2 = ten + (ten <= 63 ? 0x3F : 0x40)
        } else {
            s2 = ten + 0x9E
        }
        let data = Data([UInt8(s1 & 0xFF), UInt8(s2 & 0xFF)])
        let enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.shiftJIS_X0213.rawValue)))
        guard let s = String(data: data, encoding: enc), !s.isEmpty, s != "\u{FFFD}" else { return nil }
        return s
    }
}
