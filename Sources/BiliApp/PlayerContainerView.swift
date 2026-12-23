import BiliDanmaku
import BiliKit
import BiliPlayer
import SwiftUI

/// 播放器容器：画面 + 弹幕覆盖 + 底部控制条（Fluent 风格）
struct PlayerContainerView: View {
    @ObservedObject var model: DetailModel
    @AppStorage(Preferences.volume) private var volume = 100.0

    var body: some View {
        surface(model.player.engine)
            .id(ObjectIdentifier(model.player))
            .onChange(of: volume) { _, value in model.applyVolumePreference(value) }
    }

    private func surface<E: PlaybackEngine>(_ engine: E) -> AnyView {
        AnyView(PlaybackSurface(engine: engine, model: model))
    }
}

private struct PlaybackSurface<E: PlaybackEngine>: View {
    @EnvironmentObject private var app: AppModel
    @State private var accelerating = false
    @State private var heldForSpeed = false
    @State private var extrasPresented = false
    @State private var optionsPresented = false
    @State private var controlsVisible = true
    @State private var lastPointer: CGPoint?
    @State private var sliderActive = false
    @State private var controlsHeight: CGFloat = 80
    @State private var hideControls: Task<Void, Never>?
    @ObservedObject var engine: E
    @ObservedObject var model: DetailModel
    @AppStorage(Preferences.area) private var area = 1.0
    @AppStorage(Preferences.nextPart) private var nextPart = false

    private var ready: Bool {
        !model.loadingStream && engine.isFileLoaded && engine.lastError == nil && model.errorMessage == nil
    }

    private var interacting: Bool {
        extrasPresented || optionsPresented || sliderActive || app.danmakuFocused
    }

    private var showControls: Bool { ready && (controlsVisible || interacting) }
    private var autoHide: Bool { ready && !engine.isPaused && !engine.isFinished && !interacting }

    private func revealControls() {
        hideControls?.cancel()
        controlsVisible = true
        guard autoHide else { return }
        hideControls = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2400))
            guard !Task.isCancelled else { return }
            dismissControls()
        }
    }

    private func dismissControls() {
        hideControls?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { controlsVisible = false }
    }

    var body: some View {
        ZStack {
            MPVPlayerSurface(session: model.player)
            if ready {
                Color.clear.contentShape(Rectangle())
                    .background(PlayerGestures(model: model, accelerating: $accelerating, heldForSpeed: $heldForSpeed,
                                               disabled: app.showSettings || interacting,
                                               controlsHeight: controlsHeight))
                    .onTapGesture(count: 2) { app.toggleVideoFullScreen(in: model.player.videoView.window) }
                    .onTapGesture {
                        guard !interacting, !heldForSpeed else { return }
                        if controlsVisible { dismissControls() } else { revealControls() }
                    }
            }
            if model.isDanmakuVisible && !engine.isFinished {
                GeometryReader { proxy in
                    DanmakuSurface(view: model.danmakuView)
                        .frame(height: max(0, proxy.size.height - controlsHeight) * min(1, max(0.25, area)))
                        .onChange(of: ready && !engine.isBuffering && engine.timePos > 0, initial: true) { _, active in
                            if active { model.danmakuView.start() } else { model.danmakuView.stop() }
                        }
                        .onDisappear { model.danmakuView.stop() }
                }
                .allowsHitTesting(false)
            }
            if model.loadingStream {
                Color.black
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular)
                    Text(model.loadingHint.isEmpty ? (model.playInfo == nil ? "正在获取视频…" : "正在缓冲…") : model.loadingHint)
                        .font(.callout).foregroundStyle(.white.opacity(0.85))
                }
                .environment(\.colorScheme, .dark)
            } else if let error = model.errorMessage ?? engine.lastError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(.title)
                    Text(error).lineLimit(3)
                    HStack {
                        Button("重试") { Task { await model.retry() } }
                        Link("在浏览器中打开", destination: VideoLink.url(for: model.bvid))
                    }
                }
                .padding().background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
            } else if !engine.isFileLoaded || engine.isBuffering && !engine.isPaused {
                ProgressView().environment(\.colorScheme, .dark)
            }
            if ready {
                CaptionLayer(model: model, seconds: engine.timePos)
            }
            if accelerating {
                Text(String(format: "▶▶  %g×", model.speed)).foregroundStyle(.white)
                    .padding(9).background(.black.opacity(0.65), in: Capsule()).allowsHitTesting(false)
            }
            VStack {
                HStack {
                    Spacer()
                    PlayerExtras(model: model, presented: $extrasPresented)
                }.padding(10)
                Spacer()
                // Keep popovers in the window's appearance. Only sliders over video need dark styling.
                PlayerControlsView(engine: engine, model: model, sliderActive: $sliderActive, optionsPresented: $optionsPresented)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
            }
            .opacity(showControls ? 1 : 0)
            .allowsHitTesting(showControls)
            .accessibilityHidden(!showControls)
            if app.videoFullScreen && !app.danmakuFocused {
                Button("退出视频全屏") { app.exitVideoFullScreen() }
                    .keyboardShortcut(.cancelAction)
                    .frame(width: 0, height: 0).clipped().opacity(0)
            }
        }
        .clipped()
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                // Layout updates and disappearing overlays are not pointer movement.
                guard point != lastPointer else { return }
                lastPointer = point
                revealControls()
            case .ended: lastPointer = nil
            }
        }
        .onChange(of: autoHide, initial: true) { revealControls() }
        .onChange(of: app.videoFullScreen) { revealControls() }
        .onChange(of: model.volumeHint) { if model.volumeHint != nil { revealControls() } }
        .onReceive(model.nowPlaying.revealControls) { revealControls() }
        .onDisappear { hideControls?.cancel() }
        .onChange(of: engine.isFinished) { _, finished in
            if finished { Task { await model.playNextPartIfNeeded(nextPart: nextPart) } }
        }
    }
}

/// Preserve the same field and draft while moving it to its own row in narrow windows.
private struct PlayerControlRow: Layout {
    private func measurements(_ width: CGFloat, _ views: Subviews) -> (left: CGFloat, right: CGFloat, field: CGFloat) {
        let left = views[0].sizeThatFits(.unspecified).width
        let right = views[2].sizeThatFits(.init(width: max(0, width - left - 8), height: 34)).width
        return (left, right, width - left - right - 20)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 900
        let sizes = measurements(width, subviews)
        return CGSize(width: width, height: sizes.field >= 168 ? 34 : 72)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = measurements(bounds.width, subviews)
        let compact = sizes.field < 168
        let center = bounds.maxY - 17
        subviews[0].place(at: CGPoint(x: bounds.minX, y: center), anchor: .leading, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: center), anchor: .trailing,
                          proposal: .init(width: sizes.right, height: 34))
        let x = compact ? bounds.midX : bounds.minX + sizes.left + 10 + sizes.field / 2
        let fieldWidth = min(380, compact ? bounds.width : sizes.field)
        subviews[1].place(at: CGPoint(x: x, y: compact ? bounds.minY + 15 : center),
                          anchor: .center, proposal: .init(width: fieldWidth, height: 30))
    }
}

private struct PlayerControlsView<E: PlaybackEngine>: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var engine: E
    @ObservedObject var model: DetailModel

    @Binding var sliderActive: Bool
    @Binding var optionsPresented: Bool
    @AppStorage("BiliSwift.dmOpacity") private var dmOpacity = 0.9
    @AppStorage("BiliSwift.dmScale") private var dmScale = 1.0
    @State private var showOptions = false
    @State private var showVolume = false
    @State private var showChapters = false
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 8) {
            // 进度条
            HStack(spacing: 10) {
                Text(timeText(engine.timePos))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .fixedSize().frame(minWidth: 44, alignment: .leading)

                if !model.chapters.isEmpty {
                    PlayerChapterButton(model: model, showing: $showChapters)
                }
                PlayerSlider(kind: .position, value: engine.timePos, maximum: engine.duration,
                             active: $sliderActive, chapters: model.chapters, apply: engine.seek(to:))
                    .environment(\.colorScheme, .dark)
                    .id(model.currentCID)

                Text(timeText(engine.duration))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize().frame(minWidth: 44, alignment: .trailing)
            }

            PlayerControlRow {
                HStack(spacing: 8) {
                    // 播放/暂停
                    Button {
                        model.nowPlaying.perform(.toggle)
                    } label: {
                        Image(systemName: engine.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(engine.isPaused || engine.isFinished ? "播放（空格）" : "暂停（空格）")

                    if (model.detail?.pages.count ?? 0) > 1 || model.activeQueue != nil {
                        controlIcon("backward.end.alt") { model.navigatePage(offset: -1) }.disabled(!model.canNavigate(-1))
                        controlIcon("forward.end.alt") { model.navigatePage(offset: 1) }.disabled(!model.canNavigate(1))
                    }
                    // 弹幕开关
                    Button {
                        model.toggleDanmaku()
                    } label: {
                        Text("弹")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(model.isDanmakuVisible ? .white : Color.cyan)
                            .frame(width: 34, height: 34)
                            .background(
                                model.isDanmakuVisible ? Color.cyan : Color.cyan.opacity(0.18),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .help(model.isDanmakuVisible ? "关闭弹幕（D）" : "打开弹幕（D）")

                    controlIcon("slider.horizontal.3") { showOptions.toggle() }
                        .help("弹幕设置")
                        .modifier(DanmakuOptions(view: model.danmakuView, show: $showOptions, opacity: $dmOpacity, scale: $dmScale))
                        .onChange(of: dmOpacity, initial: true) { _, v in model.danmakuView.opacity = v }
                        .onChange(of: dmScale, initial: true) { _, v in model.danmakuView.fontScale = v }
                }
                SendDanmakuView(model: model).id(model.currentCID)
                HStack(spacing: 8) {
                    if let info = model.playInfo, !info.qualities.isEmpty {
                        PlayerChoiceButton(name: "画质", title: model.currentQuality,
                                           options: info.qualities.map(\.label),
                                           restriction: { info.qualities[$0].restriction },
                                           onPresent: { choosing = $0 }) { index in
                            let id = info.qualities[index].id
                            Task { await model.selectQuality(id) }
                        }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 7) {
                            Button { model.toggleMute() } label: { speaker }.buttonStyle(.plain).help("静音或恢复原音量（M）")
                            volumeSlider.frame(width: 76).environment(\.colorScheme, .dark)
                        }.fixedSize()
                        Button { showVolume.toggle() } label: {
                            speaker.frame(width: 30, height: 30)
                                .background(.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("音量")
                        .accessibilityValue("\(Int(volume.rounded()))%")
                        .overlay {
                            if let hint = model.volumeHint, !showVolume {
                                SliderBubble(label: "\(hint)%").offset(y: -26)
                            }
                        }
                        .popover(isPresented: $showVolume) {
                            HStack {
                                Button { model.toggleMute() } label: { Image(systemName: model.muted ? "speaker.slash" : "speaker.wave.2") }
                                volumeSlider.frame(width: 130)
                            }.padding(.top, 20).padding()
                        }
                    }
                    PlayerChoiceButton(name: "倍速", title: String(format: "%g×", model.speed),
                                       options: Preferences.rates.map { String(format: "%g×", $0) },
                                       onPresent: { choosing = $0 }) { index in
                        model.setRate(Preferences.rates[index])
                    }

                    if !app.videoFullScreen {
                        controlIcon(app.pageFullScreen ? "macwindow.on.rectangle" : "macwindow") {
                            model.player.videoView.window?.toggleFullScreen(nil)
                        }
                        .help(app.pageFullScreen ? "退出页面全屏" : "页面全屏")
                        .accessibilityLabel(app.pageFullScreen ? "退出页面全屏" : "页面全屏")
                    }
                    controlIcon(app.videoFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                        app.toggleVideoFullScreen(in: model.player.videoView.window)
                    }
                        .help(app.videoFullScreen ? "退出视频全屏（Esc 或 F）" : "视频全屏（F 或双击画面）")
                        .accessibilityLabel(app.videoFullScreen ? "退出视频全屏" : "视频全屏")
                }
            }
        }
        .onChange(of: showOptions || showVolume || showChapters || choosing) { _, open in
            optionsPresented = open
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var volume: Double {
        if let hint = model.volumeHint { return Double(hint) }
        return min(model.player.usesSystemPlayer ? PlaybackVolume.normalMax : PlaybackVolume.boostMax,
                   max(0, engine.volume))
    }

    private var speaker: some View {
        Image(systemName: volume <= 0 ? "speaker.slash" : "speaker.wave.2")
            .font(.system(size: 12)).foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .overlay(alignment: .topTrailing) {
                if volume > PlaybackVolume.normalMax {
                    Image(systemName: "plus")
                        .font(.system(size: 7, weight: .heavy)).foregroundStyle(.black)
                        .frame(width: 10, height: 10).background(Color.cyan, in: Circle())
                        .offset(x: 5, y: -4).accessibilityHidden(true)
                }
            }
            .help(model.player.usesSystemPlayer ? "音量（↑ ↓）" : "满格后按 ↑ 可增益至 150%，按 ↓ 降低音量")
    }

    private var volumeSlider: some View {
        PlayerSlider(kind: .volume, value: volume, maximum: PlaybackVolume.normalMax,
                     active: $sliderActive, showHint: model.volumeHint != nil, apply: model.changeVolume)
    }

    private func controlIcon(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

private func timeText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "00:00" }
    let total = Int(seconds)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0
        ? String(format: "%d:%02d:%02d", h, m, s)
        : String(format: "%02d:%02d", m, s)
}

private struct SliderBubble: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(.black.opacity(0.82), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Keep the drag value independent of the asynchronous engine clock and volume feedback.
struct PlayerSlider: View {
    enum Kind { case position, volume }

    let kind: Kind
    let value: Double
    let maximum: Double
    @Binding var active: Bool
    var showHint = false
    var chapters: [VideoChapter] = []
    let apply: (Double) -> Void

    @State private var hoverX: CGFloat?
    @State private var draft: Double?
    @State private var moved = false

    private var limit: Double { maximum.isFinite ? max(0, maximum) : 0 }

    private func bounded(_ number: Double) -> Double {
        let clamped = number.isFinite ? min(max(number, 0), limit) : 0
        return kind == .volume ? clamped.rounded() : clamped
    }

    private var reading: Double { bounded(draft ?? value) }
    private var label: String {
        guard kind == .volume else { return timeText(reading) }
        // Boost pins the thumb to the right, but the label still reports the actual gain.
        let actual = moved ? reading : min(PlaybackVolume.boostMax, max(0, value.rounded()))
        return "\(Int(actual))%"
    }

    var body: some View {
        Slider(value: Binding(get: { reading }, set: change),
               in: 0...(limit > 0 ? limit : 1), onEditingChanged: edit)
            .controlSize(.mini)
            .tint(Theme.accentBlue)
            .disabled(limit == 0)
            .accessibilityLabel(kind == .volume ? "音量" : "播放进度")
            .accessibilityValue(label)
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): hoverX = point.x
                case .ended: hoverX = nil
                }
            }
            .overlay {
                if kind == .position, !chapters.isEmpty, limit > 0 {
                    chapterOverlay.allowsHitTesting(false).accessibilityHidden(true)
                } else if draft != nil || (kind == .volume && (hoverX != nil || showHint)) {
                    GeometryReader { proxy in
                        let inset = min(8, proxy.size.width / 2)
                        let fraction = limit > 0 ? reading / limit : 0
                        SliderBubble(label: label)
                            .position(x: inset + (proxy.size.width - 2 * inset) * fraction,
                                      y: proxy.size.height / 2 - (kind == .volume ? 19 : 23))
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onDisappear {
                if draft != nil { cancel() }
            }
    }

    private var chapterOverlay: some View {
        GeometryReader { proxy in
            let inset = min(8, proxy.size.width / 2)
            let width = max(1, proxy.size.width - inset * 2)
            Canvas { context, size in
                for chapter in chapters where chapter.timestamp > 0 && Double(chapter.timestamp) < limit {
                    let x = inset + width * Double(chapter.timestamp) / limit
                    let mark = CGRect(x: x - 1, y: size.height / 2 - 4, width: 2, height: 8)
                    context.fill(Path(roundedRect: mark.insetBy(dx: -0.7, dy: -0.7), cornerRadius: 1.5), with: .color(.black.opacity(0.45)))
                    context.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(.white))
                }
            }
            if draft != nil || hoverX != nil {
                let seconds = draft ?? bounded(((hoverX ?? 0) - inset) / width * limit)
                let chapter = VideoChapter.current(in: chapters, seconds: seconds)
                let x = inset + width * seconds / limit
                let bubble = min(proxy.size.width, 230)
                HStack(spacing: 7) {
                    Text(timeText(seconds)).monospacedDigit().fixedSize()
                    if let chapter { Text(chapter.title).lineLimit(1) }
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 24)
                .background(.black.opacity(0.84), in: Capsule())
                .frame(width: bubble)
                .position(x: min(proxy.size.width - bubble / 2, max(bubble / 2, x)),
                          y: proxy.size.height / 2 - 24)
            }
        }
    }

    private func change(_ number: Double) {
        let target = bounded(number)
        if draft != nil {
            draft = target
            moved = true
            if kind == .position { return }
        }
        // Volume is live. Single changes such as keyboard adjustments also apply directly.
        apply(target)
    }

    private func edit(_ editing: Bool) {
        if editing {
            draft = bounded(value)
            moved = false
            active = true
        } else {
            if kind == .position, moved, limit > 0 { apply(reading) }
            cancel()
        }
    }

    private func cancel() {
        draft = nil
        moved = false
        active = false
    }
}

/// One visible capsule and one hit region. A macOS Menu adds a second bezel and indicator.
struct PlayerChoiceButton: View {
    let name: String
    let title: String
    let options: [String]
    var restriction: (Int) -> VideoQuality.Restriction? = { _ in nil }
    var onPresent: ((Bool) -> Void)? = nil
    let select: (Int) -> Void
    @State private var presented = false
    @State private var hovered = false

    var body: some View {
        Button { presented.toggle() } label: {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(hovered || presented ? 0.24 : 0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovered = $0 }
        .accessibilityLabel(name)
        .accessibilityValue(title)
        .onChange(of: presented) { _, open in onPresent?(open) }
        .popover(isPresented: $presented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(options.indices, id: \.self) { index in
                    let limit = restriction(index)
                    Button {
                        presented = false
                        select(index)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark")
                                .opacity(options[index] == title ? 1 : 0)
                            Text(options[index])
                            Spacer(minLength: 4)
                            if let limit {
                                Text(limit.rawValue)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(limit == .premium ? Color.pink : Color.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background((limit == .premium ? Color.pink : Color.secondary).opacity(0.13), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.link)
                    .tint(options[index] == title ? Theme.accentBlue : .primary)
                    .disabled(limit != nil)
                }
            }
            .padding(6).fixedSize()
        }
    }
}
