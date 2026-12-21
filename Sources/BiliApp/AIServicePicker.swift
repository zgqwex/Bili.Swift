import SwiftUI

/// Presets contain public configuration only. Every selection creates a fresh
/// profile so two accounts at the same provider never share a Keychain item.
struct AIServicePreset: Identifiable {
    let name: String
    let detail: String
    let mark: String
    let tint: Color
    let address: String
    let model: String
    var id: String { address }
    var draft: AIProfile { AIProfile(name: name, address: address, model: model) }

    private init(_ name: String, _ detail: String, _ mark: String, _ tint: Color, _ address: String, _ model: String) {
        self.name = name
        self.detail = detail
        self.mark = mark
        self.tint = tint
        self.address = address
        self.model = model
    }

    static let mimo = Self("MiMo API", "小米 · 按量付费", "Mi", .orange,
                           "https://api.xiaomimimo.com/v1", "mimo-v2.6-flash")
    static let tokenPlan = Self("MiMo Token Plan", "小米 · 仅限编程工具", "Mi", .orange,
                                "https://token-plan-cn.xiaomimimo.com/v1", "mimo-v2.6-flash")
    static let all: [Self] = [
        mimo, tokenPlan,
        Self("DeepSeek", "深度求索", "D", .blue, "https://api.deepseek.com", "deepseek-flash"),
        Self("Qwen", "通义千问 · 百炼北京", "Q", .purple,
             "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus"),
        Self("GLM", "智谱开放平台", "GL", .indigo,
             "https://open.bigmodel.cn/api/paas/v4", "glm-4.7-flash"),
        Self("Kimi", "月之暗面 · 中国内地", "K", .primary, "https://api.moonshot.cn/v1", "kimi-k3.1-pro"),
        Self("豆包", "火山方舟 · 北京", "豆", .blue,
             "https://ark.cn-beijing.volces.com/api/v3", "doubao-seed-2-0-lite-260428"),
        Self("MiniMax", "稀宇科技 · 中国内地", "M", .pink, "https://api.minimax.cn/v1", "MiniMax-M4"),
        Self("混元", "腾讯云", "元", .teal, "https://api.hunyuan.cloud.tencent.com/v1", "hunyuan-turbos-latest"),
        Self("文心", "百度智能云 · 千帆", "文", .indigo, "https://qianfan.baidubce.com/v2", "ernie-4.5-turbo-32k"),
        Self("星火 X2", "科大讯飞 · HTTP", "星", .blue, "https://spark-api-open.xf-yun.com/x2", "spark-x"),
        Self("硅基流动", "SiliconFlow · 中国内地", "SF", .purple,
             "https://api.siliconflow.cn/v1", "deepseek-ai/DeepSeek-V3.2"),
        Self("OpenAI", "GPT 系列", "AI", .green, "https://api.openai.com/v1", "gpt-5.4-mini"),
        Self("Ollama", "本机已安装的模型", "O", .secondary, "http://127.0.0.1:11434/v1", ""),
        Self("自定义服务", "兼容 Chat Completions", "+", Theme.accentBlue, "", "")
    ]
}

struct AIServicePicker: View {
    let services: AIServices
    @Environment(\.dismiss) private var dismiss
    @State private var selected: AIServicePreset?

    var body: some View {
        Group {
            if let selected {
                AIProfileEditor(services: services, draft: selected.draft, preset: selected,
                                back: { self.selected = nil })
                    .id(selected.id)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text("添加 AI 服务").font(.title2.bold())
                    Text("选择云服务后只需填写密钥。服务地址和默认模型均可修改。")
                        .foregroundStyle(Theme.textSecondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(AIServicePreset.all) { preset in
                            ServiceCard(preset: preset) { selected = preset }
                        }
                    }
                    HStack {
                        Label("密钥仅保存在这台 Mac 的钥匙串中", systemImage: "lock")
                            .font(.callout).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }
                .padding(24)
            }
        }
        .frame(width: 680)
        .background(Theme.windowBackground)
    }
}

private struct ServiceCard: View {
    let preset: AIServicePreset
    let choose: () -> Void
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
        Button(action: choose) {
            HStack(spacing: 10) {
                Text(preset.mark)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(preset.tint)
                    .frame(width: 36, height: 36)
                    .background(preset.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(preset.name).font(Theme.title(14)).foregroundStyle(Theme.textPrimary)
                    Text(preset.detail).font(Theme.caption(11)).foregroundStyle(Theme.textSecondary)
                }.lineLimit(1).minimumScaleFactor(0.9)
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(hovered ? Theme.cardHover : Theme.cardBackground, in: shape)
            .overlay(shape.strokeBorder(hovered ? Theme.accentBlue : Theme.border, lineWidth: hovered ? 1.5 : 0.75))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help([preset.address, preset.model].filter { !$0.isEmpty }.joined(separator: "\n"))
    }
}
