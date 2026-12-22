import BiliKit
import SwiftUI

struct SearchHints: View {
    let term: String
    let select: (String) -> Void
    @State private var hints: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !hints.isEmpty {
                Text(term.isEmpty ? "B 站热搜" : "搜索建议").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(hints.prefix(8).enumerated()), id: \.offset) { index, hint in
                    Button { select(hint) } label: {
                        HStack {
                            if term.isEmpty {
                                Text("\(index + 1)").monospacedDigit().foregroundStyle(index < 3 ? Color.orange : Color.secondary)
                            } else { Image(systemName: "magnifyingglass").foregroundStyle(.secondary) }
                            Text(hint).lineLimit(1)
                            Spacer()
                        }.frame(height: 25).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .padding(hints.isEmpty ? 0 : 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)).shadow(radius: 6)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: term) {
            hints = []
            guard term.count <= 60, !term.contains("://"), VideoLink.parse(term) == nil else { return }
            if !term.isEmpty { try? await Task.sleep(for: .milliseconds(280)) }
            guard !Task.isCancelled, let items = try? await BiliClient.shared.suggestions(term), !Task.isCancelled else { return }
            hints = items
        }
    }
}

struct MoreSearchResults: View {
    @EnvironmentObject private var app: AppModel
    let term: String
    let kind: SearchKind
    @State private var items = [SearchEntry]()
    @State private var page = 1
    @State private var more = true
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(items) { item in
                    HStack {
                        if kind == .bili_user {
                            CreatorLink(author: MomentAuthor(id: item.id, name: item.title, avatar: item.image)) { row(item) }
                            FollowButton(mid: item.id)
                        } else if kind == .live_room {
                            Button { app.openLive(item.id) } label: { row(item) }
                                .buttonStyle(.plain).help("进入直播间")
                        } else {
                            Link(destination: item.destination) {
                                HStack {
                                    row(item)
                                    Image(systemName: "arrow.up.right.square")
                                }
                            }.buttonStyle(.plain).help("在 B 站打开")
                        }
                    }
                    Divider()
                }
                if let error { Text(error).foregroundStyle(.secondary) }
                HStack {
                    Spacer()
                    if loading { ProgressView() }
                    else if more { Button(error == nil ? "加载更多" : "重试") { Task { await load() } } }
                    else if items.isEmpty { Text("没有匹配的\(kind.title)") }
                    Spacer()
                }
            }.padding()
        }.task { await load() }
    }

    private func row(_ item: SearchEntry) -> some View {
        HStack(spacing: 14) {
            if kind == .bili_user { CreatorAvatar(url: item.image, size: 54) }
            else {
                AsyncImage(url: item.image) { image in image.resizable().scaledToFit() }
                    placeholder: { Color.secondary.opacity(0.1) }
                    .frame(width: 120, height: 84).cornerRadius(6)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.headline).lineLimit(2)
                Text(item.subtitle).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }.contentShape(Rectangle())
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let data = try await BiliClient.shared.search(term, kind: kind, page: page)
            var seen = Set(items.map(\.id))
            let fresh = data.items.filter { seen.insert($0.id).inserted }
            items += fresh
            more = data.more && !fresh.isEmpty
            page += 1
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}
