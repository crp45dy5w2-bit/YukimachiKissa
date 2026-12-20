import Foundation

/// 朗読のひと息ぶん（ほぼ1文）。画面に出す文字と、声に出す文字を分けてもつ。
struct Phrase {
    enum End { case sentence, paragraph, scene }
    var shown: String
    var spoken: String
    var kanji: String           // ふりがなにする前の、声に出す文字
    var start: Int              // 本文の頭から数えた文字の位置（しおりに使う）
    var end = End.sentence
    var heading = false

    /// 読み終わったあとの間
    var gap: Double {
        if heading { return 0.9 }
        switch end { case .sentence: return 0.12; case .paragraph: return 0.45; case .scene: return 1.3 }
    }
}

/// 青空文庫の本を、朗読できる形にする
enum Script {
    static func make(_ paragraphs: [Paragraph]) -> [Phrase] {
        let known = readings(paragraphs)
        var out: [Phrase] = [], at = 0

        for p in paragraphs {
            if p.small { break }    // 奥付は読まない
            let text = p.runs.map(\.text).joined()
            guard text.contains(where: { $0.isLetter || $0.isNumber }) else {
                // 空行や「＊」は場面の切れ目
                if !out.isEmpty { out[out.count - 1].end = .scene }
                at += text.count
                continue
            }
            let heading = p.headingLevel > 0 || number(text) != nil
            if heading, !out.isEmpty { out[out.count - 1].end = .scene }

            var shown = "", spoken = "", first = out.count
            func cut() {
                defer { at += shown.count; shown = ""; spoken = "" }
                guard !shown.isEmpty else { return }
                if shown.contains(where: { $0.isLetter || $0.isNumber }) {
                    out.append(Phrase(shown: shown, spoken: voice(spoken), kanji: voice(shown), start: at, heading: heading))
                } else if out.count > first { out[out.count - 1].shown += shown }
            }
            for run in p.runs {
                if let ruby = run.ruby {
                    shown += run.text; spoken += ruby
                    continue
                }
                let chars = Array(run.text), said = aloud(chars, known)
                for (i, c) in chars.enumerated() {
                    // 閉じかっこは、前の文にくっつける
                    if shown.isEmpty, out.count > first, "」』）。！？!?".contains(c) { out[out.count - 1].shown.append(c); at += 1; continue }
                    shown.append(c); spoken += said[i]
                    if "。！？!?".contains(c) || (shown.count >= 80 && "、　".contains(c)) || shown.count >= 160 { cut() }
                }
            }
            if let n = number(text) { spoken = n }
            cut()
            if out.count > first { out[out.count - 1].end = heading ? .scene : .paragraph }
            first = out.count
        }
        return out
    }

    /// 次に本を置くところ。5分ほど読んだら、場面か段落の切れ目を待って休む。最後まで続けて読めるなら nil
    static func rest(_ p: [Phrase], from: Int) -> Int? {
        var read = 0
        for i in from..<p.count {
            read += p[i].shown.count
            let due = switch p[i].end { case .scene: read >= 1000; case .paragraph: read >= 1500; case .sentence: read >= 2600 }
            if due, !p[i].heading {
                return p[(i + 1)...].reduce(0, { $0 + $1.shown.count }) > 400 ? i : nil
            }
        }
        return nil
    }

    /// 読むのにかかる、だいたいの分数
    static func minutes(_ p: ArraySlice<Phrase>) -> Int { max(1, Int((Double(p.reduce(0) { $0 + $1.shown.count }) / 330).rounded())) }

    // MARK: 読み

    /// 一度ルビの付いた言葉は、あとでルビなしで出てきても同じように読む（読みが1通りのものだけ）
    private static func readings(_ paragraphs: [Paragraph]) -> [String: String] {
        var found: [String: Set<String>] = [:]
        for r in paragraphs.flatMap(\.runs) {
            if let ruby = r.ruby, r.text.count >= 2, r.text.allSatisfy({ AozoraParser.charKind($0) == .kanji }) { found[r.text, default: []].insert(ruby) }
        }
        // 「抑《おさ》えて」のような1文字の漢字は、送り仮名ごと覚える
        for p in paragraphs {
            for (a, b) in zip(p.runs, p.runs.dropFirst()) {
                if let ruby = a.ruby, a.text.count == 1, b.ruby == nil, let k = b.text.first, okurigana(k) { found[a.text + String(k), default: []].insert(ruby) }
            }
        }
        return found.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    private static func okurigana(_ c: Character) -> Bool { AozoraParser.charKind(c) == .hiragana && !"のにをはがもとでへや".contains(c) }

    /// 1文字ずつに、声に出す文字をあてる
    private static func aloud(_ c: [Character], _ known: [String: String]) -> [String] {
        var out = c.map(String.init), i = 0
        while i < c.count {
            if AozoraParser.charKind(c[i]) == .kanji {
                var j = i
                while j < c.count, AozoraParser.charKind(c[j]) == .kanji { j += 1 }
                if let r = known[String(c[i..<j])] ?? (j == i + 1 && j < c.count ? known[String(c[i...j])] : nil) {
                    out[i] = r
                    for k in (i + 1)..<j { out[k] = "" }
                }
                i = j
                continue
            }
            // くりかえしの記号
            if i >= 1, c[i] == "ゝ" || c[i] == "ヽ" { out[i] = out[i - 1] }
            if i >= 1, c[i] == "ゞ" || c[i] == "ヾ" { out[i] = voiced(out[i - 1]) }
            if i >= 2, i + 1 < c.count, c[i] == "〳" || c[i] == "〴", c[i + 1] == "〵" {
                let a = out[i - 2], b = out[i - 1]
                out[i] = (c[i] == "〴" ? voiced(a) : a) + b
                out[i + 1] = ""
            }
            i += 1
        }
        return out
    }
    private static func voiced(_ s: String) -> String { (s + "\u{3099}").precomposedStringWithCanonicalMapping.filter { $0 != "\u{3099}" } }

    private static func voice(_ s: String) -> String {
        s.replacingOccurrences(of: "[―—─]+|…+|‥+", with: "、", options: .regularExpression)
            .replacingOccurrences(of: "[「」『』（）()〈〉《》〔〕\\[\\]【】　※]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "^[ 、]+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "、[ 、]+", with: "、", options: .regularExpression)
    }

    /// 「一」「二」だけの行は、章の番号として読む
    private static func number(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        return ["一": "いち。", "二": "に。", "三": "さん。", "四": "よん。", "五": "ご。", "六": "ろく。", "七": "なな。", "八": "はち。", "九": "きゅう。", "十": "じゅう。"][t]
    }
}
