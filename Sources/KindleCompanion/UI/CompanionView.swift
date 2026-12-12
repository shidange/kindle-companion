import AppKit
import SwiftUI

struct CompanionView: View {
    @ObservedObject var model: CompanionModel
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Theme.panelBackground

            LinearGradient(
                colors: [
                    Theme.sageWash.opacity(0.24),
                    Color.clear,
                    Theme.accent.opacity(0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if model.showingSettings {
                SettingsView(model: model)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                mainContent
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.38), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.22), value: model.showingSettings)
        .onExitCommand {
            if model.showingSettings {
                model.closeSettings()
            } else {
                onClose()
            }
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            header

            Divider()
                .opacity(0.35)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if model.snapshot.state == .permissionMissing {
                            NoticeBanner(
                                icon: "lock.shield",
                                title: "需要辅助功能权限",
                                message: "macOS 需要你允许“伴读”读取 Kindle 窗口里的文字。",
                                buttonTitle: "去授权",
                                tone: .warning
                            ) {
                                model.requestAccessibilityPermission()
                            }
                        }

                        if model.snapshot.state == .ok && !model.hasAPIKey {
                            NoticeBanner(
                                icon: "key",
                                title: "还没有配置 API Key",
                                message: "填入 DeepSeek API Key 后就能开始解释、翻译和总结。",
                                buttonTitle: "设置",
                                tone: .info
                            ) {
                                model.openSettings()
                            }
                        }

                        if let error = model.errorMessage {
                            NoticeBanner(
                                icon: "exclamationmark.triangle",
                                title: "出错了",
                                message: error,
                                tone: .error
                            )
                        }

                        PageCard(model: model)
                        actionGrid

                        if model.messages.isEmpty {
                            emptyState
                        } else {
                            messages
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("conversation-bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .onChange(of: model.messages.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: model.messages.last?.text) { _, _ in
                    scrollToBottom(proxy)
                }
            }

            composer
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.accent.opacity(0.10))
                Image(systemName: "book.pages.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("伴读")
                    .font(.system(size: 15, weight: .semibold))

                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                    Text(model.statusLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Menu {
                Button("一键导出 Markdown 读书笔记") {
                    model.exportNotesToLibrary()
                }
                .disabled(!model.hasExportableMessages)

                Button("导出 Markdown 到其他位置…") {
                    exportNotesWithSavePanel()
                }
                .disabled(!model.hasExportableMessages)

                Divider()

                Button("打开伴读笔记文件夹") {
                    openNotesFolder()
                }

                if model.hasExportableMessages {
                    Divider()
                    Button("清空当前对话（自动归档）") {
                        model.clearContext()
                    }
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 27, height: 27)
                    .background(Color.primary.opacity(0.055), in: Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("导出 Markdown 读书笔记")

            IconButton(systemImage: "gearshape", help: "设置") {
                model.openSettings()
            }

            IconButton(systemImage: "xmark", help: "收起面板") {
                onClose()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var statusColor: Color {
        switch model.snapshot.state {
        case .ok:
            return Theme.accentText
        case .permissionMissing, .kindleNotRunning, .noReadingPage:
            return .secondary
        }
    }

    private var actionGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(ReadingAction.allCases) { action in
                ActionTile(
                    action: action,
                    enabled: model.snapshot.state == .ok && !model.isStreaming
                ) {
                    model.run(action)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.bubble")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.accentText.opacity(0.70))

            Text("基于当前页提问")
                .font(.system(size: 13, weight: .medium))

            Text("选择一个动作，或在下方输入问题。\n伴读只读取当前可见页，不会读取整本书。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.messages) { message in
                MessageRow(message: message, isStreaming: model.isStreaming)
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 7) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("输入英文单词/短语即查，或问这一页…", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(1...4)
                    .onChange(of: model.draft) { _, newValue in
                        let cleaned = CompanionModel.stripKindleCitation(newValue)
                        if cleaned != newValue {
                            model.draft = cleaned
                        }
                    }
                    .onSubmit {
                        if !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            model.send()
                        }
                    }

                Button {
                    if model.isStreaming {
                        model.cancelStreaming()
                    } else {
                        model.send()
                    }
                } label: {
                    Image(systemName: model.isStreaming ? "stop.fill" : "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(
                            Theme.accent.opacity(sendButtonEnabled ? 1 : 0.35),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(!sendButtonEnabled && !model.isStreaming)
                .help(model.isStreaming ? "停止生成" : "发送")
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                Color(nsColor: .textBackgroundColor).opacity(0.74),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                Text(contextLabel)
                if model.hasExportableMessages {
                    Button("导出笔记") {
                        model.exportNotesToLibrary()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                }
                if model.contextPageCount > 0 || model.hasExportableMessages {
                    Button("清空") {
                        model.clearContext()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                }
                Spacer()
                Text(model.settings.model.shortTitle)
                if model.settings.deepThinking {
                    Text("· 深度思考")
                }
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    private var sendButtonEnabled: Bool {
        !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var contextLabel: String {
        if model.contextPageCount == 0 {
            return "仅当前页"
        }
        return "当前页 + \(model.contextPageCount) 页前文"
    }

    private func exportNotesWithSavePanel() {
        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let stamp = formatter.string(from: Date())
        panel.nameFieldStringValue = "伴读笔记-\(stamp).md"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.exportNotes(to: url)
        }
    }

    private func openNotesFolder() {
        let url = model.notesDirectoryURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.12)) {
            proxy.scrollTo("conversation-bottom", anchor: .bottom)
        }
    }
}

private struct IconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 27, height: 27)
                .background(Color.primary.opacity(0.055), in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct PageCard: View {
    @ObservedObject var model: CompanionModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 10, weight: .semibold))
                Text("当前页")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                if model.snapshot.state == .ok {
                    Text("\(model.snapshot.characterCount) 字符")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }

            if model.snapshot.state == .ok {
                Text(model.snapshot.text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .lineLimit(expanded ? 9 : 3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if model.snapshot.characterCount > 120 {
                    Button(expanded ? "收起" : "展开全文") {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            expanded.toggle()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                }
            } else {
                Text(model.snapshot.state.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(
            Color(nsColor: .controlBackgroundColor).opacity(0.52),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
        )
    }
}

private struct ActionTile: View {
    let action: ReadingAction
    let enabled: Bool
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.accent.opacity(0.09))
                    Image(systemName: action.systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                }
                .frame(width: 25, height: 25)

                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 12, weight: .semibold))
                    Text(action.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                hovering ? Theme.accent.opacity(0.10) : Color(nsColor: .controlBackgroundColor).opacity(0.42),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

private struct MessageRow: View {
    let message: ChatMessage
    let isStreaming: Bool

    var body: some View {
        switch message.role {
        case .notice:
            Text(message.text)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)

        case .user:
            HStack {
                Spacer(minLength: 36)
                Text(message.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(
                        Theme.accent.opacity(0.11),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }

        case .assistant:
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Theme.accent.opacity(0.10))
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                }
                .frame(width: 23, height: 23)

                VStack(alignment: .leading, spacing: 5) {
                    if message.text.isEmpty && isStreaming {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在阅读这一页…")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 3)
                    } else {
                        MarkdownContentView(text: message.text)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color(nsColor: .controlBackgroundColor).opacity(0.52),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
                )
            }
        }
    }
}

private struct MarkdownContentView: View {
    let text: String

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case bullet(id: Int, indent: Int, text: String)
        case numbered(id: Int, indent: Int, number: String, text: String)
        case quote(id: Int, text: String)
        case divider(id: Int)
        case paragraph(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .bullet(let id, _, _),
                 .numbered(let id, _, _, _),
                 .quote(let id, _),
                 .divider(let id),
                 .paragraph(let id, _):
                return id
            }
        }
    }

    private var blocks: [Block] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")
        var result: [Block] = []
        var paragraphBuffer: [String] = []
        var nextID = 0

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n")
            result.append(.paragraph(id: nextID, text: joined))
            nextID += 1
            paragraphBuffer.removeAll()
        }

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                result.append(.divider(id: nextID))
                nextID += 1
                continue
            }

            if let (level, content) = parseHeading(trimmed) {
                flushParagraph()
                result.append(.heading(id: nextID, level: level, text: content))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("> ") || trimmed == ">" {
                flushParagraph()
                let content = trimmed.count > 2 ? String(trimmed.dropFirst(2)) : ""
                result.append(.quote(id: nextID, text: content))
                nextID += 1
                continue
            }

            let leadingSpaces = rawLine.prefix(while: { $0 == " " || $0 == "\t" }).count
            let indent = min(leadingSpaces / 2, 3)

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushParagraph()
                let content = String(trimmed.dropFirst(2))
                result.append(.bullet(id: nextID, indent: indent, text: content))
                nextID += 1
                continue
            }

            if let (number, content) = parseNumberedItem(trimmed) {
                flushParagraph()
                result.append(.numbered(id: nextID, indent: indent, number: number, text: content))
                nextID += 1
                continue
            }

            paragraphBuffer.append(rawLine)
        }

        flushParagraph()
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let content):
                    inlineText(content)
                        .font(.system(size: level <= 2 ? 13.5 : 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.top, 3)

                case .bullet(_, let indent, let content):
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.accentText)
                        inlineText(content)
                            .font(.system(size: 12.5))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(indent) * 12)

                case .numbered(_, let indent, let number, let content):
                    HStack(alignment: .top, spacing: 5) {
                        Text("\(number).")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accentText)
                            .monospacedDigit()
                        inlineText(content)
                            .font(.system(size: 12.5))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(indent) * 12)

                case .quote(_, let content):
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Theme.accent.opacity(0.45))
                            .frame(width: 2.5)
                        inlineText(content)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)

                case .divider:
                    Divider()
                        .opacity(0.4)
                        .padding(.vertical, 2)

                case .paragraph(_, let content):
                    inlineText(content)
                        .font(.system(size: 12.5))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inlineText(_ source: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: source, options: options) {
            return Text(attributed)
        }
        return Text(source)
    }

    private func parseHeading(_ line: String) -> (Int, String)? {
        let hashes = line.prefix(while: { $0 == "#" })
        guard (1...4).contains(hashes.count) else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.first == " " else { return nil }
        let content = rest.trimmingCharacters(in: .whitespaces)
        guard !content.isEmpty else { return nil }
        return (hashes.count, content)
    }

    private func parseNumberedItem(_ line: String) -> (String, String)? {
        let digits = line.prefix(while: { $0.isNumber })
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") else { return nil }
        let content = String(rest.dropFirst(2))
        guard !content.isEmpty else { return nil }
        return (String(digits), content)
    }
}

enum BannerTone {
    case warning
    case info
    case error

    var color: Color {
        switch self {
        case .warning: return .primary
        case .info: return Theme.accentText
        case .error: return .primary
        }
    }
}

struct NoticeBanner: View {
    let icon: String
    let title: String
    let message: String
    var buttonTitle: String? = nil
    var tone: BannerTone = .info
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tone.color)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if let buttonTitle, let action {
                Button(buttonTitle) {
                    action()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tone.color)
            }
        }
        .padding(11)
        .background(
            tone.color.opacity(0.085),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tone.color.opacity(0.16), lineWidth: 1)
        )
    }
}
