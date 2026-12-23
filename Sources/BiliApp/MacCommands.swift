import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var reopen: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.bool(forKey: Preferences.quitOnClose)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let reopen else { return true }
        reopen()
        return false
    }
}

/// Track only the content window. Closing a sheet, popover or About panel must not stop playback.
struct MainWindowReader: NSViewRepresentable {
    let app: AppModel

    final class Reader: NSView {
        weak var app: AppModel?
        private var keyMonitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            guard let window else { return }
            app?.mainWindow = window
            // Handle plain player keys before a scroll view or focused button consumes them.
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handlePlayerKey(event) == true ? nil : event
            }
            DispatchQueue.main.async { [weak app, weak window] in
                guard let window, app?.mainWindow === window else { return }
                app?.windowOpened(window)
            }
        }

        private func handlePlayerKey(_ event: NSEvent) -> Bool {
            guard let app, let window, event.window === window, window.isKeyWindow,
                  window.attachedSheet == nil, !app.showSettings, !app.showLoginSheet,
                  !app.editingText, !(window.firstResponder is NSText),
                  app.playback != nil, app.nowPlaying.state != nil,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            else { return false }

            let player = app.nowPlaying
            switch event.specialKey {
            case .leftArrow, .rightArrow:
                guard player.model != nil else { return false }
                let forward = event.specialKey == .rightArrow
                let step = UserDefaults.standard.integer(forKey: forward ? Preferences.forward : Preferences.backward)
                player.perform(.skip(Double(forward ? step : -step)))
            case .upArrow, .downArrow:
                player.perform(.volume(up: event.specialKey == .upArrow))
            default:
                switch event.charactersIgnoringModifiers?.lowercased() {
                case " ": if !event.isARepeat { player.perform(.toggle) }
                case "f": if !event.isARepeat { app.toggleVideoFullScreen(in: window) }
                case "m": if !event.isARepeat { player.perform(.mute) }
                case "d": if !event.isARepeat { player.perform(.danmaku) }
                default: return false
                }
            }
            return true
        }
    }

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.app = app
        return view
    }

    func updateNSView(_ view: Reader, context: Context) {}
}

private struct CaptureFrameKey: FocusedValueKey {
    typealias Value = () -> Void
}

private struct RefreshFeedKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var captureFrame: (() -> Void)? {
        get { self[CaptureFrameKey.self] }
        set { self[CaptureFrameKey.self] = newValue }
    }

    var refreshFeed: (() -> Void)? {
        get { self[RefreshFeedKey.self] }
        set { self[RefreshFeedKey.self] = newValue }
    }
}

struct MacCommands: Commands {
    @ObservedObject var app: AppModel
    @ObservedObject var playback: NowPlaying
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.captureFrame) private var captureFrame
    @FocusedValue(\.refreshFeed) private var refresh
    @AppStorage("BiliSwift.hideCategories") private var hideCategories = false
    @AppStorage("BiliSwift.compactGrid") private var compact = false
    @AppStorage(Preferences.backward) private var backward = 10
    @AppStorage(Preferences.forward) private var forward = 10
    @AppStorage(Preferences.videoMoments) private var videoMoments = true

    private var browsing: Bool { app.hasWindow && !app.showSettings && app.playback == nil }
    private var onDemand: Bool { canControl && playback.model != nil }
    private var canControl: Bool { app.hasWindow && playback.state != nil }
    private var canUsePlayerKeys: Bool {
        canControl && !app.editingText && !app.showSettings && !app.showLoginSheet && app.favoriteTarget == nil
    }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于哔哩助理") { NSApp.orderFrontStandardAboutPanel(nil) }
        }
        CommandGroup(replacing: .appSettings) {
            Button("设置…") {
                showWindow()
                app.showSettings = true
            }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button("显示主窗口") { showWindow() }.keyboardShortcut("n")
            Button("搜索视频或打开视频、直播链接…") {
                showWindow()
                app.exitVideoFullScreen()
                app.focusSearch = true
            }.keyboardShortcut("f")
        }
        CommandGroup(after: .sidebar) {
            Button(hideCategories ? "显示分类栏" : "隐藏分类栏") { hideCategories.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .disabled(!browsing || app.section == .live || app.section == .messages || app.section == .online(.following))
            Toggle("紧凑视频网格", isOn: $compact)
                .disabled(!browsing || app.section == .messages || (app.section == .online(.following) && !videoMoments))
            Divider()
            Button(app.pageFullScreen ? "退出页面全屏" : "进入页面全屏") {
                app.mainWindow?.toggleFullScreen(nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .control])
            .disabled(!app.hasWindow || app.videoFullScreen)
            Button(app.videoFullScreen ? "退出视频全屏" : "进入视频全屏") {
                app.toggleVideoFullScreen(in: app.mainWindow)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!canControl || app.showSettings)
        }
        CommandMenu("浏览") {
            Button("返回") { app.back() }.keyboardShortcut("[")
                .disabled(!app.hasWindow || !app.canGoBack)
            Button("刷新") { refresh?() }.keyboardShortcut("r").disabled(refresh == nil)
            Divider()
            Button("推荐视频") { navigate(.online(.recommended)) }.keyboardShortcut("1")
            Button("我的收藏") { navigate(.account(.favorites)) }.keyboardShortcut("2")
            Button("稍后再看") { navigate(.account(.later)) }.keyboardShortcut("3")
            Button("观看历史") { navigate(.account(.history)) }.keyboardShortcut("4")
            Button("关注动态") { navigate(.online(.following)) }.keyboardShortcut("5")
            Button("直播") { navigate(.live) }.keyboardShortcut("6")
            Button("消息") { navigate(.messages) }.keyboardShortcut("7")
            Button("视频分区") { navigate(.online(.channel(1005, 0, .relevance))) }
            Button("入站必刷") { navigate(.online(.classics)) }
            Button("热门") { navigate(.online(.popular)) }
            Button("全区排行榜") { navigate(.online(.ranking(region: 0))) }
            Divider()
            Picker("动态类型", selection: $videoMoments) {
                Text("仅视频动态").tag(true)
                Text("综合动态").tag(false)
            }.disabled(!browsing || app.section != .online(.following))
        }
        CommandMenu("播放") {
            Button(playback.state?.finished == true ? "重新播放" : playback.state?.paused == false ? "暂停" : "播放") {
                playback.perform(.toggle)
            }
            .keyboardShortcut(canUsePlayerKeys ? KeyboardShortcut(.space, modifiers: []) : nil)
            .disabled(!canControl)
            Button("快退 \(backward) 秒") { playback.perform(.skip(-Double(backward))) }
                .keyboardShortcut(.leftArrow, modifiers: [.option, .command]).disabled(!onDemand)
            Button("快进 \(forward) 秒") { playback.perform(.skip(Double(forward))) }
                .keyboardShortcut(.rightArrow, modifiers: [.option, .command]).disabled(!onDemand)
            Divider()
            Button("提高音量") { playback.perform(.volume(up: true)) }
                .keyboardShortcut(canUsePlayerKeys ? KeyboardShortcut(.upArrow, modifiers: []) : nil)
                .disabled(!canUsePlayerKeys)
            Button("降低音量") { playback.perform(.volume(up: false)) }
                .keyboardShortcut(canUsePlayerKeys ? KeyboardShortcut(.downArrow, modifiers: []) : nil)
                .disabled(!canUsePlayerKeys)
            Divider()
            Button((playback.model?.muted ?? playback.live?.muted) == true ? "取消静音" : "静音") { playback.perform(.mute) }
                .keyboardShortcut("m", modifiers: [.command, .shift]).disabled(!canControl)
            Button("上一章") { playback.model?.jumpChapter(-1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .shift]).disabled(!canControl || playback.model?.chapters.isEmpty != false)
            Button("下一章") { playback.model?.jumpChapter(1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift]).disabled(!canControl || playback.model?.chapters.isEmpty != false)
            Divider()
            Button("上一分集或视频") { playback.perform(.part(-1)) }
                .disabled(!canControl || playback.model?.canNavigate(-1) != true)
            Button("下一分集或视频") { playback.perform(.part(1)) }
                .disabled(!canControl || playback.model?.canNavigate(1) != true)
            Picker("播放速度", selection: Binding(
                get: { playback.state?.speed ?? 1 }, set: { playback.perform(.speed($0)) }
            )) {
                ForEach(Preferences.rates, id: \.self) { speed in
                    Text(String(format: "%g×", speed)).tag(speed)
                }
            }.disabled(!onDemand)
            Divider()
            Button("切换弹幕") { playback.perform(.danmaku) }
                .keyboardShortcut("d", modifiers: [.command, .shift]).disabled(!canControl)
            Button("视频截图") { captureFrame?() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!canControl || captureFrame == nil || app.showSettings)
        }
    }

    private func showWindow() {
        app.showMainWindow(using: openWindow)
    }

    private func navigate(_ section: SectionPage) {
        showWindow()
        app.navigate(section)
    }
}
