import SwiftUI

struct TranslationSettingsView: View {
    @AppStorage(TranslationOptions.engineKey) private var engine = TranslationEngine.apple
    @AppStorage(TranslationOptions.targetKey) private var target: TranslationTarget?
    @State private var key = ""
    @State private var saved = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                Picker("引擎", selection: $engine) {
                    ForEach(TranslationEngine.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("目标语言", selection: $target) {
                    Text("智能翻译（推荐）").tag(nil as TranslationTarget?)
                    Divider()
                    ForEach(TranslationTarget.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            } footer: {
                if target == nil {
                    Text("中文译为英文，其他语言译为简体中文。混合文本按主要语言判断。")
                } else {
                    Text("自动识别原文语言，始终译为所选语言。")
                }
            }
            .disabled(busy)
            if engine == .apple {
                Section {
                    Label("本机翻译", systemImage: "checkmark.shield")
                } footer: {
                    Text("首次使用可能需要下载语言包。离线可用，不会自动切换到 DeepL。")
                }
            } else {
                Section {
                    SecureField(saved ? "输入新密钥以替换" : "粘贴 DeepL API 密钥", text: $key)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        if saved {
                            Label("已存入钥匙串", systemImage: "key.fill").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if saved {
                            Button("删除", role: .destructive) { confirmDelete = true }
                                .confirmationDialog("从钥匙串删除 DeepL 密钥？", isPresented: $confirmDelete) {
                                    Button("删除密钥", role: .destructive) { update { try $0.delete() } }
                                }
                        }
                        Button(saved ? "替换密钥" : "保存密钥") {
                            let value = key
                            update { try $0.save(value) }
                        }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                } header: {
                    Text("DeepL API 密钥")
                } footer: {
                    Text("支持 Free 和 Pro 密钥，仅存于本机钥匙串。翻译时会将选文发送至 DeepL 并使用你的额度。")
                }.disabled(busy)
            }
        }
        .formStyle(.grouped)
        .onChange(of: engine, initial: true) {
            key = ""
            if engine == .deepL { update { _ in } }
        }
        .onDisappear { key = "" }
    }

    private func update(_ action: @escaping @Sendable (DeepLKeychain) throws -> Void) {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                saved = try await Task.detached {
                    let store = DeepLKeychain()
                    try action(store)
                    return try store.hasKey()
                }.value
                key = ""
            } catch { self.error = error.localizedDescription }
        }
    }
}
