import Foundation

enum ExtractionState: Equatable {
    case ok
    case permissionMissing
    case kindleNotRunning
    case noReadingPage

    var title: String {
        switch self {
        case .ok:
            return "已连接 Kindle"
        case .permissionMissing:
            return "需要辅助功能权限"
        case .kindleNotRunning:
            return "Kindle 未运行"
        case .noReadingPage:
            return "未检测到阅读页"
        }
    }

    var detail: String {
        switch self {
        case .ok:
            return "会随翻页自动更新当前页"
        case .permissionMissing:
            return "在系统设置中允许“伴读”读取 Kindle 窗口文本"
        case .kindleNotRunning:
            return "打开 Kindle 并进入一本书"
        case .noReadingPage:
            return "打开一本书，让正文显示在窗口中"
        }
    }
}

struct KindleSnapshot: Equatable {
    var state: ExtractionState
    var text: String
    var capturedAt: Date

    static let empty = KindleSnapshot(
        state: .kindleNotRunning,
        text: "",
        capturedAt: .distantPast
    )

    var characterCount: Int {
        text.count
    }
}

enum ReadingAction: String, CaseIterable, Identifiable {
    case explain
    case translate
    case vocabulary
    case summarize
    case themes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .explain: return "解释"
        case .translate: return "翻译"
        case .vocabulary: return "词汇搭配"
        case .summarize: return "总结"
        case .themes: return "主题"
        }
    }

    var subtitle: String {
        switch self {
        case .explain: return "看懂这一页"
        case .translate: return "译成中文"
        case .vocabulary: return "音标·变体·短语"
        case .summarize: return "提炼要点"
        case .themes: return "提炼关键词"
        }
    }

    var systemImage: String {
        switch self {
        case .explain: return "lightbulb"
        case .translate: return "character.book.closed"
        case .vocabulary: return "text.book.closed"
        case .summarize: return "list.bullet.rectangle"
        case .themes: return "tag"
        }
    }

    var requestLabel: String {
        switch self {
        case .explain: return "解释这一页"
        case .translate: return "翻译这一页"
        case .vocabulary: return "解析这一页的生词与固定搭配"
        case .summarize: return "总结这一页"
        case .themes: return "提炼这一页的主题"
        }
    }

    var prompt: String {
        switch self {
        case .explain:
            return """
            用通俗、准确的中文解释这一页的核心内容、关键概念和论证关系。
            先给出一句总括，再用短段落展开。不要逐句翻译，不要编造页面之外的信息。
            """
        case .translate:
            return """
            将这一页翻译成自然、准确的简体中文，尽量保留原文的段落和语气。
            遇到专有名词时，首次出现可附上英文原文。只输出译文，不要添加评论。
            """
        case .vocabulary:
            return """
            扫描这一页中的重点生词、带时态或复数的变形词、短语动词（Phrasal Verbs）以及固定搭配（包括中间被隔开的固定搭配，如 take ... for granted）。
            挑选最值得学习的 5–8 个词条，每个词条按以下 5 要素紧凑输出：
            - **词典原形（Lemma）** `UK /.../ · US /.../`（若页内是变体，注明：页内形式 `xxx`）
            - **简明中文**：像简明英汉词典一样一眼看懂的核心词义 + 在本页句中的精确含义
            - **英文解释**：1 句简明地道的 English definition
            - **固定搭配**：2–3 个最常用的固定搭配或短语词组（附简明中文）
            - **本页原句**：摘录页内原句并附上自然中文翻译
            """
        case .summarize:
            return """
            用 3–5 个要点总结这一页。每条要点都要简短、具体，并尽量保留作者的关键限定条件。
            最后用一句话概括这一页在整章中可能在回答什么问题。
            """
        case .themes:
            return """
            提炼这一页最重要的 3–5 个主题或关键词。每个主题用一句话说明它在本页中的作用，
            并指出它们之间的一个联系。不要只列词，要给出简短解释。
            """
        }
    }
}

enum ChatRole: String, Equatable, Codable {
    case user
    case assistant
    case notice
}

struct ChatMessage: Identifiable, Equatable, Codable {
    var id = UUID()
    var role: ChatRole
    var text: String
    var label: String? = nil
    var pageSnippet: String? = nil
    var createdAt: Date = Date()
}

enum DeepSeekModel: String, CaseIterable, Identifiable {
    case flash = "deepseek-flash"
    case pro = "deepseek-v4-pro"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flash: return "DeepSeek Flash"
        case .pro: return "DeepSeek V4 Pro"
        }
    }

    var shortTitle: String {
        switch self {
        case .flash: return "Flash"
        case .pro: return "V4 Pro"
        }
    }

    var detail: String {
        switch self {
        case .flash: return "更快、更便宜，适合日常解释和翻译"
        case .pro: return "更稳、更深入，适合复杂章节和追问"
        }
    }
}

enum AppDefaults {
    static let baseURL = "https://api.deepseek.com"
    static let modelKey = "deepseek.model"
    static let deepThinkingKey = "deepseek.deepThinking"
    static let baseURLKey = "deepseek.baseURL"
}
