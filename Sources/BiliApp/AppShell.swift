import BiliKit
import SwiftUI

struct AppShell: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: AccountLibrary
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("BiliSwift.hideCategories") private var hideCategories = false

    var body: some View {
        VStack(spacing: 0) {
            if !app.videoFullScreen {
                TopBar(hideCategories: $hideCategories)
                    .frame(height: 56).zIndex(2)
            }
            HStack(spacing: 0) {
                if !app.videoFullScreen { IconSidebar(overview: app.overview).frame(width: 74) }
                ZStack {
                    if !app.isRestoring {
                        // Keep the grid mounted so going back restores the precise scroll position.
                        HomeView(hideCategories: hideCategories)
                            .id(ObjectIdentifier(library))
                            .opacity(app.playback == nil && !app.showSettings ? 1 : 0)
                            .allowsHitTesting(app.playback == nil && !app.showSettings)
                            .accessibilityHidden(app.playback != nil || app.showSettings)
                            .disabled(app.showSettings)
                        if let playback = app.playback {
                            Group {
                                switch playback {
                                case .video(let id):
                                    DetailView(bvid: id, app: app)
                                        .id(id + (app.privatePlay ? "-private" : ""))
                                case .live(let room):
                                    LiveRoomView(roomID: room).id(room)
                                }
                            }
                                .opacity(app.showSettings ? 0 : 1)
                                .allowsHitTesting(!app.showSettings)
                                .accessibilityHidden(app.showSettings)
                                .disabled(app.showSettings)
                        }
                        if app.showSettings { SettingsView() }
                    } else {
                        ProgressView("正在恢复会话…")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.windowBackground)
                .clipShape(.rect(topLeadingRadius: app.videoFullScreen ? 0 : 14))
                .overlay {
                    if !app.videoFullScreen {
                        UnevenRoundedRectangle(topLeadingRadius: 14).stroke(Theme.border, lineWidth: 0.6)
                    }
                }
            }
        }
        .background {
            if reduceTransparency { Theme.windowBackground } else { Rectangle().fill(.regularMaterial) }
        }
        .ignoresSafeArea(.container, edges: app.videoFullScreen ? .all : .top)
        .background(MainWindowReader(app: app))
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if let window = note.object as? NSPanel, window === app.miniWindow { app.miniWindow = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
            if let window = $0.object as? NSWindow, app.mainWindow === window, !app.hasWindow {
                app.windowOpened(window)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
            if let window = $0.object as? NSWindow, app.mainWindow === window { app.windowClosed() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) {
            app.windowFullScreenChanged($0.object as? NSWindow, active: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) {
            app.windowFullScreenChanged($0.object as? NSWindow, active: false)
        }
        .sheet(isPresented: $app.showLoginSheet) { LoginView() }
        .sheet(item: $app.favoriteTarget) { card in
            FavoritePicker(card: card).environmentObject(library)
        }
        .task(id: ObjectIdentifier(app.overview)) { await app.overview.refresh(includeCounts: false) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if app.isLoggedIn && app.hasWindow { Task { await app.overview.refreshUnread() } }
        }
        .task(id: ObjectIdentifier(library)) { await library.preloadLater() }
        .alert("从 B 站观看历史中删除这条记录？", isPresented: Binding(
            get: { app.historyTarget != nil }, set: { if !$0 { app.historyTarget = nil } }
        ), presenting: app.historyTarget) { card in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { app.deleteHistory(card) }
        } message: { card in
            Text("《\(card.title)》的观看记录会从该账号的所有设备上移除。")
        }
        .alert("B 站操作失败", isPresented: Binding(
            get: { app.libraryError != nil }, set: { if !$0 { app.libraryError = nil } }
        )) { Button("好") {} } message: { Text(app.libraryError ?? "") }
    }
}

extension Shelf {
    var icon: String {
        switch self {
        case .favorites: "star"
        case .later: "clock.badge.checkmark"
        case .history: "clock.arrow.circlepath"
        }
    }
}

/// Resign the field editor without eating the click destined for another control.
struct EditingBoundary: NSViewRepresentable {
    let dismiss: () -> Void

    func makeNSView(context: Context) -> Monitor {
        let view = Monitor()
        view.dismiss = dismiss
        view.start()
        return view
    }

    func updateNSView(_ view: Monitor, context: Context) { view.dismiss = dismiss }
    static func dismantleNSView(_ view: Monitor, coordinator: ()) { view.stop() }

    final class Monitor: NSView {
        var dismiss: (() -> Void)?
        private var token: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func start() {
            token = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
                guard let self, let window, window === event.window else { return event }
                if event.type == .keyDown {
                    guard event.keyCode == 53, (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
                } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
                    return event
                }
                dismiss?()
                window.makeFirstResponder(nil)
                return event.type == .keyDown ? nil : event
            }
        }

        func stop() {
            if let token { NSEvent.removeMonitor(token) }
            token = nil
            dismiss = nil
        }
    }
}

private struct TopBar: View {
    @EnvironmentObject private var app: AppModel
    @Binding var hideCategories: Bool
    @FocusState private var focused: Bool
    @AppStorage(Preferences.hideTop) private var hideTop = false

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                if app.canGoBack {
                    Button { app.back() } label: {
                        Image(systemName: "chevron.left").frame(width: 22, height: 30)
                    }
                    .help("返回  ⌘[")
                }
                Button { app.navigate(.online(.recommended)) } label: {
                    HStack(spacing: 8) {
                        TVMark().frame(width: 26, height: 26)
                        Text("哔哩助理").font(.system(size: 14, weight: .semibold))
                    }
                }
                .help("流行视频  ⌘1")
            }
            if !hideTop {
                HStack(spacing: 2) {
                    ForEach(Shelf.allCases) { shelf in
                        Button { app.navigate(.account(shelf)) } label: {
                            Image(systemName: shelf.icon)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(!app.showSettings && app.section == .account(shelf) ? Theme.accentBlue : Theme.textPrimary)
                                .frame(width: 36, height: 32)
                                .contentShape(Rectangle())
                        }
                        .help(shelf.rawValue)
                        .accessibilityLabel(shelf.rawValue)
                    }
                }
                .padding(2)
                .chrome(18)
            }
            Spacer(minLength: 0)
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索视频或粘贴 BV 号、视频或直播链接", text: $app.query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { app.search(); focused = false }
                    .onExitCommand { focused = false; app.query = "" }
                if !app.query.isEmpty {
                    Button { app.query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                } else if !focused {
                    Text("⌘F").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 255, maxWidth: 530, minHeight: 34)
            .chrome(17)
            .overlay(Capsule().strokeBorder(focused ? Theme.accentBlue : .clear, lineWidth: 1.5))
            .overlay(alignment: .top) {
                if focused {
                    SearchHints(term: app.query) { hint in
                        app.query = hint
                        app.search()
                        focused = false
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(EditingBoundary { focused = false })
                }
            }
            .zIndex(2)
            .onChange(of: app.focusSearch, initial: true) { _, requested in
                if requested {
                    focused = true
                    app.focusSearch = false
                }
            }
            .onChange(of: focused) { _, value in app.searchFocused = value }
            .onDisappear { app.searchFocused = false }
            .onChange(of: app.showSettings) { focused = false }
            .onChange(of: app.playback) { focused = false }
            Spacer(minLength: 0)
            Button { hideCategories.toggle() } label: {
                Image(systemName: "sidebar.left").font(.system(size: 16)).frame(width: 30, height: 32)
            }
            .disabled(app.showSettings || app.playback != nil || app.section == .live || app.section == .messages || app.section == .online(.following))
            .help(hideCategories ? "展开分类" : "收起分类")

            if let user = app.user {
                AccountButton(user: user, overview: app.overview)
                    .id(ObjectIdentifier(app.overview))
            } else {
                Button { app.showLoginSheet = true } label: {
                    Label("登录", systemImage: "person.crop.circle").font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 31)
                        .chrome(16, interactive: true)
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 86)
        .padding(.trailing, 20)
    }
}

// The circle owns the layout. The downloaded image never supplies the intrinsic
// size of a native menu item, even while switching accounts.
struct AccountAvatar: View {
    let url: URL?
    var size: CGFloat = 32

    var body: some View {
        Circle()
            .fill(.quaternary)
            .frame(width: size, height: size)
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
                }
            }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.primary.opacity(0.10), lineWidth: 0.5))
    }
}

struct TVMark: View {
    private static let mark: NSImage = {
        var bundle = Bundle.main
        #if SWIFT_PACKAGE
        if bundle.bundleURL.pathExtension != "app" { bundle = .module }
        #endif
        guard let file = bundle.url(forResource: "BiliCopilotMark", withExtension: "png"),
              let image = NSImage(contentsOf: file) else { return NSApp.applicationIconImage }
        return image
    }()

    var body: some View {
        Image(nsImage: Self.mark).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true)
    }
}

private struct IconSidebar: View {
    @ObservedObject var overview: AccountOverview
    @AppStorage(Preferences.hiddenNav) private var hiddenNav = 0
    @EnvironmentObject private var app: AppModel

    var body: some View {
        VStack(spacing: 5) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(SidebarItem.allCases) { item in
                        if hiddenNav & item.rawValue == 0 {
                            if let feed = item.feed {
                                nav(item.label.name, item.label.icon, feed)
                            } else if item == .live {
                                Button { app.navigate(.live) } label: {
                                    RailLabel(name: item.label.name, icon: item.label.icon,
                                              active: app.section == .live && !app.showSettings)
                                }.help("直播  ⌘6")
                            } else {
                                web(item.label.name, item.label.icon, "https://www.bilibili.com/read/home")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Divider().padding(.horizontal, 10)
            Button { app.navigate(.messages) } label: {
                RailLabel(name: "消息", icon: "bubble.left", active: app.section == .messages && !app.showSettings,
                          unread: overview.hasUnread)
            }
            .accessibilityLabel(overview.hasUnread ? "消息，有未读消息" : "消息")
            .help("消息  ⌘7")
            Button { app.showSettings.toggle() } label: {
                RailLabel(name: "设置", icon: "gearshape", active: app.showSettings)
            }
            .help("设置  ⌘,")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
    }

    private func nav(_ name: String, _ icon: String, _ feed: VideoFeed) -> some View {
        let active: Bool
        switch app.section {
        case .online(.channel):
            if case .channel = feed { active = true } else { active = false }
        case .online(.following), .online(.ranking(region: 1005)), .online(.ranking(region: 1001)):
            active = app.section == .online(feed)
        case .online: active = feed == .recommended
        case .account, .live, .messages: active = false
        }
        return Button { app.navigate(.online(feed)) } label: {
            RailLabel(name: name, icon: icon, active: active && !app.showSettings)
        }
        .help(name)
    }

    private var externalArrow: some View {
        Image(systemName: "arrow.up.right").font(.system(size: 8)).foregroundStyle(.secondary)
            .padding(6).accessibilityHidden(true)
    }

    private func web(_ name: String, _ icon: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            RailLabel(name: name, icon: icon)
                .overlay(alignment: .topTrailing) { externalArrow }
        }
        .help("在浏览器中打开\(name)")
    }
}

private struct RailLabel: View {
    let name: String
    let icon: String
    var active = false
    var unread = false
    @State private var hover = false
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium))
                .overlay(alignment: .topTrailing) {
                    if unread {
                        Circle().fill(.red).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Theme.windowBackground, lineWidth: 1.5))
                            .offset(x: 3, y: -3).accessibilityHidden(true)
                    }
                }
            Text(name).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(active ? Theme.accentBlue : Theme.textSecondary)
        .frame(width: 64, height: 58)
        .background {
            if active {
                Color.clear.chrome(16, selected: true, interactive: true)
            } else if hover {
                RoundedRectangle(cornerRadius: 16).fill(.primary.opacity(0.055))
            }
        }
        .overlay(alignment: .leading) {
            if active { Capsule().fill(Theme.accentBlue).frame(width: 3, height: 23) }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}
