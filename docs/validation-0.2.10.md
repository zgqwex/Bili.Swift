# 0.2.10 模型服务卡片和分章跳转

2026-12-21 在 Apple M4、macOS 27.3 上验证。Xcode 和 SwiftPM 分别运行同一套 49 项测试，全部通过。Release 0.2.10（12）包含 arm64 和 x86_64，打包后通过本机签名与资源校验。Intel 仅验证构建。

## 添加服务

![选择服务](ai-services-0.2.10.png)

13 个云端预设均可修改地址和模型。下表列出选择卡片时的默认值，实际可用性取决于服务区域、套餐和账号权限。

| 服务与官方资料 | API 根地址 | 模型 ID |
| --- | --- | --- |
| [MiMo API](https://mimo.mi.com/models/en-US/mimo-v2.6-flash) | `https://api.xiaomimimo.com/v1` | `mimo-v2.6-flash` |
| [MiMo Token Plan](https://mimo.mi.com/platform/docs/zh-CN/quick-start/first-api-call) | `https://token-plan-cn.xiaomimimo.com/v1` | `mimo-v2.6-flash` |
| [DeepSeek](https://api-docs.deepseek.com/zh-cn/) | `https://api.deepseek.com` | `deepseek-flash` |
| [Qwen · 百炼北京](https://help.aliyun.com/zh/model-studio/model-calling-in-sub-workspace) | `https://dashscope.aliyuncs.com/compatible-mode/v1` | `qwen-plus` |
| [智谱 GLM](https://docs.bigmodel.cn/cn/guide/models/free/glm-4.7-flash) | `https://open.bigmodel.cn/api/paas/v4` | `glm-4.7-flash` |
| [Kimi · 中国内地](https://platform.kimi.com/docs/get-api-key) | `https://api.moonshot.cn/v1` | `kimi-k3.1-pro` |
| [豆包 · 火山方舟北京](https://console.volcengine.com/ark/region%3Acn-beijing/model/detail?Id=doubao-seed-2-0-lite) | `https://ark.cn-beijing.volces.com/api/v3` | `doubao-seed-2-0-lite-260428` |
| [MiniMax · 中国内地](https://platform.minimax.cn/docs/api-reference/text-openai-api) | `https://api.minimax.cn/v1` | `MiniMax-M4` |
| [腾讯混元](https://cloud.tencent.com/document/product/1729/111007) | `https://api.hunyuan.cloud.tencent.com/v1` | `hunyuan-turbos-latest` |
| [百度千帆](https://cloud.baidu.com/doc/qianfan-api/s/wmwbl48n4) | `https://qianfan.baidubce.com/v2` | `ernie-4.5-turbo-32k` |
| [讯飞星火 X2](https://www.xfyun.cn/doc/spark/X1http.html) | `https://spark-api-open.xf-yun.com/x2` | `spark-x` |
| [硅基流动](https://docs.siliconflow.cn/docs/userguide/guides/batch) | `https://api.siliconflow.cn/v1` | `deepseek-ai/DeepSeek-V3.2` |
| [OpenAI](https://developers.openai.com/api/docs/models/gpt-5.4-mini) | `https://api.openai.com/v1` | `gpt-5.4-mini` |

另有 [Ollama](https://docs.ollama.com/api/openai-compatibility) 和自定义服务卡片。前者预填 `http://127.0.0.1:11434/v1`，需要本地模型。后者可接入其他 Chat Completions 兼容地址。

- 小米两种服务的密钥不可混用。应用会在本地提示已知前缀与地址不匹配的情况。[小米套餐说明](https://mimo.mi.com/platform/docs/zh-CN/price/tokenplan/subscription)将 Token Plan 限于编程工具，视频总结与问答请选 MiMo API。讯飞使用 HTTP 接口的 APIPassword。
- 在独立测试窗口检查了 680 × 517 点的卡片弹窗和深浅色布局。填入临时密钥后返回并切换到其他服务，输入框已清空。用临时密钥保存 Qwen 预设后，验证服务地址、默认模型和钥匙串读取，随即删除测试配置。
- 不带密钥访问 13 个预设的模型列表地址，12 个返回 HTTP 401，千帆返回 HTTP 403。验证了服务器响应，未验证真实账号的模型权限、生成质量和计费。未向云模型发送视频资料。

## 分章与进度

- 在独立游客窗口静音播放[带原生章节的视频](https://www.bilibili.com/video/BV1Nk4y1w7uF)，读取到 9 个章节。暂停后点击信息栏的 2:15，mpv 报告 135 秒。在同一窗口切换到视频全屏布局，从控制栏弹出目录中选择 3:04，报告 184 秒。两次均保持暂停。测试没有切换桌面空间。
- 播放 [Python 课程](https://www.bilibili.com/video/BV1wD4y1o7AS)时，向测试窗口回放此前获取的 B 站总结数据。播放器接收 0:01 和 2:02 两个分章。点击 2:02 后约 0.82 秒读到 122.77 秒。切换分集后清除旧目录，旧分集返回的结果不会写入新分集。
- 在有章节刻度的测试进度条上拖动三次，分别检查普通、长标题、超过一小时的预览。三次均在松手后各定位一次，长标题截短时完整保留时间。
- 单元测试覆盖无效与重复章节、越界时间、简介时间格式、字幕和章节独立解析、仅采用字幕内存在的模型时间点，以及 MiMo 两种密钥的误用提示。AI 自生成分章通过合成字幕和模型响应验证。
