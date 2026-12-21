import BiliKit
import BiliPlayer
import SwiftUI

struct VideoChapterList: View {
    @ObservedObject var model: DetailModel
    let chapters: [VideoChapter]
    let heading: String
    var close: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(heading, systemImage: "list.bullet.rectangle").font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(chapters.count) 章").foregroundStyle(Theme.textSecondary).font(.callout)
            }.padding(.bottom, 3)
            rows(model.player.engine)
        }
    }

    private func rows<E: PlaybackEngine>(_ engine: E) -> AnyView {
        AnyView(ChapterRows(engine: engine, chapters: chapters) { chapter in
            guard !model.loadingStream, model.player.engine.isFileLoaded else { return }
            close?()
            model.nowPlaying.perform(.position(Double(chapter.timestamp)))
        }.disabled(model.loadingStream))
    }
}

// Keep timecodes legible on the tinted current row as well as on plain rows.
private let chapterTimestampColor = Color.dynamic(light: 0x005A86, dark: 0x69D0FF)

private struct ChapterRows<E: PlaybackEngine>: View {
    @ObservedObject var engine: E
    let chapters: [VideoChapter]
    let select: (VideoChapter) -> Void
    @State private var hovered: Int?

    var body: some View {
        let current = VideoChapter.current(in: chapters, seconds: engine.timePos)
        LazyVStack(spacing: 2) {
            ForEach(chapters) { chapter in
                let active = chapter.id == current?.id
                Button {
                    select(chapter)
                } label: {
                    HStack(spacing: 9) {
                        Text(TextFormat.durationText(seconds: chapter.timestamp))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(chapterTimestampColor)
                            .frame(minWidth: 38, alignment: .leading)
                        Text(chapter.title).lineLimit(2).multilineTextAlignment(.leading)
                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 0)
                        if active {
                            Image(systemName: "waveform").font(.caption).foregroundStyle(Theme.accentBlue)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 7)
                    .frame(minHeight: 32)
                    .background(active ? Theme.accentBlue.opacity(0.13) :
                                (hovered == chapter.id ? Color.primary.opacity(0.06) : .clear),
                                in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!engine.isFileLoaded || engine.lastError != nil)
                .accessibilityAddTraits(active ? .isSelected : [])
                .help("跳转到 \(TextFormat.durationText(seconds: chapter.timestamp))  \(chapter.title)")
                .onHover { inside in hovered = inside ? chapter.id : nil }
                .id(chapter.id)
            }
        }
    }
}

struct PlayerChapterButton: View {
    @ObservedObject var model: DetailModel
    @State private var showing = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "list.bullet.rectangle")
                Text("章节")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7).frame(height: 21)
            .background(.black.opacity(0.4), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .help("查看视频章节并跳转")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            ScrollViewReader { scroll in
                ScrollView {
                    VideoChapterList(model: model, chapters: model.chapters, heading: model.chapterSource.rawValue,
                                     close: { showing = false })
                        .padding(12)
                }
                .frame(width: 308, height: min(340, 62 + 36 * CGFloat(model.chapters.count)))
                .background(Theme.cardBackground.opacity(reduceTransparency ? 1 : 0.92),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onAppear {
                    if let active = VideoChapter.current(in: model.chapters, seconds: model.player.engine.timePos) {
                        scroll.scrollTo(active.id, anchor: .center)
                    }
                }
            }
        }
        .onChange(of: model.currentCID) { showing = false }
    }
}
