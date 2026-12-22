import BiliKit
import SwiftUI

@MainActor
final class LiveDirectory: ObservableObject {
    enum Tab: String, CaseIterable {
        case recommended = "推荐直播", following = "关注开播", areas = "直播分区"
    }

    @Published var tab = Tab.recommended
    @Published var parent = 0 { didSet { child = 0 } }
    @Published var child = 0
    @Published var newest = false
    @Published private(set) var areas: [LiveArea] = []
    @Published private(set) var rooms: [LiveRoom] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var more = false
    @Published private(set) var reload = UUID()
    @Published private(set) var loadedFeed: LiveFeed?
    private var request = UUID()
    private var page = 1

    var feed: LiveFeed {
        switch tab {
        case .recommended: .recommended
        case .following: .following
        case .areas: .area(parent: parent, child: child, newest: newest)
        }
    }

    func refresh() { reload = UUID() }

    func loadAreas() async {
        guard areas.isEmpty, let data = try? await BiliClient.shared.liveAreas(), !Task.isCancelled else { return }
        areas = data
    }

    func load(_ target: LiveFeed, reset: Bool) async {
        guard target == feed, !Task.isCancelled,
              reset || (loadedFeed == target && !loading && more) else { return }
        let key = UUID()
        request = key
        if reset {
            rooms = []
            loadedFeed = target
            more = false
            page = 1
        }
        loading = true
        error = nil
        defer { if key == request { loading = false } }
        do {
            var seen = Set(rooms.map(\.id))
            let startCount = rooms.count
            // Fill the first screen without waiting for a scroll. Bound retries on repeated batches.
            let minimum = target == .recommended && reset ? 36 : 1
            for _ in 0..<(target == .recommended ? 4 : 1) {
                let result = try await BiliClient.shared.liveRooms(target, page: page)
                guard !Task.isCancelled, key == request, target == feed else { return }
                page += 1
                rooms += result.rooms.filter { seen.insert($0.id).inserted }
                more = result.more
                if !more || rooms.count - startCount >= minimum { break }
            }
            if rooms.count == startCount { more = false }
        } catch {
            if !Task.isCancelled, key == request, target == feed { self.error = error.localizedDescription }
        }
    }
}

struct LiveDirectoryView: View {
    @ObservedObject var model: LiveDirectory
    @EnvironmentObject private var app: AppModel
    @AppStorage("BiliSwift.compactGrid") private var compact = false
    @AppStorage(Preferences.manualPaging) private var manualPaging = false
    @State private var room = ""
    @FocusState private var enteringRoom: Bool

    private var enteredID: Int64? {
        let text = room.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.allSatisfy(\.isNumber), let id = Int64(text), id > 0 { return id }
        return LiveLink.roomID(text)
    }

    var body: some View {
        let target = model.feed
        VStack(spacing: 0) {
            filters
            if model.tab == .following && !app.isLoggedIn {
                ContentUnavailableView {
                    Label("登录后查看关注的主播", systemImage: "person.2")
                } actions: {
                    Button("扫码登录") { app.showLoginSheet = true }
                }
            } else {
                results(target)
                    .task(id: model.reload) { await model.load(target, reset: true) }
                    .id(target)
            }
        }
    }

    private var filters: some View {
        HStack(spacing: 10) {
            if model.tab == .areas {
                Picker("分区", selection: $model.parent) {
                    Text("全部分区").tag(0)
                    ForEach(model.areas) { area in Text(area.name).tag(area.id) }
                }.labelsHidden().frame(width: 128)
                if let area = model.areas.first(where: { $0.id == model.parent }) {
                    Picker("子分区", selection: $model.child) {
                        Text("全部子分区").tag(0)
                        ForEach(area.children) { child in Text(child.name).tag(child.id) }
                    }.labelsHidden().frame(width: 158)
                }
                Picker("排序", selection: $model.newest) {
                    Text("热门").tag(false)
                    Text("最新开播").tag(true)
                }.labelsHidden().frame(width: 106)
                if model.areas.isEmpty {
                    Button("重载分区") { Task { await model.loadAreas() } }
                }
            } else {
                Label(model.tab == .following ? "我关注的主播" : "为你推荐",
                      systemImage: "waveform").font(Theme.title(13)).foregroundStyle(Theme.accentBlue)
            }
            if model.tab != .areas, model.loadedFeed == model.feed, !model.rooms.isEmpty {
                Text("已加载 \(model.rooms.count) 个直播间").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            TextField("房间号或直播链接", text: $room)
                .textFieldStyle(.roundedBorder).frame(width: 182)
                .focused($enteringRoom)
                .onSubmit { enter() }
                .onChange(of: app.playback) { enteringRoom = false }
            Button("进入直播间") { enter() }.disabled(enteredID == nil)
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 4)
        .task(id: model.tab) { if model.tab == .areas { await model.loadAreas() } }
    }

    private func enter() {
        if let id = enteredID { app.openLive(id); room = "" }
    }

    @ViewBuilder private func results(_ target: LiveFeed) -> some View {
        if model.loadedFeed != target || model.rooms.isEmpty {
            if model.loadedFeed != target || model.loading {
                ProgressView("正在获取直播间…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label(model.error ?? (model.tab == .following ? "关注的主播暂未开播" : "暂无直播"),
                          systemImage: "dot.radiowaves.left.and.right")
                } actions: {
                    Button("重新加载") { model.refresh() }
                }
            }
        } else {
            let gap: CGFloat = compact ? 12 : 18
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 188 : 246), spacing: gap)], spacing: gap) {
                    ForEach(model.rooms) { room in
                        LiveCard(room: room)
                            .background {
                                if model.rooms.last?.id == room.id, !manualPaging, model.more, !model.loading,
                                   model.error == nil, app.playback == nil, !app.showSettings {
                                    Color.clear.onAppear { Task { await model.load(target, reset: false) } }
                                }
                            }
                    }
                }.padding(gap)
                if let error = model.error { Text(error).foregroundStyle(.secondary) }
                if model.loading { ProgressView().controlSize(.small).padding(.bottom) }
                else if model.more {
                    Button(model.error == nil ? "加载更多" : "重试") {
                        Task { await model.load(target, reset: false) }
                    }.padding(.bottom)
                }
            }
        }
    }
}

private struct LiveCard: View {
    let room: LiveRoom
    @EnvironmentObject private var app: AppModel
    @State private var hover = false

    var body: some View {
        Button { app.openLive(room.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Theme.controlBackground.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: room.cover) { image in image.resizable().scaledToFill() }
                            placeholder: { Image(systemName: "video").font(.title2).foregroundStyle(.secondary) }
                    }.clipped()
                    .overlay(alignment: .topLeading) {
                        Label("直播中", systemImage: "waveform").font(.caption.bold())
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .foregroundStyle(.white).background(Color(red: 0.82, green: 0.11, blue: 0.32), in: Capsule())
                            .padding(9)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if room.popularity > 0 {
                            Label(TextFormat.count(room.popularity), systemImage: "flame.fill")
                                .font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 3)
                                .foregroundStyle(.white).background(.black.opacity(0.68), in: Capsule()).padding(8)
                                .help("人气 \(room.popularity)")
                        }
                    }
                VStack(alignment: .leading, spacing: 8) {
                    Text(room.title.isEmpty ? "\(room.name) 的直播间" : room.title)
                        .font(Theme.title(14)).lineLimit(1).foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        CreatorAvatar(url: room.avatar, size: 22)
                        Text(room.name)
                        Spacer(minLength: 3)
                        Text(room.area).font(.caption)
                    }.font(Theme.body(12)).lineLimit(1).foregroundStyle(Theme.textSecondary)
                }.padding(11)
            }
            .background(hover ? Theme.cardHover : Theme.cardBackground)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(hover ? Theme.accentBlue : Theme.border))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help("进入直播间 · \(room.title)")
        .contextMenu {
            Button("进入直播间") { app.openLive(room.id) }
            Link("在浏览器中打开", destination: room.url)
            ShareLink(item: room.url)
        }
    }
}
