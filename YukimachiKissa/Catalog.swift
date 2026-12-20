import Foundation

/// 青空文庫の作品ひとつ（一覧の1行）
struct Work: Codable, Identifiable, Hashable {
    let id: String          // 作品ID
    let title: String
    let titleYomi: String
    let subtitle: String
    let author: String      // 「姓 名」
    let authorYomi: String
    let kana: String        // 文字遣い種別（新字新仮名 など）
    let textURL: String     // テキストファイルの URL（zip か txt）
    let encoding: String    // テキストファイル符号化方式（ShiftJIS / UTF-8）
}

/// 青空文庫の作品一覧。公式サイトの CSV を読み込んで、端末に保存して使う。
@MainActor
final class Catalog: ObservableObject {
    enum State: Equatable {
        case idle
        case loading(String)
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var works: [Work] = []

    /// 検索用に、ひらがなにそろえた文字列（works と同じ順番）
    private var keys: [String] = []
    private var ids: [String: Int] = [:]
    private var names: [String: [Int]] = [:]

    func work(_ id: String) -> Work? { ids[id].map { works[$0] } }
    /// 題名がぴったり同じ作品。いまの仮名づかいのものを先に選ぶ（読みまちがいが少ない）
    func named(_ title: String) -> Work? {
        let found = (names[Self.plain(title)] ?? []).map { works[$0] }
        return found.first { $0.kana == "新字新仮名" } ?? found.first
    }
    private nonisolated static func plain(_ s: String) -> String { normalize(s).filter { $0.isLetter || $0.isNumber } }

    static let csvURL = URL(string: "https://www.aozora.gr.jp/index_pages/list_person_all_extended_utf8.zip")!
    private let refreshInterval: TimeInterval = 7 * 24 * 60 * 60   // 1週間に1回だけ取り直す

    private var cacheURL: URL { Storage.dir.appendingPathComponent("catalog.json") }

    /// まだ読み込んでいなければ読み込む
    func loadIfNeeded() {
        switch state {
        case .loading, .ready: return
        default: break
        }
        Task { await load() }
    }

    func reload() {
        state = .idle
        Task { await load(forceDownload: true) }
    }

    private func load(forceDownload: Bool = false) async {
        // 1. 保存してある一覧があれば、まずそれを使う
        let url = cacheURL
        if !forceDownload, let cached = await Task.detached(operation: { Self.readCache(url) }).value {
            await apply(cached.works)
            if Date().timeIntervalSince(cached.date) < refreshInterval { return }
            // 古くなっていたら、裏で新しくする（失敗しても今のまま）
            if let fresh = try? await download() { await apply(fresh); writeCache(fresh) }
            return
        }
        // 2. なければダウンロード
        state = .loading("青空文庫の作品一覧を読み込んでいます…")
        do {
            let fresh = try await download()
            await apply(fresh)
            writeCache(fresh)
        } catch {
            state = .failed("作品一覧を読み込めませんでした。インターネットにつながっているか確かめてください。")
        }
    }

    private func apply(_ list: [Work]) async {
        // 数が多いので、画面を止めないように裏で用意する
        let made = await Task.detached { () -> ([String], [String: Int], [String: [Int]]) in
            let keys = list.map { Self.normalize("\($0.title) \($0.titleYomi) \($0.subtitle) \($0.author) \($0.authorYomi)") }
            let ids = Dictionary(list.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            var names: [String: [Int]] = [:]
            for (i, w) in list.enumerated() { for n in Set([Self.plain(w.title), Self.plain(w.titleYomi)]) { names[n, default: []].append(i) } }
            return (keys, ids, names)
        }.value
        works = list
        (keys, ids, names) = made
        state = .ready
    }

    /// 題名・読み・作家名で探す（ひらがな／カタカナ、空白の違いは気にしない）
    func search(_ query: String, limit: Int = 300) -> [Work] {
        let words = Self.normalize(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        var result: [Work] = []
        for (i, key) in keys.enumerated() where words.allSatisfy({ key.contains($0) }) {
            result.append(works[i])
            if result.count >= limit { break }
        }
        return result
    }

    nonisolated static func normalize(_ s: String) -> String {
        let hira = s.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s
        return hira.lowercased()
            .replacingOccurrences(of: "　", with: " ")
    }

    // MARK: - ダウンロードと読み込み

    private nonisolated func download() async throws -> [Work] {
        let (zipFile, response) = try await URLSession.shared.download(from: Self.csvURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let csv = try Unzip.firstFile(in: zipFile, matching: "*.csv")
        try? FileManager.default.removeItem(at: zipFile)
        return try CSVCatalogParser.parse(csv)
    }

    private struct Cache: Codable {
        let date: Date
        let works: [Work]
    }

    private nonisolated static func readCache(_ cacheURL: URL) -> Cache? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(Cache.self, from: data)
    }

    private func writeCache(_ list: [Work]) {
        if let data = try? JSONEncoder().encode(Cache(date: Date(), works: list)) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}

/// 青空文庫の一覧 CSV を読む（引用符つきの CSV）
enum CSVCatalogParser {
    static func parse(_ data: Data) throws -> [Work] {
        var rows = parseRows(data)
        guard !rows.isEmpty else { throw URLError(.cannotParseResponse) }
        let header = rows.removeFirst().map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") }
        func col(_ name: String) -> Int? { header.firstIndex(of: name) }
        guard let cID = col("作品ID"), let cTitle = col("作品名"), let cTitleYomi = col("作品名読み"),
              let cSub = col("副題"), let cLast = col("姓"), let cFirst = col("名"),
              let cLastYomi = col("姓読み"), let cFirstYomi = col("名読み"),
              let cRole = col("役割フラグ"), let cKana = col("文字遣い種別"),
              let cURL = col("テキストファイルURL"), let cEnc = col("テキストファイル符号化方式")
        else { throw URLError(.cannotParseResponse) }

        var seen = Set<String>()
        var works: [Work] = []
        for r in rows where r.count == header.count {
            guard r[cRole] == "著者" else { continue }
            let url = r[cURL]
            let lower = url.lowercased()
            guard lower.contains("aozora.gr.jp"), lower.hasSuffix(".zip") || lower.hasSuffix(".txt") else { continue }
            guard seen.insert(r[cID]).inserted else { continue }
            let author = [r[cLast], r[cFirst]].filter { !$0.isEmpty }.joined(separator: " ")
            works.append(Work(id: r[cID], title: r[cTitle], titleYomi: r[cTitleYomi], subtitle: r[cSub],
                              author: author, authorYomi: r[cLastYomi] + r[cFirstYomi],
                              kana: r[cKana], textURL: url, encoding: r[cEnc]))
        }
        // 作家の読み → 題名の読み の順に並べる
        works.sort { ($0.authorYomi, $0.titleYomi) < ($1.authorYomi, $1.titleYomi) }
        return works
    }

    /// バイト列を直接読んで行と欄に分ける（速さのため）
    static func parseRows(_ data: Data) -> [[String]] {
        let quote = UInt8(ascii: "\""), comma = UInt8(ascii: ","), lf = UInt8(ascii: "\n"), cr = UInt8(ascii: "\r")
        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var inQuotes = false
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            let bytes = buf.bindMemory(to: UInt8.self)
            var i = 0
            let n = bytes.count
            while i < n {
                let b = bytes[i]
                if inQuotes {
                    if b == quote {
                        if i + 1 < n && bytes[i + 1] == quote { field.append(quote); i += 1 }
                        else { inQuotes = false }
                    } else {
                        field.append(b)
                    }
                } else {
                    switch b {
                    case quote: inQuotes = true
                    case comma:
                        row.append(String(decoding: field, as: UTF8.self)); field.removeAll(keepingCapacity: true)
                    case lf:
                        row.append(String(decoding: field, as: UTF8.self)); field.removeAll(keepingCapacity: true)
                        rows.append(row); row.removeAll(keepingCapacity: true)
                    case cr: break
                    default: field.append(b)
                    }
                }
                i += 1
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(String(decoding: field, as: UTF8.self))
            rows.append(row)
        }
        return rows
    }
}

/// zip の中身を取り出す（macOS に入っている unzip を使う）
enum Unzip {
    static func firstFile(in zip: URL, matching pattern: String) throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", zip.path, pattern]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }
}

/// アプリのデータを置く場所: ~/Library/Application Support/YukimachiKissa/
enum Storage {
    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YukimachiKissa", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        // ゆきまち文庫を使っていれば、作品一覧はそこから写す（ダウンロードを省くため）
        let list = d.appendingPathComponent("catalog.json")
        let bunko = d.deletingLastPathComponent().appendingPathComponent("YukimachiBunko/catalog.json")
        if !FileManager.default.fileExists(atPath: list.path) { try? FileManager.default.copyItem(at: bunko, to: list) }
        return d
    }()

    static let textsDir: URL = {
        let d = dir.appendingPathComponent("texts", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
}
