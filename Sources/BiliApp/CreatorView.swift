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
    let detail: VideoDetail
    let url: URL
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
                CreatorAvatar(url: detail.authorAvatarURL, size: 60)
                VStack(alignment: .leading, spacing: 5) {
                    Text(detail.authorName).font(.title2.bold()).lineLimit(1)
                    HStack(spacing: 12) {
                        Text("UID \(String(detail.authorMid))")
                        if let profile {
                            Text("\(profile.followers) 粉丝")
                            Text("\(profile.uploads) 投稿")
                        }
                    }.foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                Link(destination: url) { Label("在 B 站打开", systemImage: "arrow.up.right.square") }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let bio = profile?.bio, !bio.isEmpty {
                Text(bio).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled).help(bio)
            }
            Divider()
            Text("最新投稿").font(.headline)
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(videos) { video in
                        Button {
                            dismiss()
                            if video.id != detail.bvid { app.openVideo(video.id) }
                        } label: {
                            row(video)
                        }
                        .buttonStyle(.plain)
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
        .padding(22).frame(width: 660, height: 510)
        .background(Theme.windowBackground)
        .task { profile = try? await BiliClient.shared.creatorProfile(mid: detail.authorMid) }
        .task { await loadPage() }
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
                    if video.id == detail.bvid { Text("当前视频").foregroundStyle(Theme.accentBlue) }
                }.font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }.contentShape(Rectangle())
    }

    private func loadPage() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await BiliClient.shared.creatorVideos(mid: detail.authorMid, page: page)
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
