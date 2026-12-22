import BiliKit
import SwiftUI

struct MomentView: View {
    @ObservedObject var timeline: MomentTimeline
    @EnvironmentObject private var app: AppModel
    @AppStorage(Preferences.manualPaging) private var manualPaging = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                authorButton(nil)
                Text("最近更新").font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(timeline.authors) { author in authorButton(author) }
                        if let error = timeline.authorError {
                            Button("重试加载 UP 主") { Task { await timeline.loadAuthors() } }
                                .help(error).padding()
                        }
                    }
                }
            }
            .padding(.horizontal, 10).padding(.top, 12).frame(width: 224)
            .task { if timeline.authors.isEmpty { await timeline.loadAuthors() } }
            Divider()
            feed
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { if timeline.posts.isEmpty { await timeline.load() } }
        }
    }

    private func authorButton(_ author: MomentAuthor?) -> some View {
        let selected = author?.id == timeline.selected?.id
        return Button { Task { await timeline.select(author) } } label: {
            HStack(spacing: 10) {
                if let author {
                    MomentAvatar(author: author, size: 30)
                } else {
                    Image(systemName: "square.stack").frame(width: 30)
                }
                Text(author?.name ?? "全部动态")
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer(minLength: 0)
                if author?.hasUpdate == true {
                    Circle().fill(Theme.accentPink).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 11).frame(height: 43)
            .background(selected ? Theme.accentBlue.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var feed: some View {
        if timeline.posts.isEmpty && timeline.loading {
            ProgressView("正在加载动态…")
        } else if timeline.posts.isEmpty && timeline.error == nil && !timeline.hasMore {
            ContentUnavailableView("暂无动态", systemImage: "text.bubble")
        } else {
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(timeline.posts) { post in
                        MomentCard(post: post)
                            .onAppear {
                                guard post.id == timeline.posts.last?.id, !manualPaging,
                                      app.playback == nil, !app.showSettings,
                                      timeline.hasMore, timeline.error == nil else { return }
                                Task { await timeline.load(refresh: false) }
                            }
                    }
                    if timeline.loading {
                        ProgressView().controlSize(.small)
                    } else if let error = timeline.error {
                        HStack {
                            Label(error, systemImage: "exclamationmark.triangle")
                            Button("重试") { Task { await timeline.retry() } }
                        }.padding()
                    } else if timeline.hasMore {
                        Button("加载更多") { Task { await timeline.load(refresh: false) } }
                    }
                }
                .padding(18).frame(maxWidth: 724).frame(maxWidth: .infinity)
            }
            .id(timeline.selected?.id)
        }
    }
}

private struct MomentAvatar: View {
    let author: MomentAuthor
    let size: CGFloat

    var body: some View {
        AsyncImage(url: author.avatar) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Circle().fill(Theme.controlBackground)
                .overlay(Text(author.name.prefix(1)).foregroundStyle(.secondary))
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
}

struct MomentCard: View {
    @State private var discussing = false
    @State private var pending = false
    @State private var liked: Bool?
    @State private var failure: String?
    let post: Moment
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let author = post.body.author { CreatorLink(author: author) { MomentAvatar(author: author, size: 40) } }
                VStack(alignment: .leading, spacing: 4) {
                    Text(post.body.author?.name ?? "哔哩哔哩").font(.headline).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(post.body.time)
                        Text(post.body.kind)
                    }.font(.caption).foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Link(destination: post.url) {
                    Image(systemName: "arrow.up.right.square").font(.title3).frame(width: 28, height: 28)
                }.help("在 B 站打开动态")
            }
            content(post.body)
            if let original = post.original {
                VStack(alignment: .leading, spacing: 9) {
                    if let name = original.author?.name {
                        Text("@\(name)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accentBlue)
                    }
                    content(original)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.windowBackground, in: RoundedRectangle(cornerRadius: 10))
            } else if post.body.kind == "转发" {
                Text("原动态暂不可用").foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: 24) {
                Label(post.forwards, systemImage: "arrowshape.turn.up.right")
                Button { discussing = true } label: {
                    Label(post.replies, systemImage: "bubble.left")
                }.disabled(post.target == nil).buttonStyle(.plain).help("查看评论")
                let active = liked ?? post.liked
                Button {
                    guard let uid = app.user?.id else { app.showLoginSheet = true; return }
                    pending = true
                    Task {
                        defer { pending = false }
                        do {
                            try await BiliClient.shared.likeMoment(post.id, like: !active, account: uid)
                            liked = !active
                        } catch { failure = error.localizedDescription }
                    }
                } label: {
                    let count = max(0, post.likeCount + (active == post.liked ? 0 : (active ? 1 : -1)))
                    Label(TextFormat.count(count), systemImage: active ? "hand.thumbsup.fill" : "hand.thumbsup")
                        .foregroundStyle(active ? Theme.accentBlue : Theme.textSecondary)
                }.buttonStyle(.plain).disabled(pending || Int64(post.id) == nil).help(active ? "取消点赞" : "点赞")
                Spacer()
                ShareLink(item: post.url) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.plain)
            }
            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $discussing) {
            if let target = post.target { DiscussionView(target: target, inSheet: true).frame(width: 540, height: 530) }
        }
        .alert("未能更新点赞", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好") {}
        } message: { Text(failure ?? "") }
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border, lineWidth: 0.6))
    }

    @ViewBuilder private func content(_ body: MomentBody) -> some View {
        if !body.text.isEmpty {
            Text(body.text).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        switch body.media {
        case .video(let card):
            Button {
                if let ep = card.episodeURL { openURL(ep) } else { app.openVideo(card.id, privately: app.privatePlay) }
            } label: {
                preview(card.coverURL, title: card.title,
                        subtitle: [card.durationText, card.playCountText.isEmpty ? "" : "\(card.playCountText) 播放"]
                            .filter { !$0.isEmpty }.joined(separator: "  ·  "), video: true)
            }
            .buttonStyle(.plain)
            .contextMenu {
                if card.episodeURL == nil {
                    Button("无痕播放") { app.openVideo(card.id, privately: true) }
                    Button("选择收藏夹…") { app.edit(card, in: .favorites) }
                    Button(app.library.contains(card.id, in: .later) ? "移出稍后再看" : "稍后再看") {
                        app.edit(card, in: .later)
                    }
                }
                ShareLink(item: card.episodeURL ?? VideoLink.url(for: card.id))
            }
        case .photos(let photos):
            MomentPhotos(photos: photos)
        case .preview(let title, let description, let image, let destination):
            if let destination, let room = LiveLink.roomID(destination.absoluteString) {
                Button { app.openLive(room) } label: {
                    preview(image, title: title, subtitle: description, video: true)
                }.buttonStyle(.plain).help("进入直播间")
            } else {
                Link(destination: destination ?? post.url) {
                    preview(image, title: title, subtitle: description, video: false)
                }.buttonStyle(.plain)
            }
        case nil:
            if body.text.isEmpty && body.kind != "转发" {
                Link("在 B 站查看这条动态", destination: post.url)
            }
        }
    }

    private func preview(_ url: URL?, title: String, subtitle: String, video: Bool) -> some View {
        HStack(spacing: 14) {
            if let url {
                Color.clear.frame(width: 174, height: 98)
                    .overlay { MomentImage(url: url) }.clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if video {
                            Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.white)
                                .shadow(radius: 4)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textPrimary).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(2)
                }
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if !video { Image(systemName: "arrow.up.right").foregroundStyle(.secondary) }
        }
        .padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}

private struct MomentImage: View {
    let url: URL
    var fit = false

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: fit ? .fit : .fill)
            case .failure:
                Theme.controlBackground.overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            default: Theme.controlBackground.overlay(ProgressView().controlSize(.small))
            }
        }
    }
}

private struct MomentPhotos: View {
    let photos: [URL]
    @State private var index = 0
    @State private var preview = false
    @State private var imageError: String?
    @State private var saving = false

    var body: some View {
        let count = photos.count
        let columns = count == 4 ? 2 : min(count, 3)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: columns), spacing: 5) {
            ForEach(photos.indices.prefix(9), id: \.self) { i in
                Button {
                    index = i
                    preview = true
                } label: {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                        .overlay { MomentImage(url: thumbnail(photos[i])) }
                        .overlay {
                            if i == 8 && count > 9 {
                                Color.black.opacity(0.45).overlay(Text("+\(count - 9)").font(.title2).foregroundStyle(.white))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("查看图片 \(i + 1)")
            }
        }
        .frame(maxWidth: count == 1 ? 320 : (columns == 2 ? 412 : 550))
        .sheet(isPresented: $preview) {
            VStack {
                MomentImage(url: photos[index], fit: true).id(index)
                HStack {
                    Button("上一张") { index -= 1 }.disabled(index == 0).keyboardShortcut(.leftArrow, modifiers: [])
                    Text("\(index + 1) / \(count)").monospacedDigit()
                    Button("下一张") { index += 1 }.disabled(index == count - 1).keyboardShortcut(.rightArrow, modifiers: [])
                    Spacer()
                    Button("复制原图") { export(photos[index], copy: true) }.disabled(saving)
                    Button("保存原图…") { export(photos[index], copy: false) }.disabled(saving)
                    Link("打开原图", destination: photos[index])
                    Button("完成") { preview = false }.keyboardShortcut(.cancelAction)
                }
                if let imageError { Text(imageError).foregroundStyle(.red) }
            }.padding().frame(width: 680, height: 520)
        }
    }

    private func export(_ url: URL, copy: Bool) {
        saving = true
        imageError = nil
        Task {
            defer { saving = false }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard let image = NSImage(data: data) else { throw BiliError.decode("无法读取原图") }
                if copy {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([image])
                } else {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = url.lastPathComponent
                    if await panel.begin() == .OK, let output = panel.url {
                        try data.write(to: output, options: .atomic)
                    }
                }
            } catch { imageError = error.localizedDescription }
        }
    }

    private func thumbnail(_ url: URL) -> URL {
        guard url.host?.hasSuffix(".hdslb.com") == true, url.query == nil, !url.path.contains("@") else { return url }
        return URL(string: url.absoluteString + "@640w_640h_1c.webp") ?? url
    }
}
