import BiliKit
import SwiftUI

struct CreatorAvatar: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Circle().fill(Theme.controlBackground)
                .overlay(Image(systemName: "person.fill").foregroundStyle(.secondary))
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
}

/// Present over the detail page so inspecting an uploader never reloads the player.
struct CreatorView: View {
    let creator: MomentAuthor
    let url: URL
    @State private var moments: Bool
    private let sectionKey: String?

    init(creator: MomentAuthor, url: URL, ownSpace: Bool = false) {
        self.creator = creator
        self.url = url
        let key = ownSpace ? "BiliSwift.mySpace.moments.\(creator.id)" : nil
        sectionKey = key
        let lastSelection = key.flatMap { UserDefaults.standard.object(forKey: $0) as? Bool }
        _moments = State(initialValue: lastSelection ?? ownSpace)
    }

    @State private var query = ""
    @State private var keyword = ""
    @FocusState private var typing: Bool
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var profile: CreatorProfile?
    @State private var videos: [VideoCard] = []
    @State private var more = false
    @State private var page = 1
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                CreatorAvatar(url: creator.avatar, size: 60)
                VStack(alignment: .leading, spacing: 5) {
                    Text(creator.name).font(.title2.bold()).lineLimit(1)
                    HStack(spacing: 12) {
                        Text("UID \(String(creator.id))")
                        if let profile {
                            Text("\(profile.followers) 粉丝")
                            Text("\(profile.uploads) 投稿")
                        }
                    }.foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                FollowButton(mid: creator.id)
                Link(destination: url) { Label("在 B 站打开", systemImage: "arrow.up.right.square") }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let bio = profile?.bio, !bio.isEmpty {
                Text(bio).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled).help(bio)
            }
            Divider()
            HStack {
                Picker("空间", selection: $moments) {
                    Text("投稿").tag(false)
                    Text("动态").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 150)
                Spacer()
                if !moments {
                    TextField("搜索该 UP 的投稿", text: $query)
                        .focused($typing)
                        .onChange(of: typing) { app.composing = typing }
                        .onDisappear { if typing { app.composing = false } }
                        .onSubmit { search() }.frame(maxWidth: 230)
                    Button("搜索") { search() }.disabled(loading)
                    if !keyword.isEmpty { Button("清除") { query = ""; search() }.disabled(loading) }
                }
            }
            if moments { CreatorMoments(mid: creator.id) } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(videos) { video in
                        Button {
                            dismiss()
                            if video.id != app.playingID { app.openVideo(video.id, privately: app.privatePlay) }
                        } label: {
                            row(video)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("无痕播放") {
                                dismiss()
                                app.openVideo(video.id, privately: true)
                            }
                        }
                    }
                    if loading {
                        ProgressView().controlSize(.small).padding()
                    } else if let error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                        Button("重试") { Task { await loadPage() } }
                    } else if more {
                        Button("加载更多") { Task { await loadPage() } }
                    } else if videos.isEmpty {
                        ContentUnavailableView("暂无公开投稿", systemImage: "film")
                    }
                }.frame(maxWidth: .infinity)
            }
        }
        }
        .onChange(of: moments) { _, value in
            if let sectionKey { UserDefaults.standard.set(value, forKey: sectionKey) }
        }
        .onChange(of: app.playback) { dismiss() }
        .padding(22).frame(width: 660, height: 510)
        .background(Theme.windowBackground)
        .task { profile = try? await BiliClient.shared.creatorProfile(mid: creator.id) }
        .task(id: moments) {
            if !moments, videos.isEmpty, error == nil { await loadPage() }
        }
    }

    private func row(_ video: VideoCard) -> some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: 144, height: 81)
                .overlay {
                    AsyncImage(url: video.coverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Theme.controlBackground }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .bottomTrailing) {
                    if !video.durationText.isEmpty {
                        Text(video.durationText).font(.caption.monospacedDigit()).foregroundStyle(.white)
                            .padding(3).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).padding(4)
                    }
                }
            VStack(alignment: .leading, spacing: 8) {
                Text(video.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 12) {
                    Text(video.publishText)
                    Label(video.playCountText, systemImage: "play.circle")
                    if video.id == app.playingID { Text("当前视频").foregroundStyle(Theme.accentBlue) }
                }.font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }.contentShape(Rectangle())
    }

    private func search() {
        guard !loading else { return }
        keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        videos = []
        page = 1
        Task { await loadPage() }
    }

    private func loadPage() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await BiliClient.shared.creatorVideos(mid: creator.id, page: page, keyword: keyword)
            try Task.checkCancellation()
            var seen = Set(videos.map(\.id))
            let additions = result.cards.filter { seen.insert($0.id).inserted }
            videos.append(contentsOf: additions)
            more = result.hasMore && !additions.isEmpty
            page += 1
        } catch BiliError.api(let code, _) where code == -352 || code == 412 {
            error = "B 站暂时限制了投稿列表访问，可在 B 站打开主页。"
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct CreatorMoments: View {
    let mid: Int64
    @State private var entries: [Moment] = []
    @State private var offset: String?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack {
                ForEach(entries) { MomentCard(post: $0) }
                if let error { Text(error) }
                if loading { ProgressView() }
                else if offset != nil || error != nil {
                    Button(error == nil ? "更多动态" : "重试") { Task { await load() } }
                } else if entries.isEmpty { Text("暂无公开动态") }
            }
        }.task { await load() }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let page = try await BiliClient.shared.creatorMoments(mid: mid, offset: offset)
            var ids = Set(entries.map(\.id))
            entries += page.posts.filter { ids.insert($0.id).inserted }
            offset = page.next
        } catch { self.error = error.localizedDescription }
    }
}
