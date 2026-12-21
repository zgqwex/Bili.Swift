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
                                      app.playingID == nil, !app.showSettings,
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

private struct MomentCard: View {
    let post: Moment
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let author = post.body.author { MomentAvatar(author: author, size: 40) }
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
                Label(post.replies, systemImage: "bubble.left")
                Label(post.likes, systemImage: "hand.thumbsup")
                Spacer()
                ShareLink(item: post.url) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.plain)
            }
            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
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
                if let ep = card.episodeURL { openURL(ep) } else { app.openVideo(card.id) }
            } label: {
                preview(card.coverURL, title: card.title,
                        subtitle: [card.durationText, card.playCountText.isEmpty ? "" : "\(card.playCountText) 播放"]
                            .filter { !$0.isEmpty }.joined(separator: "  ·  "), video: true)
            }
            .buttonStyle(.plain)
            .contextMenu {
                if card.episodeURL == nil {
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
            Link(destination: destination ?? post.url) {
                preview(image, title: title, subtitle: description, video: false)
            }.buttonStyle(.plain)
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
                    Link("打开原图", destination: photos[index])
                    Button("完成") { preview = false }.keyboardShortcut(.cancelAction)
                }
            }.padding().frame(width: 680, height: 520)
        }
    }

    private func thumbnail(_ url: URL) -> URL {
        guard url.host?.hasSuffix(".hdslb.com") == true, url.query == nil, !url.path.contains("@") else { return url }
        return URL(string: url.absoluteString + "@640w_640h_1c.webp") ?? url
    }
}
