# 哔哩助理 macOS 与 WinUI 功能对照

Mac 基线为 [Bili.Swift 0.2.11 · 6ea0e1f](https://github.com/zgqwex/Bili.Swift/commit/6ea0e1f151f7d0ad0afe405b1bad5015abc03a82)。WinUI 基线为 Richasy 公开的 [Bili.Copilot · 896a062](https://github.com/Richasy/Bili.Copilot/tree/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI)，与 [2.2511.2.0](https://github.com/Richasy/Bili.Copilot/releases/tag/v2.2511.2.0) 指向同一提交。[Sprout 重构预览](https://github.com/Richasy/Bili.Copilot/releases/tag/v0.2612.0.0) 使用另一套未公开的源码，本表不混入该版本的能力。

按用户能否从界面完成操作核对，检查了页面入口、命令绑定和数据请求。下表的功能名链接到 WinUI 源码，Mac 栏链接到本地实现。此次没有运行 Windows 客户端，也没有在真实账号上执行写入操作。

**概览**　对照下列 34 组功能，优先处理两个重复入口和跨视频队列。视频字幕、评论回复、关注与动态互动都能在已有页面上扩展。番剧影视、站内消息和文章阅读则需要各自的数据与页面。表中每行覆盖的工作量不同，行数不能换算为完成率。

## 先看最容易误判的入口

| 功能 | Mac 现在打开的内容 | 对齐 WinUI 还要补什么 |
| --- | --- | --- |
| [视频][partition] | [侧栏「视频」][nav] 打开「入站必刷」 | 分区、子分区、分区推荐、排序与翻页。保留入站必刷，单独列在「流行」下。 |
| [精选推荐][curated] | [首页按钮][home] 也打开[入站必刷][feeds] | 取得个性化推荐列表，直接开始播放，支持在队列里切换。 |
| [动画][anime] | [普通视频分区排行榜][nav] | 番剧、国创更新时间线、番剧索引、我的追番。 |
| [影视][cinema] | [普通视频分区排行榜][nav] | 电影、电视剧、纪录片的[条件筛选][index]，以及我的追剧。 |
| [直播][live] | [跳转直播首页][web] | 站内关注开播、推荐房间、分区和子分区。公开 WinUI 的[房间播放命令][liveplay]也打开浏览器，因此单独开发原生直播播放器属于额外范围。 |
| [文章][article] | [跳转专栏首页][web] | 专栏推荐、热门、分类和排序，进入[阅读页][reader]后可以点赞、收藏、看评论和使用文章 AI。 |
| [消息][message] | [跳转消息中心][web] | 回复我的、@ 我的、收到的赞、未读数、私信会话和[消息收发][chat]。 |

## 看视频时能直接感受到的差距

| 功能 | Mac 已有 | 还缺的操作 |
| --- | --- | --- |
| [相关推荐、合集和队列][queue] | [同一 BV 的分 P 切换、连播][parts] | 在播放侧栏查看相关视频、UP 投稿合集和当前播放列表。跨 BV 切换，并能选择列表结束即停或继续推荐。 |
| [字幕][subs] | [读取字幕文本][subtext]供 AI 提取内容和生成章节 | 在画面上显示同步字幕，开关、选轨、切换语言，[调整字体、字号、位置和延迟][subcontrols]。 |
| [评论区][comments] | [主评论、排序、翻页、点赞数和回复数][maccomments] | 打开[楼中楼][thread]、发评论、指定回复对象、[点赞或取消点赞][commentlike]、点击评论者头像进入空间。 |
| [视频互动][reaction] | [点赞、投币、收藏、稍后再看][actions]分别可用 | 一键三连、投币时同时点赞、播放页关注或取消关注 UP。 |
| [弹幕发送][senddm] | [能渲染滚动、顶部、底部等弹幕][dm] | 发送与播放时间同步的弹幕，选择颜色、字号和位置。 |
| [弹幕显示][dmoptions] | [开关、显示区域、字号、透明度][playerprefs] | 分别开关滚动、顶部和底部弹幕，设置速度、字体、加粗和描边。 |
| [播放器窗口][window] | [内嵌播放、页面全屏和视频全屏][controls]，可通过[系统媒体控件][system]操作 | 独立播放窗口、置顶、迷你悬浮播放。Mac 可用画中画或置顶小窗实现相近体验。 |
| [快速控制][gestures] | [倍速、音量、快进退、章节定位][controls] | 滚轮调音量、组合键配合滚轮调倍速、按住临时加速松开恢复、一键静音并恢复原音量。 |
| [章节快捷键与播放统计][shortcuts] | [章节目录][chapter]、进度条章名和[播放菜单][commands] | 直接跳到上一章或下一章的快捷键，以及可随时呼出的实时播放统计面板。 |
| [无痕播放][private] | [普通播放按登录状态保存进度][progress] | 从单个视频或动态菜单选择本次不向 B 站上报观看进度。隔离测试用启动参数不能替代日常入口。 |
| [下载][download] | [截取当前画面][snapshot] | 按画质下载视频、全部或指定分 P、单独保存音频、封面、字幕或弹幕，设置下载目录。WinUI 通过 [BBDown][downloadvm] 执行，[独立下载页入口][navwin]未启用。 |
| [番剧和影视播放][pgcplay] | [历史中的番剧记录][historydto]可跳网页 | 识别剧集和季度、按账号权益获取播放流、切集换季、续播及进度上报，串联追番和追剧。 |

## 搜索、动态和个人资料

| 功能 | Mac 已有 | 还缺的操作 |
| --- | --- | --- |
| [搜索结果][search] | [视频关键词搜索、3 种排序、BV 号和标准视频链接][feeds] | 用户、番剧、影视、直播、专栏这 5 类结果，以及[热搜、搜索推荐、输入联想][suggest]。 |
| [UP 主空间][creator] | [从播放页头像打开简介、粉丝数和最新投稿][maccreator] | 查看综合动态，在空间内搜稿，关注和取消关注。从视频卡片、评论或动态头像进入同一空间。 |
| [关注和粉丝][follow] | [账号信息和退出登录][account]，综合动态按最近更新作者筛选 | 按分组查看完整关注列表，查看[粉丝列表][fans]，从用户卡片直接管理关注。 |
| [综合动态][moments] | [图文、转发原文、视频、作者筛选、已读红点和分享][macmoments] | 对动态点赞、取消点赞、在应用内打开评论并回复。当前转发、评论、赞是计数，系统共享按钮用于分享链接。 |
| [图片浏览][gallery] | [放大查看、左右切图][macgallery] | 复制原图、保存图片。设置 Windows 锁屏等系统行为可单独取舍。 |
| [收藏和追更][favs] | [B 站自建及收藏的文件夹、收藏的合集、选择文件夹增删视频][maclibrary] | [连续播放收藏夹中已加载的视频][favqueue]、追番和追剧列表、[想看、在看、看过][season]及取消追更。 |
| [稍后再看][later] | [账号列表和单条增删][maclibrary] | 一键播放当前已加载的列表、清空列表。 |
| [历史记录][history] | [视频历史、进度、分 P、单条删除][maclibrary] | 搜索观看历史，分类查看文章、直播记录，按类别清空历史。 |
| [固定常用内容][pin] | [收藏、稍后再看、历史快捷入口][web] | 按账号固定常看的 UP、视频、剧集、直播间或文章，快速再次打开。 |
| [登录][login] | [二维码登录][maclogin]和会话恢复 | 在应用内通过网页登录，作为二维码以外的另一种方式。 |
| [动态提醒][notify] | [应用内作者红点][red] | 关注视频更新时发系统通知，并提供通知开关。消息未读数应由消息中心单独维护。 |

## 设置与 AI

| 功能 | Mac 已有 | 还缺的操作 |
| --- | --- | --- |
| [AI 助手][ai] | [B 站总结、视频总结、评价、问答、流式回答][macai]和可编辑提示词 | 文章总结、评价、问答和[文章提示词][prompt]，需要先有文章正文。 |
| [播放器高级参数][mpv] | [编码、硬解、前后缓存、首选画质、续播等][playerprefs] | 自定义 mpv 配置、音频通道、精准定位选项、磁盘缓存和目录、缓存时长、最大音量设置。 |
| [显示和画质增强][shader] | [画质、倍速、截图、全屏][controls] | 画面填充裁切、可选着色器和超分档位。需按 Mac 渲染路径验证，Windows 显卡专属选项无须逐项照搬。 |
| [应用设置][settings] | [主题、布局、关闭行为、启动页、缓存清理、关于][macsettings] | 搜索推荐开关、通知、滚动调节、日志级别与目录、截图默认目录与截完打开、默认播放窗口模式。 |

## 建议的开发顺序

1. **先修正「视频」和「精选推荐」的去向。** 先分清分区、入站必刷和推荐队列。播放器复用同一个队列处理相关推荐、合集、收藏夹和稍后再看。验收时检查跨 BV 播放、返回保留原位置、末项停止策略。
2. **补普通视频的日常操作。** 先做字幕和楼中楼，再做评论互动、关注、一键三连、发弹幕和小窗。字幕可以复用现有元数据，渲染需要保留完整时间轴，不能直接用 AI 摘录文本。
3. **让用户和动态互通。** 从全局用户搜索、评论、视频卡片和动态都能打开同一个 UP 空间。复用评论组件，接上动态互动、消息未读与通知。
4. **按独立模块补内容。** 番剧影视先打通单集播放、切集与进度，再接索引、时间线和追更。文章阅读、直播选房和下载可分别排期。

**核对边界**　以上为源码层面的功能差异。Windows 专属 API、仅有枚举或未挂接的入口不计作必须移植的能力。创建、重命名收藏夹在 Mac 仍缺失，本次也未在该 WinUI 基线确认对应入口，因此未列为确定差距。

[partition]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/VideoPartitionDetailViewModel/VideoPartitionDetailViewModel.cs#L161
[curated]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/PopularPageViewModel/PopularPageViewModel.cs#L174
[anime]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/AnimeTimelineViewModel/AnimeTimelineViewModel.cs#L43
[cinema]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/CinemaPageViewModel/CinemaPageViewModel.cs#L46
[index]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/EntertainmentIndexViewModel/EntertainmentIndexViewModel.cs#L54
[live]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/LivePartitionPageViewModel/LivePartitionPageViewModel.cs#L175
[liveplay]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Items/LiveItemViewModel/LiveItemViewModel.cs#L52
[article]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/ArticlePartitionDetailViewModel/ArticlePartitionDetailViewModel.cs#L193
[reader]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/ArticleReaderPageViewModel/ArticleReaderPageViewModel.cs#L37
[message]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/MessagePageViewModel/MessagePageViewModel.cs#L47
[chat]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/ChatMessageSectionDetailViewModel/ChatMessageSectionDetailViewModel.cs#L66
[queue]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/VideoConnectorViewModel/VideoConnectorViewModel.Methods.cs#L60
[subs]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/PlayerViewModel/PlayerViewModel.Methods.cs#L928
[subcontrols]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Core/PlayerOverlay.xaml
[comments]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/CommentMainViewModel/CommentMainViewModel.cs#L120
[thread]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/CommentDetailViewModel/CommentDetailViewModel.cs#L40
[commentlike]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Items/CommentItemViewModel/CommentItemViewModel.cs#L44
[reaction]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/VideoConnectorViewModel/VideoConnectorViewModel.Operations.cs#L23
[senddm]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/DanmakuSendViewModel/DanmakuSendViewModel.cs#L35
[dmoptions]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Danmaku/DanmakuDisplayOptions.xaml
[window]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/PlayerViewModel/PlayerViewModel.Commands.cs#L234
[gestures]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Core/PlayerInteractivePanel.xaml.cs#L45
[private]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Resolvers/VideoMediaHistoryResolver.cs#L37
[download]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Player/DownloadButton.xaml.cs#L64
[downloadvm]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/DownloadViewModel/DownloadViewModel.cs#L202
[navwin]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/NavigationViewModel.cs#L256
[pgcplay]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Resolvers/PgcMediaSourceResolver.cs#L162
[search]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/SearchPageViewModel/SearchPageViewModel.cs#L87
[suggest]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/SearchBoxViewModel/SearchBoxViewModel.cs#L39
[creator]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/UserSpacePageViewModel/UserSpacePageViewModel.cs#L54
[follow]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/FollowsPageViewModel/FollowsPageViewModel.cs#L110
[fans]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/FansPageViewModel/FansPageViewModel.cs#L53
[moments]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Items/MomentItemViewModel/MomentItemViewModel.cs#L84
[gallery]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/GalleryPageViewModel/GalleryPageViewModel.cs#L76
[favs]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/FavoritesPageViewModel/FavoritesPageViewModel.cs#L45
[favqueue]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Components/VideoFavoriteSectionDetailViewModel/VideoFavoriteSectionDetailViewModel.cs#L102
[season]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Items/SeasonItemViewModel/SeasonItemViewModel.cs#L66
[later]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/ViewLaterPageViewModel/ViewLaterPageViewModel.cs#L95
[history]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/HistoryPageViewModel/HistoryPageViewModel.cs#L50
[pin]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/PinnerViewModel.cs#L61
[login]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Pages/StartupPage.xaml.cs#L30
[notify]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/NotificationViewModel/NotificationViewModel.Moment.cs#L23
[ai]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/AIViewModel/AIViewModel.Chat.cs#L145
[prompt]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Settings/PromptTemplateSettingControl.xaml
[mpv]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Settings/MpvExtraSettingControl.xaml
[shader]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Core/PlayerInteractivePanel.xaml
[settings]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Pages/SettingsPage.xaml
[shortcuts]: https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/Core/PlayerViewModel/PlayerViewModel.Methods.cs#L828

[nav]: ../Sources/BiliApp/Preferences.swift#L45
[home]: ../Sources/BiliApp/HomeView.swift#L287
[feeds]: ../Sources/BiliKit/Discovery.swift#L53
[web]: ../Sources/BiliApp/AppShell.swift#L262
[parts]: ../Sources/BiliApp/DetailModel.swift#L151
[subtext]: ../Sources/BiliKit/VideoAI.swift#L87
[maccomments]: ../Sources/BiliApp/CommentListView.swift#L95
[actions]: ../Sources/BiliApp/DetailView.swift#L198
[dm]: ../Sources/BiliDanmaku/DanmakuLayoutEngine.swift
[playerprefs]: ../Sources/BiliApp/PlayerSettings.swift
[controls]: ../Sources/BiliApp/PlayerContainerView.swift
[system]: ../Sources/BiliApp/NowPlaying.swift
[progress]: ../Sources/BiliApp/DetailModel.swift#L327
[snapshot]: ../Sources/BiliApp/VideoActions.swift#L40
[historydto]: ../Sources/BiliKit/LibraryDTO.swift#L128
[maccreator]: ../Sources/BiliApp/CreatorView.swift
[account]: ../Sources/BiliApp/AppShell.swift#L178
[macmoments]: ../Sources/BiliApp/MomentView.swift#L145
[macgallery]: ../Sources/BiliApp/MomentView.swift#L261
[maclibrary]: ../Sources/BiliKit/BiliClient+Library.swift
[maclogin]: ../Sources/BiliApp/LoginView.swift
[red]: ../Sources/BiliKit/MomentTimeline.swift
[macai]: ../Sources/BiliApp/VideoAssistant.swift
[macsettings]: ../Sources/BiliApp/SettingsView.swift#L192
[chapter]: ../Sources/BiliApp/VideoChapterList.swift
[commands]: ../Sources/BiliApp/MacCommands.swift#L146
