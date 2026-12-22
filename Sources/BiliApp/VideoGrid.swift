import AppKit
import BiliKit
import SwiftUI

struct VideoGridLayout {
    let width: CGFloat
    let spacing: CGFloat
    let columnCount: Int
    let placeholderCount: Int

    var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount)
    }

    init(size: CGSize, compact: Bool, gutter: CGFloat) {
        width = max(0, size.width - gutter)
        spacing = compact ? 12 : 18
        let minimum: CGFloat = compact ? 188 : 244
        columnCount = max(1, Int((width - spacing) / (minimum + spacing)))
        let cardWidth = (width - spacing) / CGFloat(columnCount) - spacing
        // Estimate how many placeholders fill the viewport. Card text and padding take about 99 pt.
        let rowHeight = max(1, cardWidth * 9 / 16 + 99 + spacing)
        placeholderCount = columnCount * max(1, Int(ceil(size.height / rowHeight)))
    }
}

/// Measure outside the scroll view. A non-overlay scroller can appear between the first two pages.
struct VideoGrid<Content: View>: View {
    let compact: Bool
    @ViewBuilder let content: (VideoGridLayout, VideoCoverQueue) -> Content
    @State private var covers = VideoCoverQueue()
    @State private var scrollerStyle = NSScroller.preferredScrollerStyle

    var body: some View {
        GeometryReader { proxy in
            let gutter = scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
            content(VideoGridLayout(size: proxy.size, compact: compact, gutter: gutter), covers)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
            scrollerStyle = NSScroller.preferredScrollerStyle
        }
    }
}

struct VideoCardPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Theme.controlBackground.aspectRatio(16 / 9, contentMode: .fit)
            VStack(alignment: .leading, spacing: 6) {
                Text("视频作者").font(Theme.caption(12))
                Text("正在载入推荐视频的标题\n视频标题")
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(2, reservesSpace: true)
                Text("发布时间").font(Theme.caption(11.5))
            }
            .redacted(reason: .placeholder)
            .foregroundStyle(Theme.textTertiary)
            .padding(12)
        }
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 9))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}

struct CardArrival: ViewModifier {
    let row: Int?
    @State private var revealed: Bool

    init(row: Int?, url: URL?, covers: VideoCoverQueue) {
        self.row = row
        _revealed = State(initialValue: row == nil || url.flatMap { covers.cached($0) } != nil)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let row, !reduceMotion {
            content.opacity(revealed ? 1 : 0)
                .background {
                    if !revealed { VideoCardPlaceholder().accessibilityHidden(true).transition(.opacity) }
                }
                .onAppear {
                    guard !revealed else { return }
                    let delay = Double(min(row, 3)) * 0.035
                    withAnimation(.easeOut(duration: 0.16).delay(delay)) { revealed = true }
                }
        } else {
            content
        }
    }
}

struct VideoGridCover: View {
    let url: URL
    let index: Int
    let queue: VideoCoverQueue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var request: UUID?
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            // The first frame of a recycled cell can draw directly from memory.
            // A pending cell must wait for its turn even when its download has finished.
            if let cover = image ?? (request == nil ? queue.cached(url) : nil) {
                Image(decorative: cover, scale: 1)
                    .resizable().scaledToFill().transition(.opacity)
            } else if failed {
                Image(systemName: "play.rectangle").font(.largeTitle).foregroundStyle(.tertiary)
            } else {
                Color.clear
            }
        }
        .onAppear {
            if let cached = queue.cached(url) {
                image = cached
            } else if request == nil {
                request = queue.request(url, at: index) { result in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                        image = result
                        failed = result == nil
                        request = nil
                    }
                }
            }
        }
        .onDisappear {
            if let request { queue.cancel(request) }
            request = nil
            image = nil
            failed = false
        }
    }
}
