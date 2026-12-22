import SwiftUI
import BiliKit

struct QueuePanel: View {
    @ObservedObject var model: DetailModel
    @AppStorage("BiliSwift.continueRelated") private var continueRelated = false
    @State private var tab = 0

    var body: some View {
        let groups = [model.queue, model.detail?.season, VideoQueue("相关推荐", videos: model.related)].compactMap { $0 }
        let list = groups[min(tab, groups.count - 1)]
        VStack(alignment: .leading, spacing: 10) {
            if groups.count > 1 {
                Picker("列表", selection: $tab) {
                    if model.queue != nil { Text("当前队列").tag(0) }
                    if model.detail?.season != nil { Text("合集").tag(groups.count - 2) }
                    Text("相关推荐").tag(groups.count - 1)
                }.labelsHidden().pickerStyle(.segmented)
            }
            Text(list.title).font(.headline).lineLimit(2)
            Toggle("播完后继续推荐", isOn: $continueRelated).toggleStyle(.switch).controlSize(.small)
            if list.videos.isEmpty {
                if let error = model.relatedError {
                    Text(error)
                    Button("重试") { Task { await model.loadRelated() } }
                } else { Text("暂无相关推荐").foregroundStyle(.secondary) }
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(list.videos) { video in
                            let active = video.id == model.bvid
                            Button { model.play(video, in: list) } label: {
                                HStack {
                                    AsyncImage(url: video.coverURL) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: { Color.secondary.opacity(0.12) }
                                    .frame(width: 90, height: 52).clipped().cornerRadius(6)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(video.title).lineLimit(2).multilineTextAlignment(.leading)
                                        Text(active ? "正在播放" : video.authorName + "  " + video.durationText)
                                            .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }.padding(6).background(active ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(video.id)
                        }
                    }
                }.onAppear { reader.scrollTo(model.bvid, anchor: .center) }.id(tab)
            }
        }.padding(12)
    }
}
