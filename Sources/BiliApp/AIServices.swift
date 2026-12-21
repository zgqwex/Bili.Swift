import BiliKit
import Security
import SwiftUI

struct AIProfile: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var address: String
    var model = ""
    var models: [String] = []
    var hasKey = false

    func client() throws -> AIChat {
        try AIChat(address: address, key: hasKey ? AIKeys.read(self) : "")
    }
}

/// Keep the exact destination alongside the secret. Editing a service address
/// never transfers its credential to the replacement endpoint.
private enum AIKeys {
    private struct Credential: Codable { let address: String; let token: String }

    private static func query(_ profile: AIProfile) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "local.develop.BiliSwift") + ".ai",
         kSecAttrAccount as String: profile.id]
    }

    static func read(_ profile: AIProfile) throws -> String {
        var params = query(profile)
        params[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(params as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let credential = try? JSONDecoder().decode(Credential.self, from: data),
              credential.address == profile.address else {
            throw AIServiceError("无法从钥匙串读取此地址的密钥，请重新配置。")
        }
        return credential.token
    }

    static func write(_ key: String, for profile: AIProfile) throws {
        let query = query(profile)
        let data = try JSONEncoder().encode(Credential(address: profile.address, token: key))
        let fields = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(fields) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AIServiceError("密钥未保存，请检查钥匙串访问权限。") }
    }

    static func delete(_ profile: AIProfile) throws {
        let status = SecItemDelete(query(profile) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AIServiceError("无法从钥匙串删除密钥。")
        }
    }
}

@MainActor
final class AIServices: ObservableObject {
    static let shared = AIServices()
    private static let listKey = "BiliSwift.ai.profiles"
    private static let choiceKey = "BiliSwift.ai.selected"
    @Published private(set) var profiles: [AIProfile]
    @Published private(set) var selectedID: String
    var selected: AIProfile? { profiles.first { $0.id == selectedID } }

    init() {
        profiles = (try? JSONDecoder().decode([AIProfile].self,
                    from: UserDefaults.standard.data(forKey: Self.listKey) ?? Data())) ?? []
        selectedID = UserDefaults.standard.string(forKey: Self.choiceKey) ?? ""
    }

    func select(_ id: String) {
        selectedID = id
        UserDefaults.standard.set(id, forKey: Self.choiceKey)
    }

    func selectModel(_ model: String) {
        guard let index = profiles.firstIndex(where: { $0.id == selectedID }) else { return }
        profiles[index].model = model
        persist()
    }

    func save(_ draft: AIProfile, key: String, removeKey: Bool) throws {
        var profile = draft
        profile.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.model = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !profile.name.isEmpty, !profile.model.isEmpty else { throw AIServiceError("请填写服务名称和模型 ID。") }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try AIChat(address: profile.address, key: key)
        if !key.isEmpty {
            try AIKeys.write(key, for: profile)
            profile.hasKey = true
        } else if let old = profiles.first(where: { $0.id == profile.id }), old.hasKey {
            if removeKey {
                try AIKeys.delete(old)
                profile.hasKey = false
            } else if profile.address != old.address {
                throw AIServiceError("地址已更改，请填写新密钥或选择移除原密钥。")
            }
        }
        if !profile.models.contains(profile.model) { profile.models.insert(profile.model, at: 0) }
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[index] = profile }
        else { profiles.append(profile) }
        persist()
        select(profile.id)
    }

    func delete(_ profile: AIProfile) throws {
        if profile.hasKey { try AIKeys.delete(profile) }
        profiles.removeAll { $0.id == profile.id }
        if selectedID == profile.id { select("") }
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: Self.listKey)
    }
}

struct AIServiceMenu: View {
    @ObservedObject var services: AIServices
    var body: some View {
        Menu {
            Picker("服务", selection: Binding(get: { services.selectedID }, set: services.select)) {
                Text("Apple 智能").tag("")
                ForEach(services.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }.pickerStyle(.inline)
            if let selected = services.selected, selected.models.count > 1 {
                Divider()
                Picker("模型", selection: Binding(get: { selected.model }, set: services.selectModel)) {
                    ForEach(selected.models, id: \.self) { Text($0).tag($0) }
                }
            }
        } label: {
            Text(services.selected?.name ?? "Apple 智能").lineLimit(1)
        }
        .accessibilityLabel("选择 AI 服务和模型")
    }
}

struct AIServiceSettings: View {
    @ObservedObject private var services = AIServices.shared
    @State private var adding = false
    @State private var editing: AIProfile?
    @State private var removing: AIProfile?
    @State private var error: String?

    var body: some View {
        SettingCard("cpu", "当前服务", "可添加多个服务，在播放器中切换。API 密钥保存在这台 Mac 的钥匙串中。") {
            AIServiceMenu(services: services).frame(width: 156)
            Button { adding = true } label: { Label("添加服务", systemImage: "plus") }
                .fixedSize()
        }
        ForEach(services.profiles) { profile in
            SettingCard("network", profile.name, "\(profile.model)  ·  \(URL(string: profile.address)?.host ?? "")") {
                if services.selectedID == profile.id {
                    Label("使用中", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accentBlue)
                } else {
                    Button("使用") { services.select(profile.id) }
                }
                Button("编辑") { editing = profile }
                Button("移除", role: .destructive) { removing = profile }
            }
        }
        if let error { Text(error).foregroundStyle(.red) }
        Text("兼容 Chat Completions。仅在你发起生成时发送标题、简介、当前分集字幕和问题，评价还会附加热门评论正文。第三方服务可能计费。")
            .font(.callout).foregroundStyle(.secondary).padding(.vertical, 6)
            .sheet(isPresented: $adding) { AIServicePicker(services: services) }
            .sheet(item: $editing) { profile in
                AIProfileEditor(services: services, draft: profile)
            }
            .confirmationDialog("移除服务及其钥匙串密钥？", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { profile in
                Button("移除 \(profile.name)", role: .destructive) {
                    do { try services.delete(profile); error = nil }
                    catch { self.error = error.localizedDescription }
                }
                Button("取消", role: .cancel) {}
            }
    }
}

struct AIProfileEditor: View {
    let services: AIServices
    @State var draft: AIProfile
    var preset: AIServicePreset? = nil
    var back: (() -> Void)? = nil
    @State private var expanded = false
    @FocusState private var focusKey: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var removeKey = false
    @State private var status = ""
    @State private var failed = false
    @State private var testingModel = false
    @State private var test: Task<Void, Never>?

    private var simple: Bool { preset?.model.isEmpty == false }
    private var tokenPlan: Bool { draft.address == AIServicePreset.tokenPlan.address }
    private var keyPlaceholder: String {
        if draft.hasKey { return "已保存，留空保留" }
        switch URL(string: draft.address)?.host {
        case "api.xiaomimimo.com": return "粘贴按量付费密钥（sk- 开头）"
        case "token-plan-cn.xiaomimimo.com": return "粘贴套餐专用密钥（tp- 或 ttp- 开头）"
        case "spark-api-open.xf-yun.com": return "粘贴讯飞 HTTP 接口的 APIPassword"
        default: return simple ? "粘贴服务商提供的 API Key" : "本机免密服务可留空"
        }
    }
    private var needsKey: Bool {
        simple && !draft.hasKey && key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                if let back {
                    Button(action: back) { Image(systemName: "chevron.left") }
                        .accessibilityLabel("返回服务列表").help("返回服务列表")
                }
                Text(preset?.name ?? "编辑服务").font(.title2.bold())
            }
            if tokenPlan {
                VStack(alignment: .leading, spacing: 4) {
                    Label("小米将 Token Plan 限于编程工具，视频总结请使用 MiMo API。", systemImage: "info.circle")
                    Link("查看小米套餐使用说明", destination: URL(string: "https://mimo.mi.com/platform/docs/zh-CN/price/tokenplan/subscription")!)
                }.font(.callout)
            }
            VStack(alignment: .leading, spacing: 13) {
                if simple {
                    Label(draft.model.isEmpty ? "请选择模型" : draft.model, systemImage: "cpu")
                        .font(.headline).lineLimit(1)
                    Text(draft.address).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    Divider()
                }
                Text("API 密钥").font(.headline)
                SecureField(keyPlaceholder, text: $key)
                    .focused($focusKey).disabled(removeKey).controlSize(.large)
                if draft.hasKey {
                    Toggle("移除原密钥", isOn: $removeKey).onChange(of: removeKey) { key = "" }
                }
                if simple {
                    DisclosureGroup("更改模型、地址或名称", isExpanded: $expanded) {
                        details.padding(.top, 10)
                    }
                } else {
                    details
                }
            }
            .textFieldStyle(.roundedBorder).disabled(test != nil)
            .padding(16).background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
            .onChange(of: draft.model) { if testingModel { status = "" } }
            .onChange(of: key) { status = "" }
            .onChange(of: removeKey) { status = "" }
            Text("保存不会发起请求。测试连接会发送一条简短消息，可能计费。")
                .font(.callout).foregroundStyle(.secondary)
            if !status.isEmpty {
                Text(status).font(.callout).foregroundStyle(failed ? Color.red : Theme.accentBlue)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("测试连接") { run(list: false) }.disabled(test != nil || draft.model.isEmpty || needsKey)
                if test != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存并使用") {
                    do {
                        try services.save(draft, key: key, removeKey: removeKey)
                        dismiss()
                    } catch { failed = true; status = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(test != nil || needsKey)
            }
        }
        .padding(24).frame(width: preset == nil ? 560 : 680)
        .background(Theme.windowBackground)
        .onAppear { focusKey = simple }
        .onDisappear { test?.cancel() }
    }

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                Text("服务名称")
                TextField("名称", text: $draft.name)
            }
            GridRow {
                Text("服务地址")
                TextField("https://example.com/v1", text: $draft.address)
                    .onChange(of: draft.address) {
                        draft.models = []
                        key = ""
                        status = ""
                    }
            }
            GridRow {
                Text("模型 ID")
                HStack {
                    TextField("填写或从列表中选择", text: $draft.model)
                    if !draft.models.isEmpty {
                        Menu("选择模型") {
                            ForEach(draft.models, id: \.self) { id in
                                Button(id) { draft.model = id }
                            }
                        }.fixedSize()
                    }
                    Button("获取模型") { run(list: true) }.disabled(needsKey)
                }
            }
        }
    }

    private func run(list: Bool) {
        testingModel = !list
        status = ""
        failed = false
        test = Task {
            defer { test = nil }
            do {
                let client = try key.isEmpty && !removeKey ? draft.client() : AIChat(address: draft.address, key: key)
                if list {
                    let ids = try await client.models()
                    draft.models = ids
                    if draft.model.isEmpty { draft.model = ids[0] }
                    status = ids.contains(draft.model) ? "已读取 \(ids.count) 个模型" : "已读取 \(ids.count) 个模型，当前 ID 不在列表中，请确认模型权限或重新选择。"
                } else {
                    try await client.complete(model: draft.model, instructions: "只回复 OK。", input: "测试连接", stream: false) { _ in }
                    status = "连接成功，模型已响应。"
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                status = error.localizedDescription
            }
        }
    }
}
