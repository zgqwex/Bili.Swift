import BiliKit
import BiliPlayer
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @State private var tab: Tab = .app

    private enum Tab: String, CaseIterable {
        case app = "应用"
        case ai = "AI 服务"
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    Label("设置", systemImage: "gearshape").font(Theme.title(16))
                    Spacer()
                    Button(app.playingID == nil ? "完成" : "返回播放") { app.back() }
                        .keyboardShortcut(.cancelAction)
                }
                HStack(spacing: 26) {
                    ForEach(Tab.allCases, id: \.self) { item in
                        Button { tab = item } label: {
                            VStack(spacing: 7) {
                                Text(item.rawValue).font(.system(size: 14, weight: tab == item ? .semibold : .regular))
                                Capsule().fill(tab == item ? Theme.accentBlue : Color.clear).frame(width: 24, height: 3)
                            }
                            .padding(.top, 9)
                            .foregroundStyle(tab == item ? Theme.textPrimary : Theme.textSecondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(tab == item ? .isSelected : [])
                    }
                }
            }
            .frame(height: 58).padding(.horizontal, 20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    switch tab {
                    case .app:
                        PlayerSettings()
                        GeneralSettings()
                        AboutSettings()
                    case .ai:
                        AISettings()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 26)
            }
            .id(tab)
        }
        .background(Theme.windowBackground)
        .foregroundStyle(Theme.textPrimary)
        .tint(Theme.accentBlue)
        .onAppear { if app.openAISettings { tab = .ai } }
    }
}

struct SettingHeading: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(Theme.title(14)).padding(.top, 14).padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingCard<Content: View>: View {
    let icon: String
    let title: String
    let description: String
    let content: Content

    init(_ icon: String, _ title: String, _ description: String, @ViewBuilder content: () -> Content) {
        self.icon = icon
        self.title = title
        self.description = description
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: icon).font(.system(size: 18)).frame(width: 26)
                .foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium))
                if !description.isEmpty {
                    Text(description).font(Theme.caption(12)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            content
        }
        .padding(.horizontal, 17).padding(.vertical, 11).frame(minHeight: 64)
        .contentShape(Rectangle())
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border, lineWidth: 0.6))
    }
}

struct SettingGroup<Content: View>: View {
    let icon: String
    let title: String
    let description: String
    let summary: String
    @ViewBuilder let content: () -> Content
    @State private var expanded = false
    @State private var hover = false

    init(_ icon: String, _ title: String, _ description: String, summary: String = "",
         @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.title = title
        self.description = description
        self.summary = summary
        self.content = content
    }

    var body: some View {
        VStack(spacing: 2) {
            Button { expanded.toggle() } label: {
                SettingCard(icon, title, description) {
                    if !summary.isEmpty {
                        Text(summary).font(.callout).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: 26, height: 26)
                        .background(hover ? Theme.controlBackground : .clear, in: Circle())
                }
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .accessibilityValue(expanded ? "已展开" : "已折叠")
            if expanded {
                VStack(spacing: 0) { content() }
                    .padding(.horizontal, 18)
                    .background(Theme.cardBackground.opacity(0.74), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border, lineWidth: 0.6))
            }
        }
    }
}

struct SettingRow<Control: View>: View {
    let label: String
    let hint: String
    let control: Control
    init(_ label: String, _ hint: String = "", @ViewBuilder control: () -> Control) {
        self.label = label
        self.hint = hint
        self.control = control()
    }
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(Theme.body(13))
                if !hint.isEmpty {
                    Text(hint).font(Theme.caption(11.5)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control.labelsHidden().toggleStyle(.switch).controlSize(.small)
                .accessibilityLabel(label)
        }
        .padding(.leading, 40).padding(.vertical, 10).frame(minHeight: 48)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 40) }
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage("BiliSwift.classicAppearance") private var classic = false
    @AppStorage("BiliSwift.compactGrid") private var compact = false
    @AppStorage("BiliSwift.hideCategories") private var hideCategories = false
    @AppStorage(Preferences.quitOnClose) private var quitOnClose = false
    @AppStorage(Preferences.hideTop) private var hideTop = false
    @AppStorage(Preferences.hiddenNav) private var hidden = 0
    @AppStorage(Preferences.manualPaging) private var manualPaging = false
    @AppStorage(Preferences.startup) private var startup = StartPage.recommended
    @AppStorage(Preferences.search) private var order = SearchOrder.relevance
    @State private var cacheBytes = URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage

    var body: some View {
        SettingHeading("常规")
        SettingCard("circle.lefthalf.filled", "应用主题", "选择浅色、深色或跟随 macOS 外观。") {
            Picker("应用主题", selection: $app.themeMode) {
                ForEach(ThemeMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 240)
        }
        SettingCard("macwindow", "关闭主窗口时退出应用",
                    "关闭窗口会保存进度并停止播放。关闭此选项时，点按 Dock 图标或按 ⌘N 可重新打开主窗口。") {
            Toggle("关闭主窗口时退出应用", isOn: $quitOnClose).labelsHidden().toggleStyle(.switch)
        }
        SettingGroup("rectangle.3.group", "界面布局", "调整顶部快捷入口、分类栏和视频卡片密度。") {
            if #available(macOS 26, *) {
                SettingRow("导航材质", "系统开启降低透明度时使用实色。") {
                    Picker("导航材质", selection: $classic) {
                        Text("液态玻璃").tag(false)
                        Text("经典材质").tag(true)
                    }.frame(width: 145)
                }
            }
            SettingRow("显示顶部快捷入口", "收藏、稍后再看和历史仍可用 ⌘2 至 ⌘4 打开。") {
                Toggle("顶部快捷入口", isOn: $hideTop.inverted)
            }
            SettingRow("显示分类栏", "可用 ⌃⌘S 切换。") { Toggle("显示分类栏", isOn: $hideCategories.inverted) }
            SettingRow("紧凑视频网格") { Toggle("紧凑视频网格", isOn: $compact) }
        }
        SettingGroup("sidebar.left", "侧边导航", "选择启动页面和左侧显示的入口。", summary: "启动时打开\(startup.rawValue)") {
            SettingRow("启动页面") {
                Picker("启动页面", selection: $startup) {
                    ForEach(StartPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(width: 150)
            }
            ForEach(SidebarItem.allCases) { item in
                SettingRow(item.label.name) {
                    Toggle(item.label.name, isOn: Binding(
                        get: { hidden & item.rawValue == 0 },
                        set: { visible in
                            if visible { hidden &= ~item.rawValue } else { hidden |= item.rawValue }
                        }))
                }
            }
            HStack { Spacer(); Button("显示全部入口") { hidden = 0 }.disabled(hidden == 0) }.padding(.vertical, 12)
        }
        SettingGroup("magnifyingglass", "浏览与搜索", "设置列表翻页方式和新搜索的排序规则。") {
            SettingRow("滚动到底部时自动加载更多") { Toggle("自动翻页", isOn: $manualPaging.inverted) }
            SettingRow("默认搜索排序") {
                Picker("默认搜索排序", selection: $order) {
                    Text("综合").tag(SearchOrder.relevance)
                    Text("最多播放").tag(SearchOrder.plays)
                    Text("最新发布").tag(SearchOrder.newest)
                }.frame(width: 150)
            }
        }
        SettingCard("internaldrive", "网络缓存", "仅清理应用的共享 HTTP 缓存，保留登录状态和观看记录。") {
            Text(cacheBytes == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: Int64(cacheBytes), countStyle: .file))
                .font(.caption).foregroundStyle(.secondary)
            Button("清理缓存") {
                URLCache.shared.removeAllCachedResponses()
                cacheBytes = URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage
            }.disabled(cacheBytes == 0)
        }
    }
}

extension Binding where Value == Bool {
    var inverted: Binding<Bool> {
        Binding(get: { !wrappedValue }, set: { wrappedValue = !$0 })
    }
}

private struct AboutSettings: View {
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.11"
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "11"

    var body: some View {
        SettingHeading("关于此应用")
        SettingCard("play.tv", "哔哩助理 · Bili.Swift", "版本 \(version)（\(build)）  ·  参考 Bili.Copilot 的独立 macOS 客户端") {
            Link("原项目主页", destination: URL(string: "https://github.com/Richasy/Bili.Copilot")!)
            Link("哔哩哔哩", destination: URL(string: "https://www.bilibili.com")!)
        }
    }
}
