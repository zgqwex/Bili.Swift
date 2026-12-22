import BiliKit
import SwiftUI

struct VideoCardView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: AccountLibrary
    @Environment(\.openURL) private var openURL
    let card: VideoCard
    let index: Int
    let covers: VideoCoverQueue
    let rank: Int?
    let shelf: Shelf?
    @State private var creator: MomentAuthor?
    @State private var hover = false

    var body: some View {
        let record = library.record(for: card.id)
        let later = library.contains(card.id, in: .later)
        let favorite = library.contains(card.id, in: .favorites)
        let destination = card.episodeURL ?? VideoLink.url(for: card.id)
        Button {
            if let episode = card.episodeURL { openURL(episode) }
            else { app.openVideo(card.id) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                cover(record)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text(card.authorName).lineLimit(1)
                        Spacer(minLength: 0)
                        if favorite { Image(systemName: "star.fill").foregroundStyle(.orange) }
                        if later { Image(systemName: "clock.badge.checkmark").foregroundStyle(Theme.accentBlue) }
                    }
                    .font(Theme.caption(12)).foregroundStyle(Theme.textTertiary)
                    Text(card.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        if shelf == .history, let record {
                            Text("\(record.date, style: .relative)前")
                        } else { Text(card.publishText) }
                        Spacer(minLength: 0)
                        if !card.playCountText.isEmpty {
                            Image(systemName: "play.circle").foregroundStyle(Theme.accentBlue)
                            Text(card.playCountText).monospacedDigit()
                        } else if card.episodeURL != nil {
                            Label("网页播放", systemImage: "arrow.up.right")
                        }
                    }
                    .lineLimit(1)
                    .font(Theme.caption(11.5)).foregroundStyle(Theme.textSecondary)
                }
                .padding(12)
            }
            .background(hover ? Theme.cardHover : Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(hover ? Theme.accentBlue : Theme.border, lineWidth: hover ? 1.2 : 0.6))
            .shadow(color: .black.opacity(hover ? 0.13 : 0.035), radius: hover ? 7 : 2, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hover && card.episodeURL == nil {
                HStack(spacing: 6) {
                    quick(.favorites, selected: favorite)
                    quick(.later, selected: later)
                }.padding(7)
            }
        }
        .onHover { hover = $0 }
        .sheet(item: $creator) { user in
            if let url = CreatorProfile.url(for: user.id) { CreatorView(creator: user, url: url) }
        }
        .contextMenu {
            if let mid = card.authorMid, mid > 0 {
                Button("查看 UP 主主页") { creator = MomentAuthor(id: mid, name: card.authorName, avatar: card.authorAvatarURL) }
            }
            if card.episodeURL == nil {
                Button("播放") { app.openVideo(card.id) }
                Button("无痕播放") { app.openVideo(card.id, privately: true) }
                Divider()
                Button("选择收藏夹…") { app.edit(card, in: .favorites) }
                Button(later ? "移出稍后再看" : "加入稍后再看") { app.edit(card, in: .later) }
                if shelf == .history {
                    Button("从 B 站观看历史中删除…", role: .destructive) { app.edit(card, in: .history) }
                }
                Divider()
            }
            Button("复制视频链接") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(destination.absoluteString, forType: .string)
            }
            Link("在浏览器中打开", destination: destination)
            ShareLink(item: destination) { Text("共享…") }
        }
    }

    private func quick(_ list: Shelf, selected: Bool) -> some View {
        Button { app.edit(card, in: list) } label: {
            Image(systemName: selected ? "checkmark" : list.icon)
                .foregroundStyle(.white)
                .frame(width: 29, height: 27)
                .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(library.pending.contains(card.id))
        .help(list == .favorites ? "选择收藏夹" : (selected ? "移出稍后再看" : "加入稍后再看"))
    }

    private func cover(_ record: WatchRecord?) -> some View {
        Theme.controlBackground
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let url = card.coverURL {
                    VideoGridCover(url: url, index: index, queue: covers).id(url)
                } else {
                    Image(systemName: "play.rectangle").font(.largeTitle).foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                if let rank {
                    Text("\(rank)").font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white).frame(minWidth: 28, minHeight: 24)
                        .background(rank <= 3 ? Theme.accentPink : .black.opacity(0.68), in: RoundedRectangle(cornerRadius: 5))
                        .padding(7)
                }
            }
            .overlay(alignment: .bottom) {
                HStack {
                    if let record, shelf == .history {
                        badge(record.finished ? "已看完" : "P\(record.part) · \(TextFormat.durationText(seconds: record.seconds))")
                    } else if shelf == nil, let reason = card.reason, !reason.isEmpty {
                        badge(reason)
                    }
                    Spacer(minLength: 3)
                    Text(card.durationText)
                        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 3)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                }
                .padding(7)
            }
            .overlay(alignment: .bottomLeading) {
                if let record, record.duration > 0 {
                    GeometryReader { geo in
                        Color.cyan.frame(width: geo.size.width * min(1, Double(record.seconds) / Double(record.duration)))
                    }
                    .frame(height: 3)
                }
            }
    }

    private func badge(_ text: String) -> some View {
        Text(text).lineLimit(1).font(Theme.caption(11)).foregroundStyle(.black)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color(red: 0.37, green: 0.8, blue: 1).opacity(0.92), in: RoundedRectangle(cornerRadius: 4))
    }
}
