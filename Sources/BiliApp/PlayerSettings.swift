import BiliKit
import BiliPlayer
import SwiftUI

struct PlayerSettings: View {
    @AppStorage(Preferences.speed) private var rate = 1.0
    @AppStorage(Preferences.volume) private var volume = 100.0
    @AppStorage(Preferences.forward) private var forward = 10
    @AppStorage(Preferences.backward) private var backward = 10
    @AppStorage(Preferences.codec) private var codec = VideoCodec.automatic
    @AppStorage(Preferences.quality) private var quality = 0
    @AppStorage("BiliSwift.useSystemPlayer") private var systemPlayer = false
    @AppStorage("BiliSwift.resume") private var resume = true
    @AppStorage("BiliSwift.continueRelated") private var continueRelated = false
    @AppStorage(Preferences.nextPart) private var nextPart = false
    @AppStorage(Preferences.hideInspector) private var hideInspector = false
    @AppStorage(Preferences.newestComments) private var newestComments = false
    @AppStorage(Preferences.softwareDecoding) private var softwareDecoding = false
    @AppStorage(Preferences.cache) private var cache = 256
    @AppStorage(Preferences.backCache) private var backCache = 64
    @AppStorage(Preferences.screenshot) private var screenshot = FrameAction.clipboard
    @AppStorage(Preferences.danmaku) private var danmaku = true
    @AppStorage(Preferences.area) private var area = 1.0
    @AppStorage("BiliSwift.dmOpacity") private var opacity = 0.9
    @AppStorage("BiliSwift.dmScale") private var scale = 1.0

    private var mpv: Bool { MPVEngine.isAvailable && !systemPlayer }

    private var playbackVolume: Double {
        min(max(0, volume.rounded()), mpv ? PlaybackVolume.boostMax : PlaybackVolume.normalMax)
    }

    var body: some View {
        SettingHeading("播放器")
        controls
        behavior
        mpvSettings
        SettingCard("camera", "视频截图", "播放时按 ⇧⌘S 截取当前画面，不包含弹幕和控制条。") {
            Picker("截图后", selection: $screenshot) {
                ForEach(FrameAction.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().frame(width: 162)
        }
        danmakuSettings
    }

    private var controls: some View {
        SettingGroup("play.circle", "播放控制", "设置播放倍速、播放音量和快进快退的步长。",
                     summary: "\(String(format: "%g", rate))×  ·  \(Int(playbackVolume))%") {
            SettingRow("默认倍速", "打开新视频时使用。") {
                Picker("默认倍速", selection: $rate) {
                    ForEach(Preferences.rates, id: \.self) { Text("\($0, specifier: "%g")×").tag($0) }
                }.frame(width: 145)
            }
            SettingRow("播放音量", "自动记忆音量。播放时按 ↑ ↓ 调节，mpv 满格后再按 ↑ 可增益至 150%。") {
                HStack {
                    Slider(value: Binding(get: { min(playbackVolume, PlaybackVolume.normalMax) }, set: { volume = $0.rounded() }),
                           in: 0...PlaybackVolume.normalMax)
                        .frame(width: 155).accessibilityLabel("播放音量")
                    Text("\(Int(playbackVolume))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                }
            }
            SettingRow("快进步长", "按 ⌥⌘→ 快进。") { seconds($forward, "快进") }
            SettingRow("快退步长", "按 ⌥⌘← 快退。") { seconds($backward, "快退") }
        }
    }

    private var behavior: some View {
        SettingGroup("play.rectangle.on.rectangle", "播放行为", "选择播放器、首选画质和续播方式。", summary: mpv ? "mpv" : "AVPlayer") {
            SettingRow("播放器", MPVEngine.isAvailable ? "自动模式优先使用 mpv，起播失败时尝试系统播放器。下次打开视频时生效。" : "当前设备使用系统播放器。内置 mpv 需要 Apple 芯片和 macOS 27.2 或更高版本。") {
                if MPVEngine.isAvailable {
                    Picker("播放器", selection: $systemPlayer) {
                        Text("自动").tag(false)
                        Text("系统播放器").tag(true)
                    }.frame(width: 145)
                } else { Text("AVPlayer").foregroundStyle(.secondary) }
            }
            SettingRow("首选画质", "下次打开视频时生效。可用画质取决于账号、片源和播放器。") {
                Picker("首选画质", selection: $quality) {
                    Text("自动").tag(0)
                    Text("4K").tag(120)
                    Text("1080P 60 帧").tag(116)
                    Text("1080P").tag(80)
                    Text("720P").tag(64)
                    Text("480P").tag(32)
                    Text("360P").tag(16)
                }.frame(width: 145)
            }
            SettingRow("按上次播放位置自动续播") { Toggle("续播", isOn: $resume) }
            SettingRow("自动播放下一集", "优先播放下一个分 P，也适用于投稿合集。手动开启的播放列表会连续播放。") { Toggle("自动连播", isOn: $nextPart) }
            SettingRow("播完后继续推荐", "列表结束或单个视频播完时，自动播放相关推荐。") {
                Toggle("继续推荐", isOn: $continueRelated)
            }
            SettingRow("打开视频时显示右侧栏") { Toggle("显示右侧栏", isOn: $hideInspector.inverted) }
            SettingRow("默认评论排序") {
                Picker("默认评论排序", selection: $newestComments) {
                    Text("按热度").tag(false)
                    Text("按时间").tag(true)
                }.frame(width: 145)
            }
        }
    }

    private var mpvSettings: some View {
        SettingGroup("slider.horizontal.3", "mpv 附加设置", "调整视频编码、硬件解码与缓存。下次用 mpv 打开视频时生效。",
                     summary: mpv ? (softwareDecoding ? "软件解码" : "VideoToolbox") : "未使用") {
            SettingRow("首选视频编码", "在相同画质下优先选择，缺少对应编码时自动回退。") {
                Picker("首选视频编码", selection: $codec) {
                    ForEach(VideoCodec.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(width: 145)
            }
            SettingRow("使用 VideoToolbox 硬件解码") { Toggle("硬件解码", isOn: $softwareDecoding.inverted) }
            SettingRow("最大预读缓存") { memory($cache, [64, 128, 256, 512]) }
            SettingRow("最大回退缓存") { memory($backCache, [16, 32, 64, 128]) }
        }
        .disabled(!mpv)
    }

    private var danmakuSettings: some View {
        SettingGroup("text.bubble", "弹幕", "设置默认开关、显示区域、字号和不透明度。",
                     summary: danmaku ? "默认开启" : "默认关闭") {
            SettingRow("打开视频时显示弹幕") { Toggle("默认显示弹幕", isOn: $danmaku) }
            SettingRow("显示区域", "从画面顶部开始，预留底部控制条。") {
                Picker("显示区域", selection: $area) {
                    Text("四分之一屏").tag(0.25)
                    Text("半屏").tag(0.5)
                    Text("四分之三屏").tag(0.75)
                    Text("全屏").tag(1.0)
                }.frame(width: 145)
            }
            SettingRow("字号缩放") { percent($scale, in: 0.6...1.5, step: 0.1) }
            SettingRow("不透明度") { percent($opacity, in: 0.2...1, step: 0.05) }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [.indigo, .black.opacity(0.9)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                Text("弹幕预览  ( •̀ ω •́ )✧")
                    .font(.system(size: 20 * scale, weight: .semibold))
                    .foregroundStyle(.white).shadow(color: .black, radius: 1, y: 1).opacity(opacity)
                    .frame(maxWidth: .infinity).padding(.top, 8)
            }
            .frame(height: 72).padding(.leading, 40).padding(.vertical, 12)
        }
    }

    private func seconds(_ value: Binding<Int>, _ title: String) -> some View {
        Picker(title, selection: value) {
            ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) 秒").tag($0) }
        }.frame(width: 145)
    }

    private func memory(_ value: Binding<Int>, _ choices: [Int]) -> some View {
        Picker("缓存大小", selection: value) {
            ForEach(choices, id: \.self) { Text("\($0) MiB").tag($0) }
        }.frame(width: 145)
    }

    private func percent(_ value: Binding<Double>, in range: ClosedRange<Double>, step: Double) -> some View {
        HStack {
            Slider(value: value, in: range, step: step).frame(width: 155)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit().frame(width: 42, alignment: .trailing)
        }
    }
}
