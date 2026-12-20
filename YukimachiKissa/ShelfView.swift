import SwiftUI

/// 店の本棚。青空文庫から、読んでもらう本をえらぶ
struct ShelfView: View {
    @ObservedObject var reader: Reader
    @ObservedObject var catalog: Catalog
    let close: () -> Void
    @State private var query = ""
    @State private var found: [Work] = []
    @FocusState private var typing: Bool
    @Environment(\.night) private var night
    private var paper: Paper { Paper(night: night) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).onTapGesture(perform: close)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("本棚").font(mincho(18, bold: true)).tracking(2)
                    Text("読んでほしい本をえらんでください").font(.system(size: 12)).opacity(0.6)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).frame(width: 32, height: 32).background(paper.well, in: Circle()).contentShape(Circle()) }
                        .buttonStyle(.plain).keyboardShortcut(.cancelAction).help("閉じる").accessibilityLabel("閉じる")
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").opacity(0.5)
                    TextField("", text: $query, prompt: Text("題名や作家名でさがす").foregroundStyle(paper.ink.opacity(0.5))).textFieldStyle(.plain).focused($typing)
                }
                .font(.system(size: 14)).padding(.horizontal, 14).frame(height: 36).background(paper.well, in: Capsule())
                content
            }
            .foregroundStyle(paper.ink)
            .padding(24).frame(maxWidth: 640, maxHeight: 540)
            .background(paper.sheet, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(paper.edge, lineWidth: 1))
            .padding(30)
        }
        .onAppear { catalog.loadIfNeeded(); typing = true }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            // 読みまちがいの少ない、いまの仮名づかいのものを先に
            let all = catalog.search(query, limit: 200)
            found = all.filter { $0.kana == "新字新仮名" } + all.filter { $0.kana != "新字新仮名" }
        }
    }

    @ViewBuilder private var content: some View {
        switch catalog.state {
        case .idle, .loading:
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("青空文庫の作品一覧を用意しています…") }.font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let why):
            VStack(spacing: 10) { Text(why); Button("もう一度ためす") { catalog.reload() } }.font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        if !reader.marks.isEmpty {
                            heading("読みかけ")
                            ForEach(reader.marks) { m in
                                row(m.work, "\(m.percent)%まで").contextMenu { Button("しおりをはずす") { reader.remove(m) } }
                            }
                            Color.clear.frame(height: 12)
                        }
                        heading("短いおはなし")
                        ForEach(Reader.shelf, id: \.id) { s in if let w = catalog.work(s.id) { row(w, "約\(s.minutes)分") } }
                    } else if found.isEmpty {
                        Text("見つかりませんでした").font(.system(size: 13)).opacity(0.6).padding(.top, 20)
                    } else {
                        ForEach(found) { w in row(w, w.kana == "新字新仮名" ? "" : w.kana) }
                    }
                }
            }
        }
    }
    private func heading(_ s: String) -> some View { Text(s).font(.system(size: 11, weight: .semibold)).foregroundStyle(paper.blue).padding(.bottom, 4) }

    private func row(_ w: Work, _ note: String) -> some View {
        Button { close(); reader.open(w) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(w.title).font(mincho(15)).lineLimit(1)
                if !w.subtitle.isEmpty { Text(w.subtitle).font(.system(size: 11)).lineLimit(1).opacity(0.65) }
                Spacer()
                Text(w.author.replacingOccurrences(of: " ", with: "")).font(.system(size: 12)).opacity(0.65).lineLimit(1)
                Text(note).font(.system(size: 11)).opacity(0.65).frame(width: 70, alignment: .trailing)
            }
            .padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
        }
        .buttonStyle(ShelfRow())
    }
}

private struct ShelfRow: ButtonStyle {
    @State private var over = false
    @Environment(\.night) private var night
    private var paper: Paper { Paper(night: night) }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(paper.blue.opacity(configuration.isPressed ? 0.18 : over ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 6))
            .onHover { over = $0 }
    }
}
