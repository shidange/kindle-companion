import Combine
import Foundation

@MainActor
final class SettingsStore: ObservableObject {
    @Published private(set) var apiKey: String
    @Published var model: DeepSeekModel {
        didSet { defaults.set(model.rawValue, forKey: AppDefaults.modelKey) }
    }
    @Published var deepThinking: Bool {
        didSet { defaults.set(deepThinking, forKey: AppDefaults.deepThinkingKey) }
    }
    @Published var baseURL: String {
        didSet { defaults.set(baseURL, forKey: AppDefaults.baseURLKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let environment = ProcessInfo.processInfo.environment
        if let environmentKey = environment["KINDLE_COMPANION_API_KEY"], !environmentKey.isEmpty {
            self.apiKey = environmentKey
        } else {
            self.apiKey = KeychainStore.read() ?? ""
        }

        let storedModel = defaults.string(forKey: AppDefaults.modelKey) ?? ""
        self.model = DeepSeekModel(rawValue: storedModel) ?? .flash
        self.deepThinking = defaults.bool(forKey: AppDefaults.deepThinkingKey)
        self.baseURL = environment["KINDLE_COMPANION_API_BASE"]
            ?? defaults.string(forKey: AppDefaults.baseURLKey)
            ?? AppDefaults.baseURL
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func updateAPIKey(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        try KeychainStore.save(trimmed)
        apiKey = trimmed
    }
}
