<div align="center">

<img src="Sources/BiliApp/Resources/BiliCopilotMark.png" alt="哔哩助理图标" width="72">

# 哔哩助理 · Bili.Swift

一款用 SwiftUI 和 AppKit 编写的第三方 [哔哩哔哩](https://www.bilibili.com/) 桌面客户端，专为 Mac 设计。

[**下载 v0.1.0**](https://github.com/zgqwex/Bili.Swift/releases/tag/v0.1.0)　`macOS 14+`　`Apple Silicon`　`Intel`

<a href="#概述">概述</a> ·
<a href="#安装">安装</a> ·
<a href="#使用">使用</a> ·
<a href="#应用截图">应用截图</a> ·
<a href="#开发">开发</a> ·
<a href="#交流与反馈">交流与反馈</a> ·
<a href="#特别鸣谢">特别鸣谢</a>

</div>

## 概述

如果你在 Windows 上用过 [Richasy 的哔哩助理](https://github.com/Richasy/Bili.Copilot)，这里的推荐页、动态和播放侧栏应该会让你感到熟悉。Bili.Swift 是一个独立开发的 macOS 项目，延续了原作的浏览与播放体验，也接入了 Mac 的菜单栏、媒体键和系统“正在播放”。

从首页点开视频，边看边读评论。回到首页时，刚才那一排视频还在原处。想换一批，按 **⌘R**。只想听声音时，可以把窗口最小化，用媒体键继续控制播放。

![哔哩助理 macOS 版的游客首页，左侧是频道与分区，右侧是推荐视频](docs/home-macos.png)

## 安装

1. 打开 [Releases](https://github.com/zgqwex/Bili.Swift/releases/latest)，在 **Assets** 中下载 `BiliSwift-0.1.0-macOS-universal.zip`。
2. 解压后将 `BiliSwift.app` 拖入“应用程序”。如果已有旧版在运行，请先按 **⌘Q** 退出。
3. 打开哔哩助理。可以先用游客模式浏览，也可以用哔哩哔哩手机客户端扫码登录。

> [!NOTE]
> 此版本使用临时签名，尚未经过 Apple 公证，macOS 可能会拦截首次打开。请确认下载来源，也可以按下方步骤核对安装包，或[从源码构建](#开发)。

<details>
<summary>核对下载文件的 SHA-256</summary>

把同一 Release 中的 `.zip` 和 `.zip.sha256` 文件放在同一目录。在该目录打开终端，运行以下命令，输出 `OK` 表示文件与发布时一致。

```sh
shasum -a 256 -c BiliSwift-0.1.0-macOS-universal.zip.sha256
```

</details>

### 播放兼容性

安装包包含两种处理器架构，应用会根据运行环境选择播放器。

| 运行环境 | 默认播放器 | 视频与直播 |
| --- | --- | --- |
| Apple Silicon，macOS 27.2 及以上 | mpv | 支持 DASH 视频，直播优先使用 FLV |
| Apple Silicon，macOS 14 至 27.1 | AVPlayer | 单段 MP4 视频、HLS 直播 |
| Intel Mac，macOS 14 及以上 | AVPlayer | 单段 MP4 视频、HLS 直播 |

内置的 mpv 框架只支持第一行的环境。系统播放器可选的画质可能较少，部分片源无法播放。画质和大会员权限以 B 站实际返回的结果为准。Intel 和旧版 macOS 尚未实机验证。

## 使用

### 从首页到播放页

- **搜索**　按 **⌘F** 输入关键词，或直接粘贴 BV 号、视频链接和直播间链接。
- **播放**　双击画面进入视频全屏。想保留评论和导航，可以使用页面全屏。拖动进度条会预览落点，有分章时可点进度条旁的“章节”直接跳转。
- **互动**　在播放器下方查看简介和播放数据，点头像或昵称进入 UP 主主页。单击点赞或取消点赞，按住点赞约 0.8 秒会弹出三连确认框，确认后才投币。
- **续播**　登录后可从观看历史继续上次的分集。游客进度保存在本机。右键视频卡片可选择无痕播放。

### 动态、直播与消息

登录后，可以按 UP 主筛选动态，在“关注开播”里找正在直播的主播，或从消息中心查看回复、提及、点赞、私信和系统通知。

直播聊天目前只支持接收。私信可以在已有会话中发送文字，暂不支持主动新建会话或发送图片。文章会用浏览器打开，视频下载和独立追番功能尚未接入。

### AI 助手

在播放页右侧打开 **AI 助手**。登录后可以直接查看 B 站为当前分集提供的总结，无需配置额外的模型服务。

需要自己总结、分析热评或提问时，在 **设置 → AI 服务** 选择 Apple 智能、Ollama，或添加 DeepSeek、Qwen、GLM、Kimi、MiMo 等服务。API 密钥保存在这台 Mac 的钥匙串中。

选择第三方服务后，只有主动发起生成才会发送标题、简介、可用字幕和问题。视频评价还会附上热门评论正文。第三方服务可能收费。标有 **Apple 智能** 的简介摘要仅在本机处理。

### 常用快捷键

| 操作 | 快捷键 |
| --- | --- |
| 搜索、返回、刷新 | ⌘F、⌘[、⌘R |
| 推荐、收藏、稍后再看、历史 | ⌘1 至 ⌘4 |
| 动态、直播、消息 | ⌘5 至 ⌘7 |
| 播放或暂停 | 空格 |
| 快退、快进 | ⌥⌘←、⌥⌘→ |
| 调整音量 | ↑、↓ |
| 上一章、下一章 | ⇧⌘←、⇧⌘→ |
| 切换弹幕、截图 | ⇧⌘D、⇧⌘S |
| 页面全屏、视频全屏 | ⌃⌘F、⇧⌘F |
| 打开设置 | ⌘, |

默认情况下，关闭窗口会停止播放，应用留在 Dock。点 Dock 图标或按 **⌘N** 可重新打开主窗口。更多选项见[使用与开发指南](docs/guide.md)。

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

部分测试会访问 B 站公开接口。构建脚本会替换同路径的旧产物。双架构构建和隔离调试方法见[开发指南](docs/guide.md#构建与验证)。

| 模块 | 用途 |
| --- | --- |
| [BiliApp](Sources/BiliApp) | SwiftUI 界面、AppKit 窗口、系统媒体控制和 AI 助手 |
| [BiliKit](Sources/BiliKit) | 登录、内容接口、账号互动、直播与消息 |
| [BiliPlayer](Sources/BiliPlayer) | mpv 和 AVPlayer 播放、渲染及切换 |
| [BiliDanmaku](Sources/BiliDanmaku) | 弹幕排版、轨道分配和绘制 |
| [CLibmpv](Sources/CLibmpv) | 按运行环境加载 libmpv 的 C 接口 |

## 交流与反馈

欢迎在 [Issues](https://github.com/zgqwex/Bili.Swift/issues) 里分享使用体验。报告播放问题时，请附上 macOS 版本、芯片型号、应用版本、播放器类型和复现步骤。如果问题只出现在特定视频，也请附上 BV 号和分集。截图前请遮住登录二维码、私信和密钥。

## 特别鸣谢

### [Richasy](https://github.com/Richasy) · 原作作者

感谢你创造了 [Bili.Copilot](https://github.com/Richasy/Bili.Copilot)，也感谢你把它的源码和设计分享出来。看视频时，能在侧栏里读评论、挑分集，始终把画面留在眼前。这样一个看似平常的细节，正是我们想把哔哩助理带到 Mac 上的原因。谢谢你为这个项目打下的基础。

同样感谢所有参与原项目的贡献者。应用图标和站内标志沿用原作美术素材，随应用附带[素材来源说明](Sources/BiliApp/Resources/BiliCopilot-NOTICE.txt)和[原项目许可](Sources/BiliApp/Resources/BiliCopilot-LICENSE.txt)。

### OpenAI Codex · AI 编程助手

特别感谢 Codex 一路参与 Bili.Swift 的开发。从对照 WinUI 的实现、编写 Swift 代码，到排查封面加载顺序、区分点赞和长按三连，再到为第一个发布版跑完测试、核对安装包，这些细节里都有它的参与。

感谢 [bili-kernel](https://github.com/Richasy/bili-kernel) 提供的接口实现参考，以及 [mpv](https://github.com/mpv-player/mpv)、[mpv-core](https://github.com/lonelyice521/mpv-core) 和 [FFmpeg](https://ffmpeg.org/) 项目为视频播放提供的支持。
