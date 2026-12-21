import BiliKit
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

enum SummaryService {
    static let promptKey = "BiliSwift.summaryPrompt"
    static let streamKey = "BiliSwift.streamSummary"
    static let defaultPrompt = "请用中文概括视频标题和简介，列出最多三个要点。仅根据提供的文字作答，信息不足时请明确说明。"

    static var unavailable: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.deviceNotEligible): return "这台 Mac 当前不支持系统语言模型。"
            case .unavailable(.appleIntelligenceNotEnabled): return "请在系统设置中启用 Apple 智能。"
            case .unavailable(.modelNotReady): return "系统语言模型正在准备，请稍后重试。"
            default: return "系统语言模型暂不可用。"
            }
        }
        #endif
        return "使用系统语言模型需要支持 Apple 智能的 Mac 和 macOS 26 或更高版本。"
    }
}

struct AISettings: View {
    @State private var template = VideoPrompt.summary
    @AppStorage(SummaryService.streamKey) private var streaming = true
    @State private var unavailable = SummaryService.unavailable

    var body: some View {
        SettingHeading("模型服务")
        AIServiceSettings()
        SettingCard("apple.logo", "Apple 智能", unavailable ?? "使用 Mac 上的系统语言模型，仅在你点按生成时运行。") {
            Label(unavailable == nil ? "可用" : "不可用", systemImage: unavailable == nil ? "checkmark.circle.fill" : "info.circle")
                .foregroundStyle(unavailable == nil ? Theme.accentBlue : Theme.textSecondary)
            Button("重新检测") { unavailable = SummaryService.unavailable }
        }
        SettingCard("text.line.first.and.arrowtriangle.forward", "流式响应", "生成时逐步显示回答。关闭后一次显示完整结果。") {
            Toggle("流式响应", isOn: $streaming).toggleStyle(.switch).labelsHidden()
        }
        SettingHeading("提示词模板")
        Picker("用途", selection: $template) {
            ForEach(VideoPrompt.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 440).padding(.bottom, 6)
        PromptEditor(template: template).id(template)
    }
}

private struct PromptEditor: View {
    let template: VideoPrompt
    @AppStorage private var prompt: String

    init(template: VideoPrompt) {
        self.template = template
        _prompt = AppStorage(wrappedValue: template.standard, template.key)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(template.rawValue, systemImage: "sparkles").font(Theme.title(14))
                Spacer()
                Button("恢复默认") { prompt = template.standard }.disabled(prompt == template.standard)
            }
            Text(template == .description ? "在播放页的“信息”中使用，系统模型最多读取标题和简介的前 1,500 个字符。" : "应用会自动附加当前分集的资料。请在这里填写希望模型完成的任务和回答格式。")
                .foregroundStyle(Theme.textSecondary).font(Theme.caption(12))
            TextEditor(text: $prompt).font(Theme.body(13)).frame(height: 95).padding(7)
                .scrollContentBackground(.hidden).background(Theme.windowBackground, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(template.rawValue + "提示词")
                .onChange(of: prompt) { if prompt.count > 500 { prompt = String(prompt.prefix(500)) } }
            Text(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "留空时使用默认提示词" : "\(prompt.count) / 500")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(18).background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border, lineWidth: 0.6))
    }
}

struct DescriptionSummary: View {
    let detail: VideoDetail
    @AppStorage(SummaryService.promptKey) private var prompt = SummaryService.defaultPrompt
    @AppStorage(SummaryService.streamKey) private var streaming = true
    @State private var unavailable = SummaryService.unavailable
    @State private var output = ""
    @State private var generating = false
    @State private var copied = false

    private var instructions: String {
        prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? SummaryService.defaultPrompt : prompt
    }
    private var source: String { "视频标题\n\(detail.title)\n\n视频简介\n\(detail.description)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if unavailable == nil {
                    Button { generating.toggle() } label: {
                        Label(generating ? "停止" : "简介摘要", systemImage: generating ? "stop.fill" : "sparkles")
                    }
                }
                Button(copied ? "已复制" : "复制摘要提示词") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(instructions + "\n\n" + source, forType: .string)
                }.help("复制提示词、标题和简介")
            }.controlSize(.small)
            if generating && output.isEmpty { ProgressView().controlSize(.small) }
            if !output.isEmpty { Text(output).textSelection(.enabled).font(.callout) }
        }
        .task(id: generating) {
            guard generating else { return }
            output = ""
            #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                do {
                    let session = LanguageModelSession(instructions: instructions)
                    let input = String(source.prefix(1500))
                    if streaming {
                        for try await part in session.streamResponse(to: input) {
                            guard !Task.isCancelled else { return }
                            output = part.content
                        }
                    } else {
                        let reply = try await session.respond(to: input)
                        guard !Task.isCancelled else { return }
                        output = reply.content
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    output = "暂时无法生成摘要，可复制提示词和简介。"
                }
            }
            #endif
            generating = false
        }
        .onAppear { unavailable = SummaryService.unavailable }
        .onDisappear { generating = false }
        .onChange(of: prompt) { copied = false; output = ""; generating = false }
    }
}
