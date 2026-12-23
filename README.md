<div align="center">

<img src="Sources/BiliApp/Resources/BiliCopilotMark.png" alt="哔哩助理图标" width="72">

# 哔哩助理 · Bili.Swift

我想在 Mac 上用 [Richasy 的哔哩助理](https://github.com/Richasy/Bili.Copilot)，于是自己动手做了这个非官方 Mac 版。

[**下载 v0.1.1（DMG）**](https://github.com/zgqwex/Bili.Swift/releases/download/v0.1.1/BiliSwift-0.1.1-macOS-universal.dmg)　`macOS 14+`　`Apple Silicon`　`Intel`

<a href="#为什么要折腾这个">写在前面</a> ·
<a href="#平台规则与版权">平台规则与版权</a> ·
<a href="#安装">安装</a> ·
<a href="#使用">使用</a> ·
<a href="#应用截图">应用截图</a> ·
<a href="#开发">开发</a> ·
<a href="#交流与反馈">交流与反馈</a> ·
<a href="#特别鸣谢">特别鸣谢</a>

</div>

> [!IMPORTANT]
> **有两项我还没实测**
>
> - **低于 macOS 27.2 的系统**　项目的最低系统版本设为 macOS 14，但我手头没有运行这些旧版本的 Mac，暂时无法确认实际兼容性。
> - **Apple 智能（Apple Intelligence）**　AI 助手已接入系统语言模型。我还没在真机上试过用它生成视频摘要或回答问题。

## 为什么要折腾这个

**因为我真的很讨厌 Electron。**

偏偏 B 站的[官方桌面客户端](https://www.bilibili.com/opus/779093349574377575)用的就是 Electron。而我最想用的那款客户端，[Richasy](https://github.com/Richasy) 做的[哔哩助理](https://github.com/Richasy/Bili.Copilot)，又是给 Windows 做的。

那就自己折腾一个 Mac 版吧。

做这个项目时，我经常跟 Codex 说一句话。

> 看看 Win 版是怎么做的。

这句话说起来真轻松。首页怎么排，动态怎么逛，怎么一边看视频一边翻评论，我拿不准的时候，打开原作就有了答案。

所以我实在不好意思把 Bili.Swift 算作自己的原创。产品的构思、界面布局和大部分交互，几乎都是照着哔哩助理做的。连图标也是原作的。

也正因为跟着做了一遍，我才越发觉得，Richasy 当初想做的事比我大得多。

Richasy 用 WinUI 做出了我喜欢的这款 Windows 原生客户端。更让我佩服的是，他还把 B 站接口、播放器等部分整理成了[其他开发者可以单独使用的组件](https://github.com/Richasy/Bili.Copilot#开发)。

就拿弹幕来说。Mac 版换了平台，连编程语言都换了，可写到[弹幕解析](Sources/BiliDanmaku/DanmakuItem.swift)时，我们照样能翻开 [bili-kernel 里的弹幕协议](https://github.com/Richasy/bili-kernel/blob/e26f6dbd071e20d4220806fcff7bd675f3c29fc5/src/BiliKernel.Grpc/bilibili/community/service/dm/v1.proto)，弄明白一条弹幕该在第几秒、用什么颜色飘过去。

我觉得这件事特别有开创性。喜欢哔哩助理的人，自己也有机会动手做一个。比如我。

我的初衷就简单多了，能在自己的 Mac 上舒舒服服地看个 B 站就行。这个 Mac 版由我个人维护，用 SwiftUI 和 AppKit 重新实现了我喜欢的功能，也按我用 Mac 的习惯接上了菜单栏、媒体键和系统的“正在播放”。

如果你也碰巧用得顺手，那就更好了。

![哔哩助理 macOS 版的游客首页，左侧是频道与分区，右侧是推荐视频](docs/home-macos.png)

## 平台规则与版权

Bili.Swift 是我个人维护的第三方客户端，与哔哩哔哩官方没有隶属关系。**能登录、能播放，不代表客户端已获 B 站授权。**

[《哔哩哔哩弹幕网用户使用协议》](https://www.bilibili.com/blackboard/activity-qKrC5olzgg.html)第 1.2、1.3 条规定了服务的使用范围和方式。根据第 5.6 条第 3 项，通过软件获取平台服务、内容或数据，须事先取得 B 站明确的书面许可。请通过 [B 站官网](https://www.bilibili.com/)或官方客户端使用相关服务。

我想换个顺手的播放器。至于哪些视频能看、能选哪档画质，还是按 B 站的规则来。请勿绕过登录、大会员、付费或地区限制。

视频、直播、封面、字幕、弹幕和评论等内容的版权归各自的权利人。请尊重 B 站和创作者的权益，未经许可不要搬运或重新分发。碰到喜欢的视频，分享 UP 主的原投稿链接吧。朋友看完了，还能顺手点进主页，看看这位 UP 主还做过什么。

## 安装

1. 下载并双击打开 [BiliSwift-0.1.1-macOS-universal.dmg](https://github.com/zgqwex/Bili.Swift/releases/download/v0.1.1/BiliSwift-0.1.1-macOS-universal.dmg)。如果旧版正在运行，请先按 **⌘Q** 退出。
2. 在弹出的窗口中，将左侧的 **BiliSwift** 拖到右侧的 **Applications（应用程序）** 文件夹。
3. 复制完成后，推出“哔哩助理”磁盘映像，从“应用程序”打开哔哩助理。可以先用游客模式浏览，也可以用哔哩哔哩手机客户端扫码登录。

> [!NOTE]
> 此版本使用临时签名，尚未经过 Apple 公证，macOS 可能会拦截首次打开。请确认下载来源，也可以按下方步骤核对安装包，或[从源码构建](#开发)。

<details>
<summary>核对下载文件的 SHA-256</summary>

从 [v0.1.1 发布页](https://github.com/zgqwex/Bili.Swift/releases/tag/v0.1.1)下载同名的 `.dmg.sha256` 文件，放在 DMG 所在目录。在该目录打开终端，运行以下命令，输出 `OK` 表示文件与发布时一致。

```sh
shasum -a 256 -c BiliSwift-0.1.1-macOS-universal.dmg.sha256
```

</details>

### 播放兼容性

安装包包含两种处理器架构，应用会根据运行环境选择播放器。

| 运行环境 | 默认播放器 | 视频与直播 |
| --- | --- | --- |
| Apple Silicon，macOS 27.2 及以上 | mpv | 支持 DASH 视频，直播优先使用 FLV |
| Apple Silicon，macOS 14 至 27.1.x（未实测） | AVPlayer | 单段 MP4 视频、HLS 直播 |
| Intel Mac，macOS 14 及以上（未实测） | AVPlayer | 单段 MP4 视频、HLS 直播 |

内置的 mpv 框架只支持第一行的环境。系统播放器可选的画质可能较少，部分片源无法播放。画质和大会员权限以 B 站实际返回的结果为准。

## 使用

### 从首页到播放页

- **搜索**　按 **⌘F** 输入关键词，或直接粘贴 BV 号、视频链接和直播间链接。
- **首页**　看完视频回来，刚才那排推荐还在原处。想换一批时按 **⌘R**。
- **播放**　单击画面收起或显示控制条，双击进入视频全屏。播放时控制条会自动隐藏，动一下鼠标就能唤回。拖动进度条会预览落点，有分章时可点进度条旁的“章节”直接跳转。
- **互动**　在播放器下方查看简介和播放数据，点头像或昵称进入 UP 主主页。单击点赞或取消点赞，按住点赞约 0.8 秒会弹出三连确认框，确认后才投币。
- **续播**　登录后可从观看历史继续上次的分集。游客进度保存在本机。右键视频卡片可选择无痕播放。

### 动态、直播与消息

登录后，可以按 UP 主筛选动态，在“关注开播”里找正在直播的主播，或从消息中心查看回复、提及、点赞、私信和系统通知。

直播聊天目前只支持接收。私信可以在已有会话中发送文字，暂不支持主动新建会话或发送图片。文章会用浏览器打开，视频下载和独立追番功能尚未接入。

### AI 助手

在播放页右侧打开 **AI 助手**。登录后可以直接查看 B 站为当前分集提供的总结，无需配置额外的模型服务。

需要自己总结、分析热评或提问时，在 **设置 → AI 服务** 选择 Apple 智能（**未实测**）、Ollama，或添加 DeepSeek、Qwen、GLM、Kimi、MiMo 等服务。API 密钥保存在这台 Mac 的钥匙串中。

选择第三方服务后，只有主动发起生成才会发送标题、简介、可用字幕和问题。视频评价还会附上热门评论正文。发送前，请确认你有权将这些内容提供给所选服务。第三方服务可能收费。标有 **Apple 智能** 的简介摘要仅在本机处理。

### 常用快捷键

| 操作 | 快捷键 |
| --- | --- |
| 搜索、返回、刷新 | ⌘F、⌘[、⌘R |
| 推荐、收藏、稍后再看、历史 | ⌘1 至 ⌘4 |
| 动态、直播、消息 | ⌘5 至 ⌘7 |
| 播放或暂停 | 空格 |
| 快退、快进 | ←、→ 或 ⌥⌘←、⌥⌘→ |
| 调整音量 | ↑、↓ |
| 静音或恢复 | M 或 ⇧⌘M |
| 上一章、下一章 | ⇧⌘←、⇧⌘→ |
| 切换弹幕 | D 或 ⇧⌘D |
| 截图 | ⇧⌘S |
| 视频全屏 | F 或 ⇧⌘F，按 Esc 退出 |
| 页面全屏 | ⌃⌘F |
| 打开设置 | ⌘, |

最小化窗口后可以继续听，用媒体键控制播放。默认情况下，关闭窗口会停止播放，应用留在 Dock。点 Dock 图标或按 **⌘N** 可重新打开主窗口。更多选项见[使用与开发指南](docs/guide.md)。

## 应用截图

<table>
  <tr>
    <th width="62%">添加 AI 服务</th>
    <th width="38%">播放器章节目录</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/ai-services-0.2.10.png" alt="AI 服务预设卡片" width="100%"></td>
    <td align="center"><img src="docs/chapters-dark-0.2.11.png" alt="深色模式下高亮当前章节" width="100%"></td>
  </tr>
</table>

## 开发

推荐使用 Xcode 26 或更新版本。克隆仓库后，打开共享工程，选择 **BiliSwift → My Mac**，按 **⌘R** 运行，按 **⌘U** 测试。

```sh
git clone https://github.com/zgqwex/Bili.Swift.git
cd Bili.Swift
open BiliSwift.xcodeproj
```

也可以直接在终端运行测试，或用 SwiftPM 为当前 Mac 构建 `dist/BiliSwift.app`。

```sh
BILISWIFT_EPHEMERAL=1 swift test
./scripts/build-app.sh release
```

部分测试会向 B 站发送网络请求。构建脚本会替换同路径的旧产物。双架构构建、DMG 打包和隔离调试方法见[开发指南](docs/guide.md#构建与验证)。

| 模块 | 用途 |
| --- | --- |
| [BiliApp](Sources/BiliApp) | SwiftUI 界面、AppKit 窗口、系统媒体控制和 AI 助手 |
| [BiliKit](Sources/BiliKit) | 登录、内容接口、账号互动、直播与消息 |
| [BiliPlayer](Sources/BiliPlayer) | mpv 和 AVPlayer 播放、渲染及切换 |
| [BiliDanmaku](Sources/BiliDanmaku) | 弹幕排版、轨道分配和绘制 |
| [CLibmpv](Sources/CLibmpv) | 按运行环境加载 libmpv 的 C 接口 |

## 交流与反馈

哪里用着别扭，欢迎到 [Issues](https://github.com/zgqwex/Bili.Swift/issues) 里告诉我。要是某个视频播不出来，记得带上 BV 号和分集，方便我打开同一个视频试试。也请写上 macOS 版本、芯片型号、应用版本、播放器类型和复现步骤。截图前别忘了遮住登录二维码、私信和密钥。

## 特别鸣谢

### [Richasy](https://github.com/Richasy) · 原作作者

没有 [Bili.Copilot](https://github.com/Richasy/Bili.Copilot)，就没有 Bili.Swift。

谢谢你做出了我喜欢到想搬来 Mac 上用的软件，也谢谢你把源码公开，让我连“这是怎么做到的”都能看个明白。

如果你也用 Windows，我很推荐你去试试[原版哔哩助理](https://github.com/Richasy/Bili.Copilot)。喜欢的话，别忘了给原作点个 Star。

同样感谢所有参与原项目的贡献者。应用图标和站内标志沿用原作美术素材，随应用附带[素材来源说明](Sources/BiliApp/Resources/BiliCopilot-NOTICE.txt)和[原项目许可](Sources/BiliApp/Resources/BiliCopilot-LICENSE.txt)。

### OpenAI Codex · AI 编程助手

这个项目的代码主要由 Codex 编写。我负责提需求、试用、挑毛病，偶尔还得解释一下 B 站的用语。

比如有一天，我发现它在“投币”和“收藏”之间，端端正正地放了一个叫“一键三连”的按钮。

你别说，光看字面意思，还真挑不出什么毛病。

现在长按点赞就能三连了。谢谢 Codex，陪我把这些大大小小的细节一个个折腾到了今天。

### 还有这些项目

感谢 [bili-kernel](https://github.com/Richasy/bili-kernel) 提供的接口实现参考，以及 [mpv](https://github.com/mpv-player/mpv)、[mpv-core](https://github.com/lonelyice521/mpv-core) 和 [FFmpeg](https://ffmpeg.org/) 项目为视频播放提供的支持。
