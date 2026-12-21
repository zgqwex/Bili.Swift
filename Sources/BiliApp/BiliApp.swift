import AppKit
import BiliKit
import SwiftUI

@main
struct BiliSwiftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var model = AppModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        Window("哔哩助理", id: "main") {
            AppShell()
                .environmentObject(model)
                .environmentObject(model.library)
                .frame(minWidth: 940, minHeight: 620)
                .onAppear {
                    delegate.reopen = { [model, openWindow] in
                        model.showMainWindow(using: openWindow)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1480, height: 940)
        .commands { MacCommands(app: model, playback: model.nowPlaying) }
    }
}

enum SectionPage: Hashable {
    case online(VideoFeed)
    case account(Shelf)
}

@MainActor
final class AppModel: ObservableObject {
    let nowPlaying = NowPlaying()
    weak var mainWindow: NSWindow?
    @Published private(set) var hasWindow = false
    @Published var isRestoring = true

    func windowOpened(_ window: NSWindow) {
        mainWindow = window
        hasWindow = true
        pageFullScreen = window.styleMask.contains(.fullScreen)
    }

    func showMainWindow(using open: OpenWindowAction) {
        if hasWindow, let window = mainWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            open(id: "main")
            // An already hosted window can reopen behind another app without becoming key.
            if let window = mainWindow { windowOpened(window) }
        }
    }

    func windowClosed() {
        // SwiftUI can retain the same NSWindow and hosting view for the next open.
        // Keep its weak identity so the key-window notification reconnects it.
        hasWindow = false
        searchFocused = false
        focusSearch = false
        returnToWindow = false
        exitVideoFullScreen()
        pageFullScreen = false
        nowPlaying.model?.teardown()
        playingID = nil
        showSettings = false
        showLoginSheet = false
        favoriteTarget = nil
        historyTarget = nil
        libraryError = nil
    }

    @Published var showLoginSheet = false
    @Published var favoriteTarget: VideoCard?
    @Published var historyTarget: VideoCard?
    @Published var libraryError: String?
    @Published var aiInputFocused = false
    var openAISettings = false
    @Published var showSettings = false {
        didSet {
            if showSettings { exitVideoFullScreen() }
            else { openAISettings = false }
        }
    }
    @Published private(set) var playingID: String? {
        didSet { if oldValue != playingID { exitVideoFullScreen() } }
    }

    // The window may already be in a macOS full-screen Space when video mode starts.
    @Published private(set) var videoFullScreen = false
    @Published private(set) var pageFullScreen = false
    private weak var playerWindow: NSWindow?
    private var returnToWindow = false

    func toggleVideoFullScreen(in window: NSWindow?) {
        if videoFullScreen { exitVideoFullScreen(); return }
        guard playingID != nil, !showSettings, let window else { return }
        playerWindow = window
        returnToWindow = !window.styleMask.contains(.fullScreen)
        videoFullScreen = true
        window.makeFirstResponder(nil)
        if returnToWindow { window.toggleFullScreen(nil) }
    }

    func exitVideoFullScreen() {
        guard videoFullScreen else { return }
        let window = playerWindow
        let restore = returnToWindow
        videoFullScreen = false
        returnToWindow = false
        playerWindow = nil
        if restore, let window, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    func windowFullScreenChanged(_ window: NSWindow?, active: Bool) {
        guard let window, mainWindow === window else { return }
        if !active && playerWindow === window {
            returnToWindow = false
            exitVideoFullScreen()
        }
        pageFullScreen = active
    }

    @Published private(set) var section: SectionPage = .online(.recommended)
    @Published var focusSearch = false
    @Published var searchFocused = false
    @Published var query = ""
    @Published private(set) var user: BiliUser?
    @Published private(set) var library = AccountLibrary(defaults: nil)
    @Published var themeMode: ThemeMode {
        didSet {
            UserDefaults.standard.set(themeMode.rawValue, forKey: "BiliSwift.themeMode")
            NSApp.appearance = themeMode.appearance
        }
    }

    private var previous: [SectionPage] = []
    var canGoBack: Bool { showSettings || playingID != nil || !previous.isEmpty }
    var isLoggedIn: Bool { user != nil }

    init() {
        Preferences.register()
        section = StartPage(rawValue: UserDefaults.standard.string(forKey: Preferences.startup) ?? "")?.section ?? .online(.recommended)
        let saved = UserDefaults.standard.string(forKey: "BiliSwift.themeMode")
        themeMode = saved.flatMap(ThemeMode.init(rawValue:)) ?? .system
        NSApplication.shared.appearance = themeMode.appearance
        Task {
            await BiliClient.shared.restoreSession()
            updateSession()
            isRestoring = false
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--autoplay"), args.indices.contains(i + 1),
               let id = VideoLink.parse(args[i + 1]) {
                openVideo(id)
            } else if args.contains("--settings") {
                showSettings = true
            } else if !isLoggedIn && !args.contains("--guest") {
                showLoginSheet = true
            }
        }
    }

    func updateSession() {
        if user?.id != BiliClient.shared.currentUser?.id { playingID = nil }
        user = BiliClient.shared.currentUser
        favoriteTarget = nil
        historyTarget = nil
        libraryError = nil
        library = AccountLibrary(defaults: ProcessInfo.processInfo.environment["BILISWIFT_EPHEMERAL"] == "1" ? nil : .standard)
    }

    func edit(_ card: VideoCard, in shelf: Shelf) {
        guard isLoggedIn else { showLoginSheet = true; return }
        switch shelf {
        case .favorites: favoriteTarget = card
        case .history: historyTarget = card
        case .later:
            let add = !library.contains(card.id, in: .later)
            Task { [library] in
                do { try await library.setLater(card, add: add) }
                catch { if library === self.library { libraryError = error.localizedDescription } }
            }
        }
    }

    func deleteHistory(_ card: VideoCard) {
        Task { [library] in
            do { try await library.removeHistory(card) }
            catch { if library === self.library { libraryError = error.localizedDescription } }
        }
    }

    func navigate(_ destination: SectionPage) {
        showSettings = false
        playingID = nil
        if section != destination {
            previous = Array((previous + [section]).suffix(30))
            section = destination
        }
        syncSearch()
    }

    func search() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        if let id = VideoLink.parse(term) {
            openVideo(id)
            syncSearch()
        } else {
            let order = SearchOrder(rawValue: UserDefaults.standard.string(forKey: Preferences.search) ?? "") ?? .relevance
            navigate(.online(.search(term, order)))
        }
    }

    private func syncSearch() {
        if case .online(.search(let term, _)) = section { query = term }
        else { query = "" }
    }

    func openVideo(_ bvid: String) {
        showSettings = false
        playingID = bvid
    }

    func back() {
        if videoFullScreen { exitVideoFullScreen(); return }
        if showSettings { showSettings = false; return }
        if playingID != nil {
            playingID = nil
        } else if let last = previous.popLast() {
            section = last
        }
        syncSearch()
    }

    func logout() {
        Task {
            await BiliClient.shared.logout()
            updateSession()
        }
    }
}
