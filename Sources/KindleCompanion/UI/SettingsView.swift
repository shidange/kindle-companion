import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: CompanionModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("设置")
                        .font(.system(size: 16, weight: .semibold))
                    Text("DeepSeek API")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    model.closeSettings()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 27, height: 27)
                        .background(Color.primary.opacity(0.055), in: Circle())
                }
                .buttonStyle(.plain)
                .help("关闭设置")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()
                .opacity(0.35)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    settingsSection("API Key") {
                        SecureField("sk-…", text: $model.apiKeyDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(10)
                            .background(
                                Color(nsColor: .textBackgroundColor).opacity(0.76),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                            )

                        Text("Key 只保存在本机 macOS Keychain 中。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    settingsSection("模型") {
                        Picker("模型", selection: $model.modelDraft) {
                            ForEach(DeepSeekModel.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .tint(Theme.accent)

                        Text(model.modelDraft.detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)

                        Toggle("深度思考", isOn: $model.deepThinkingDraft)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(Theme.accent)
                            .font(.system(size: 12, weight: .medium))

                        Text("开启后回答更深入，但会更慢；日常翻译和总结建议关闭。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    settingsSection("高级") {
                        Text("API 地址")
                            .font(.system(size: 11, weight: .medium))
                        TextField("https://api.deepseek.com", text: $model.baseURLDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(9)
                            .background(
                                Color(nsColor: .textBackgroundColor).opacity(0.76),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                            )
                        Text("默认使用 DeepSeek 官方地址，通常不需要修改。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lock")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 1)
                        Text("每次请求只发送 Kindle 当前可见页和你的问题，不会上传整本书。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(18)
            }

            Divider()
                .opacity(0.35)

            HStack {
                Button("清除 Key") {
                    model.clearAPIKey()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

                Spacer()

                Button("保存") {
                    model.saveSettings()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.regular)
                .keyboardShortcut(.return, modifiers: [.command])
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
        }
        .background(Theme.panelBackground)
    }

    @ViewBuilder
    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.8)
            content()
        }
    }
}
