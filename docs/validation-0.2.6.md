# 0.2.6 动态、图标与全屏验证

2026-12-21，在 Apple M4、macOS 27.3 上验证。Xcode 和 SwiftPM 各执行 34 项测试，均通过。

## 关注动态

[WinUI 选择器](https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/Controls/Moment/MomentHeader.xaml)绑定两个[独立的视图模型](https://github.com/Richasy/Bili.Copilot/blob/896a06290ba440cb17776d292dff119bbd3383d6/src/Desktop/BiliCopilot.UI/ViewModels/View/MomentPageViewModel/MomentPageViewModel.cs)，通过 `LastMomentSectionIsVideo` 读写选择。Mac 版用 SwiftUI 分段控件，保存选择。两个列表分别请求 `/x/polymer/web-dynamic/v1/feed/all`，使用自己的分页游标。

- 只读请求已登录账号，`type=all` 前两页合计 41 条不同动态，其中 6 条转发均有原动态。使用 `type=video` 分别收到 20、20 条，按视频编号去重后共 39 条。
- 从 `/x/polymer/web-dynamic/v1/portal` 读取 39 位近期更新的 UP 主。选取其中一位以 `host_mid` 筛选，12 条结果的作者均匹配。这些数字只代表测试当时的返回值。
- 用合成内容检查浅色、深色、图文和转发样式。综合 → 仅视频 → 综合的切换过程中，两个列表各取一次首屏。用 [MomentTests](../Tests/BiliKitTests/MomentTests.swift) 验证缺失条目、重复游标、筛选、刷新失败重试和登录失效等情形。

## 视频全屏

独立偏好域，游客静音，使用正式应用相同的前台窗口策略，播放 BV1xx411c7mD。最初使用后台辅助应用测试时，系统曾提前退出全屏。改用前台窗口后，两个引擎都保持到主动退出。以下为实际视频视图尺寸，单位为点。

| 操作 | mpv | AVPlayer |
| --- | --- | --- |
| 普通窗口中的视频 | 605 × 340.5 | 605 × 340.5 |
| 进入视频全屏 | 2560 × 1440 | 2560 × 1440 |
| Esc 回到普通窗口 | 605 × 340.5 | 605 × 340.5 |
| 进入页面全屏 | 2095 × 1178.5 | 2095 × 1178.5 |
| 从页面全屏进入视频全屏 | 2560 × 1440 | 2560 × 1440 |
| Esc 回到页面全屏 | 2095 × 1178.5 | 2095 × 1178.5 |

mpv 测试向该窗口直接发送双击、窗口图标和对角箭头的鼠标事件。AVPlayer 测试调用相同切换逻辑，检查空闲后控制条隐藏。两次测试都向测试窗口发送 Esc。全程比较播放器实例、详情模型和媒体时间，两个实例均保持不变，播放进度持续前进。该验证不测量逐帧丢帧率。

## 图标和应用包

[高清素材](../Artwork/BiliCopilot.png)与原项目的 Git 文件对象一致。对打包的 [AppIcon.icns](../Sources/BiliApp/Resources/AppIcon.icns) 反向转换，确认 16、32、128、256、512 点各有 1× 和 2× 透明图像。更新原路径应用注册后，NSWorkspace 对调试版和发布版均返回下图。

![系统读取的应用图标](icon-macos-0.2.6.png)

Xcode Release 主程序包含 arm64 和 x86_64，最低系统版本 14.0，本机深度签名校验通过。另在临时目录验证 SwiftPM 打包脚本能生成带相同图标的当前架构应用。未在 Intel 或低版本 macOS 上实测。
