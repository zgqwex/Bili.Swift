# 哔哩助理 · Bili.Swift

这是参考 [Richasy/Bili.Copilot](https://github.com/Richasy/Bili.Copilot) 的独立 macOS 客户端。当前版本 0.2.11，使用 SwiftUI、AppKit 和本地 Swift 模块。原项目的[首页](https://github.com/Richasy/Bili.Copilot/blob/master/assets/screenshot.png)和[播放页](https://github.com/Richasy/Bili.Copilot/blob/master/assets/player.png)是布局参考。

## 在 Xcode 调试

打开 `BiliSwift.xcodeproj`，选择 **BiliSwift** 和 **My Mac**，按 **⌘R** 运行，按 **⌘U** 测试。工程直接引用 `Sources` 和 `Tests`，新建 Swift 文件放进相应模块的目录即可。工程内含共享 Scheme、本机签名和 mpv 打包步骤，无需配置开发团队或安装工程生成器。

- 推荐用 Xcode 26 或更新版本构建，以使用 Liquid Glass。当前机器用 Xcode 27.3 验证。应用部署目标为 macOS 14。
- Scheme 默认开启 `--guest`，未登录时直接浏览。已有登录仍会恢复。可点击右上角登录。
- 在 Edit Scheme → Run → Arguments 中启用 `--autoplay BV1xx411c7mD` 和 `--start 30` 可直接测试指定视频和跳转。加 `--mute` 只静音本次应用内播放。
- 需要隔离测试环境时设置环境变量 `BILISWIFT_EPHEMERAL=1`，本次运行不读写已保存的登录会话和游客播放位置。界面偏好保留。如果手动扫码登录，账号操作仍会提交到 B 站。
- 传入 `-BiliSwift.classicAppearance YES` 和 `-BiliSwift.useSystemPlayer YES` 可在新 Mac 上检查兼容路径。也可以按 **⌘,** 在设置中切换。切换播放器后重新打开视频。

## 外观与播放兼容

| 环境 | 导航与搜索 | 播放 |
| --- | --- | --- |
| Apple Silicon，macOS 27.2 及以上 | 原生液态玻璃，可切换经典材质 | 优先 mpv，初始化或起播失败时尝试 AVPlayer |
| Apple Silicon，macOS 26 至 27.1 | 原生液态玻璃，可切换经典材质 | AVPlayer |
| macOS 14、15 | SwiftUI 标准材质 | AVPlayer |
| Intel Mac | 随系统版本切换 | AVPlayer |

分类和视频区共用同一背景，标题行统一为 58 点。玻璃用于搜索、快捷操作与选中状态，封面和正文卡片保持不透明。系统启用“降低透明度”时自定义材质改用实色。具体实现见 [DesignSystem.swift](Sources/BiliApp/DesignSystem.swift) 和 [Apple 的 Liquid Glass 指南](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)。

随附的 `vendor/mpv-core/mpv-core.xcframework/macos-arm64/mpv.framework` 只有 arm64，二进制标明最低系统为 27.2。`scripts/embed-mpv.sh` 在产物内组装有版本目录的框架并签名。主程序启动不链接它，播放时由 `CLibmpv` 按条件加载。替换依赖时应同时复核架构、最低版本、MoltenVK 清单及 `MPVRuntime` 的可用性判断。

mpv 使用 VideoToolbox 硬解和 libmpv 内嵌渲染接口。当前框架的 macvk 输出会单独开窗，OpenGL 后端未启用，因此播放页通过后台队列转换视频帧并交给 Core Animation 显示。0.2.2 修正了软件转换参数，保留源分辨率。详见 [1080p、4K 与关注动态实测](docs/validation-0.2.2.md)。

载入动画期间，mpv 保持暂停，等待目标位置的音视频同步、画面交付、外接音轨输出就绪和预读完成。预读目标为 1.25 秒的媒体数据，短片及片尾按实际剩余内容处理。系统播放器先定位再通过 AVPlayer 预卷，按当前位置的连续缓存判断。播放时钟前进后才展示画面、控制条和弹幕。详见 [0.2.5 起播与交互验证](docs/validation-0.2.5.md)。

起播优先使用站点提供的标准 HTTPS 地址。音轨连接失败时尝试备用音轨地址，视频线路出错或 8 秒内未同时出现画面和进度时换线。每种播放模式最多尝试三条视频线路。mpv 起播失败后自动尝试系统播放器，保留音量、倍速和续播点，画质以系统播放器可用的单段 MP4 为准。若片源只提供 DASH 或多段流，系统播放器可能无法接手。

可在 Xcode 中传入 `--autoplay BV1BAUYzFE5e --mute` 复测尊界 V800。检查播放页本身有画面、没有额外视频窗口，并验证暂停、弹幕开关、切换画质和退出后续播。弹幕使用实心字与投影，等待起播或报错时隐藏，底部给播放器控件留出空间。账号头像固定为 32 × 32 点，点击可查看账号和退出登录。

## Mac 菜单栏与系统播放

- **文件**中的 **显示主窗口**（⌘N）会重新打开或前置主窗口。默认点红色按钮或按 ⌘W 时保存进度、停止播放并清空系统播放信息，应用留在 Dock。点 Dock 图标可重新打开。要随窗口一起退出，在 **设置 → 常规** 打开 **关闭主窗口时退出应用**。⌘Q 始终退出。
- 最小化或隐藏时继续播放。mpv 和 AVPlayer 共用 [系统播放控制](Sources/BiliApp/NowPlaying.swift)，向 macOS “正在播放”提供视频标题、UP 主、封面、分集、时长、进度和播放速率。系统返回的媒体命令交给当前播放器，上一集和下一集按分集位置启用。
- **显示**中可切换分类栏、紧凑网格、页面全屏（⌃⌘F）和视频全屏（⇧⌘F）。**浏览**可切换列表、刷新、返回和切换动态类型。**播放**提供暂停或播放、快退及快进、音量、分集、倍速、弹幕和截图。详见 [0.2.7 验证记录](docs/validation-0.2.7.md)。

## 播放页

- 点击视频下方的头像或昵称，在应用内查看 UP 主简介、粉丝数和最新投稿。关闭主页保留当前播放器。点击其他投稿会切换视频。右键可用浏览器直接打开该 UP 主的 B 站空间。
- 拖动进度条时，浮窗预览松手后的目标时间，松手才跳转。悬停或拖动音量条会显示实际百分比。滑块最右端为 100%，播放时按 ↑ 或 ↓ 每次调整 5 个百分点，经过 100% 时会先停在该位置。mpv 满格后再按 ↑ 可增益至 150%，此时滑块保持满格，喇叭右上角出现“+”。拖回音量条可退出增益。系统播放器最高为 100%。
- 详见 [0.2.8 验证记录](docs/validation-0.2.8.md)。

## 视频分章

有分章的视频会在进度条左侧显示 **章节**。点击可打开目录并跳转，视频全屏时同样可用。进度条上的短竖线标出章节起点，悬停或拖动时显示时间和章名，松手后定位。右侧 **信息** 中也有目录，当前播放的章节会高亮。

章节弹窗跟随应用外观，提供[浅色](docs/chapters-light-0.2.11.png)和[深色](docs/chapters-dark-0.2.11.png)样式。在 macOS 中开启“降低透明度”后，列表使用不透明背景。

优先读取当前分集的 B 站原生章节。若缺失，单集视频会识别简介中至少两条以时间开头的目录行，例如“0:00 开场”和“1:26 上手体验”。没有这两类目录时，主动获取的 B 站总结或自选模型视频总结可以补充分章。自动生成的分章依赖所用提示词和字幕，只接受可匹配所给字幕时间的条目。分集切换会重置目录。

## AI 助手

在播放器右侧选择 **AI 助手**，或在“信息”中点 **AI 助手**。右侧栏隐藏时，先点击标题旁的侧栏按钮。

- **B 站总结**可在登录后读取当前分集已有的总结和章节，点击章节即可跳转。由 B 站决定视频和分集是否提供这项内容，无需额外配置模型。
- **视频总结、视频评价、视频问答**使用当前模型。系统支持时可选 Apple 智能。也可在 **设置 → AI 服务 → 添加服务** 选择[服务卡片](docs/ai-services-0.2.10.png)。云服务预填地址和模型 ID，填入对应密钥即可保存。若账号没有默认模型权限，在“更改模型、地址或名称”中选择或手填模型 ID。“测试连接”会发送一条简短消息，可能产生费用。Ollama 需要本机已有服务和模型。
- 小米按量 API 与 Token Plan 使用不同的地址和密钥。[小米的套餐说明](https://mimo.mi.com/platform/docs/zh-CN/price/tokenplan/subscription)将 Token Plan 限于编程工具，视频总结和问答请用按量 API。详见[完整预设与验证记录](docs/validation-0.2.10.md)。
- 生成由用户发起。输入包括视频标题、简介、当前分集信息和能读取的字幕，问答包含所提问题，评价还会附上热门评论正文。超长字幕从头到尾分段节选，未取得字幕时会标记实际资料来源。不会将音视频、B 站登录 Cookie、评论者账户信息或 IP 属地字段传给模型。选用远程服务时请留意该服务的数据处理规则与费用。
- 支持分用途编辑提示词、流式输出、停止、重新生成和复制。切换分集会取消未完成的任务并清空该分集的回答。详见 [0.2.9 验证记录](docs/validation-0.2.9.md)。

## 播放器全屏

播放控制条右端有两个按钮。窗口图标切换**页面全屏**，保留导航、简介和评论。最右侧的对角箭头切换**视频全屏**，也可双击视频画面。视频保持原始比例，空闲时隐藏控制条，移动指针可唤回。按 **Esc** 退出视频全屏，会恢复进入前的普通窗口或页面全屏。切换期间复用当前播放器和弹幕时钟。

## 关注动态

参考 WinUI 的 [MomentHeader](https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Moment/MomentHeader.xaml) 和 [MomentPageViewModel](https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/MomentPageViewModel/MomentPageViewModel.cs)。登录后在动态页顶部选择**仅视频动态**或**综合动态**。首次使用默认显示视频，之后记住上次选择。两边分别从 B 站读取内容和分页游标。按 **⌘R** 刷新当前列表。

综合动态支持按最近更新的 UP 主筛选，可展开图片并用左右方向键切换。综合列表和作者筛选均读取新版图文正文与配图，兼容旧版描述和富文本片段。转发保留原动态。普通视频在应用内播放，专栏、直播和番剧等在浏览器打开，动态右上角可访问原文。卡片底部展示转发、评论和点赞计数。

选择 UP 主并成功加载动态后，清除这位 UP 主的红点。B 站近期更新列表只提供更新标记，应用在本机按账号保存已读的最新动态编号，避免旧提示在切换和刷新时反复出现。重新读取到更新的动态或站点更新标记先清除后再次出现时，会恢复提示。读取失败不改变已读状态。

## 应用图标

应用图标取自 [Bili.Copilot 高清原图](https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/docs/public/logo-big.png)，原文件保存于 [Artwork/BiliCopilot.png](Artwork/BiliCopilot.png)。运行 `swift scripts/make-icon.swift` 即可按原始比例重新生成 16 至 1024 像素的透明图标。应用内使用 WinUI 包中的 256 像素标志。[素材说明](Sources/BiliApp/Resources/BiliCopilot-NOTICE.txt)和[原项目许可](Sources/BiliApp/Resources/BiliCopilot-LICENSE.txt)一同打包。详见 [0.2.6 验证记录](docs/validation-0.2.6.md)。

## 设置

点击左下角的 **设置**，或按 **⌘,** 打开。页面分组参考 [WinUI 的 SettingsPage.xaml](https://github.com/Richasy/Bili.Copilot/blob/master/src/Desktop/BiliCopilot.UI/Pages/SettingsPage.xaml)。按 **Esc** 或 **⌘[** 返回，保留列表位置或正在播放的视频。Xcode 启动参数 `--settings` 可直接进入。预览使用游客模式与经典材质，见[浅色设置页](docs/settings-light.png)和[深色设置页](docs/settings-dark.png)。

- **播放器**支持设置默认倍速、音量、快进快退步长、首选画质、播放引擎、续播、分 P 连播、评论排序和右侧栏。mpv 支持设置首选编码、VideoToolbox 解码和前后缓存上限。新视频按设置选择可用的流，实际画质以播放页显示为准。音量条和快捷键共用音量记忆，支持跨视频和重启恢复。使用 `--mute` 启动不会覆盖记忆值。
- **视频截图**可复制到剪贴板、保存 PNG 或两者同时执行。播放时按 **⇧⌘S** 截取无弹幕和控件的视频帧。**⌥⌘←** 和 **⌥⌘→** 可快退或快进。
- **弹幕**可设默认开关、显示区域、字号和不透明度。播放页和设置页共享字号与不透明度。
- **常规**支持主题、导航材质、顶部快捷入口、七个侧栏入口、分类栏、网格密度、启动页、搜索排序、自动翻页与清理应用的共享 HTTP 缓存。清理缓存不会清除账号和观看记录。
- **AI 服务**管理当前模型、服务地址、密钥和各用途提示词。密钥按服务保存在 macOS 钥匙串。保留原有的本地简介摘要入口，播放页“信息”中使用 [Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels) 处理标题和简介前 1,500 个字符，系统模型不可用时仍可复制提示词。

应用主题由 macOS 应用级外观统一管理。切回“跟随系统”会清除浅色或深色覆盖，同时保留当前播放和页面位置。

## 本轮进度

- 播放页读取当前 B 站账号对该稿件的点赞状态和已投硬币数。点击点赞可取消或重新点赞。投币前选择并确认数量，原创稿件最多 2 枚，转载稿件最多 1 枚。投币与点赞独立。提交失败后重新读取账号状态，不自动重发。
- 推荐、热门、全区及 14 个分区排行榜、入站必刷、关注动态。推荐失败时明确提示显示热门。动态依赖登录。
- 视频关键词搜索提供综合、最多播放和最新排序。输入完整 BV 号或标准视频链接可直接打开。支持返回原视频列表和保留滚动位置。
- 登录后，**我的收藏**读取 B 站自建收藏夹、收藏的其他收藏夹与合集。侧栏按站点总数标注，内容区仅展示可播放的视频，过滤失效条目。收起侧栏后可在顶部切换收藏夹。在视频卡片上悬停、右键或从播放页选择收藏夹，勾选或取消后保存。
- **稍后再看**读取账号的网页播放列表。卡片和播放页上的增删操作提交到 B 站。**观看历史**按站点游标翻页，显示进度和分 P，番剧记录标注网页播放。右键可以删除单条普通视频记录，确认后会影响同一账号的其他设备。支持 ⌘R 重新读取。
- 登录后从观看历史或播放器接口获取续播位置，沿用站点进度上报。低于 5 秒或接近结束时从头播放。游客保留本机续播，三个账号入口会提示扫码登录。旧版本机收藏、稍后再看与历史保留，不上传、不混入账号列表。
- 右键还可复制视频链接或调用 macOS 共享菜单。
- 播放页支持评论排序、切换分集、收起侧栏、弹幕字号和透明度设置。mpv 异步释放，避免切页时主线程与视频输出线程互相等待。

快捷键包括 **⌘F** 搜索、**⌘[** 返回、**⌘R** 刷新、**⌃⌘S** 收起分类、**⌘1–5** 打开推荐、收藏、稍后看、历史和动态、**⌘,** 设置。播放时可按空格暂停或继续，按 **⇧⌘D** 切换弹幕。

## 构建与验证

```sh
xcodebuild -project BiliSwift.xcodeproj -scheme BiliSwift -destination 'platform=macOS' test
xcodebuild -project BiliSwift.xcodeproj -scheme BiliSwift -configuration Release -destination 'generic/platform=macOS' ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
swift test
```

多数测试访问真实接口，需要网络，不读取日常账号。AVPlayer 测试静音播放并验证跳转和暂停。原来的 `scripts/build-app.sh release` 仍可用 SwiftPM 为当前架构重建 `dist/BiliSwift.app`，会替换该路径现有产物。直接 `swift run BiliApp` 缺少应用包内的框架，会选用系统播放器。

本机已验证通用版构建、签名、浅色经典材质、视频搜索、mpv 起播与退出后续播、AVPlayer 起播与跳转，以及登录后关注动态、收藏夹、合集、稍后再看和观看历史的读取。收藏夹及历史验证了翻页，续播核对了分 P 与秒数。增删使用模拟请求验证，未改动真实账号。旧版 macOS 和 Intel 真机仍需验证。尚未用真实账号验收扫码确认和云端进度上报。

## 仍待开发

直播、文章和消息标有外链箭头，当前用浏览器打开。动画与影视展示普通视频分区榜。独立番剧追更、UP 主搜索、创建及重命名收藏夹、发弹幕、下载和消息通知尚未接入。当前签名用于本机调试，未做分发公证。
