import Foundation
import Security

// MARK: - Multi-Model Provider Registry & Config

public enum LLMProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case deepseek
    case qwen
    case doubao
    case siliconflow
    case ollama
    case customOpenAI
    case offlineLocal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .deepseek: return "DeepSeek（深度求索）"
        case .qwen: return "通义千问 Qwen（阿里云百炼）"
        case .doubao: return "豆包 Doubao（火山方舟 Ark）"
        case .siliconflow: return "SiliconFlow（硅基流动）"
        case .ollama: return "Ollama（本机离线模型）"
        case .customOpenAI: return "自定义 OpenAI 兼容接口"
        case .offlineLocal: return "内置本地规则引擎（无需联网/Key）"
        }
    }

    public var shortName: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .qwen: return "通义千问"
        case .doubao: return "豆包"
        case .siliconflow: return "硅基流动"
        case .ollama: return "Ollama"
        case .customOpenAI: return "自定义"
        case .offlineLocal: return "本地启发式"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .doubao: return "https://ark.cn-beijing.volces.com/api/v3"
        case .siliconflow: return "https://api.siliconflow.cn/v1"
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .customOpenAI: return "https://api.openai.com/v1"
        case .offlineLocal: return ""
        }
    }

    public var defaultModel: String {
        switch self {
        case .deepseek: return "deepseek-chat"
        case .qwen: return "qwen-plus"
        case .doubao: return "doubao-1-5-pro-32k-250115"
        case .siliconflow: return "Qwen/Qwen2.5-72B-Instruct"
        case .ollama: return "qwen2.5:7b"
        case .customOpenAI: return "gpt-4o-mini"
        case .offlineLocal: return "shuzhi-local-v1"
        }
    }

    public var presetModels: [String] {
        switch self {
        case .deepseek:
            return ["deepseek-chat", "deepseek-reasoner"]
        case .qwen:
            return ["qwen-plus", "qwen-max", "qwen-turbo", "qwq-plus"]
        case .doubao:
            return ["doubao-1-5-pro-32k-250115", "doubao-1-5-lite-32k-250115", "deepseek-v3-250324"]
        case .siliconflow:
            return ["Qwen/Qwen2.5-72B-Instruct", "deepseek-ai/DeepSeek-V3"]
        case .ollama:
            return ["qwen2.5:7b", "deepseek-r1:8b", "llama3.2:latest"]
        case .customOpenAI:
            return ["gpt-4o-mini", "gpt-4o"]
        case .offlineLocal:
            return ["shuzhi-local-v1"]
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .offlineLocal: return false
        case .deepseek, .qwen, .doubao, .siliconflow, .customOpenAI: return true
        }
    }

    public var envKeyName: String? {
        switch self {
        case .deepseek: return "DEEPSEEK_API_KEY"
        case .qwen: return "DASHSCOPE_API_KEY"
        case .doubao: return "ARK_API_KEY"
        case .siliconflow: return "SILICONFLOW_API_KEY"
        case .customOpenAI: return "OPENAI_API_KEY"
        case .ollama, .offlineLocal: return nil
        }
    }

    public var modelFieldPlaceholder: String {
        switch self {
        case .doubao:
            return "模型名或火山方舟接入点 ID（如 ep-2026xxxx-...）"
        default:
            return "模型名称（如 \(defaultModel)）"
        }
    }
}

public struct AIProviderProfile: Codable, Equatable, Sendable {
    public var provider: LLMProviderKind
    public var baseURL: String
    public var model: String
    public var temperature: Double

    public init(
        provider: LLMProviderKind,
        baseURL: String? = nil,
        model: String? = nil,
        temperature: Double = 0.4
    ) {
        self.provider = provider
        self.baseURL = baseURL ?? provider.defaultBaseURL
        self.model = model ?? provider.defaultModel
        self.temperature = min(1.5, max(0.0, temperature))
    }

    public var effectiveBaseURL: String {
        let clean = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? provider.defaultBaseURL : clean
    }

    public var effectiveModel: String {
        let clean = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? provider.defaultModel : clean
    }
}

// MARK: - Port Contract (Protocol & DTOs)

public struct LLMMessage: Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case system
        case user
        case assistant
    }

    public let role: Role
    public let content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

public struct LLMCompletionRequest: Sendable {
    public let messages: [LLMMessage]
    public let maxTokens: Int
    public let temperature: Double

    public init(messages: [LLMMessage], maxTokens: Int = 800, temperature: Double = 0.4) {
        self.messages = messages
        self.maxTokens = maxTokens
        self.temperature = temperature
    }
}

public struct LLMCompletionResponse: Equatable, Sendable {
    public let content: String
    public let reasoningContent: String?
    public let provider: LLMProviderKind
    public let model: String

    public init(
        content: String,
        reasoningContent: String? = nil,
        provider: LLMProviderKind,
        model: String
    ) {
        self.content = content
        self.reasoningContent = reasoningContent
        self.provider = provider
        self.model = model
    }
}

public enum LLMClientError: LocalizedError, Equatable {
    case missingAPIKey(LLMProviderKind)
    case invalidEndpoint(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case transportError(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let kind):
            return "尚未配置 \(kind.shortName) 的 API Key，请在「设置 → AI 模型」中填写（或切换为本地模式）。"
        case .invalidEndpoint(let url):
            return "无效的模型接口地址：\(url)"
        case .httpError(let code, let msg):
            return "模型接口返回错误（HTTP \(code)）：\(msg)"
        case .emptyResponse:
            return "模型未返回有效文本内容。"
        case .transportError(let detail):
            return "连接模型服务失败：\(detail)"
        }
    }
}

/// Abstract port implemented by all LLM providers created through `LLMClientFactory`.
public protocol LLMClient: Sendable {
    var providerKind: LLMProviderKind { get }
    var modelIdentifier: String { get }
    var endpointURL: URL? { get }
    func complete(_ request: LLMCompletionRequest) async throws -> LLMCompletionResponse
}

// MARK: - Factory Pattern (`LLMClientFactory`)

public enum LLMClientFactory {
    /// Creates the concrete `LLMClient` adapter for the active provider profile
    /// (DeepSeek, Qwen/DashScope, Doubao/Volcengine Ark, SiliconFlow, Ollama,
    /// custom OpenAI-compatible, or offline local heuristic).
    public static func makeClient(
        profile: AIProviderProfile,
        apiKeyOverride: String? = nil,
        urlSession: URLSession = .shared
    ) -> any LLMClient {
        let resolvedKey = resolveAPIKey(for: profile.provider, override: apiKeyOverride)

        switch profile.provider {
        case .offlineLocal:
            return OfflineHeuristicLLMClient(modelIdentifier: profile.effectiveModel)

        case .deepseek:
            return OpenAICompatibleLLMClient(
                providerKind: .deepseek,
                baseURL: profile.effectiveBaseURL,
                chatPath: "/chat/completions",
                modelIdentifier: profile.effectiveModel,
                apiKey: resolvedKey,
                requiresAuth: true,
                extraHeaders: [:],
                defaultTemperature: profile.temperature,
                session: urlSession
            )

        case .qwen:
            return OpenAICompatibleLLMClient(
                providerKind: .qwen,
                baseURL: profile.effectiveBaseURL,
                chatPath: "/chat/completions",
                modelIdentifier: profile.effectiveModel,
                apiKey: resolvedKey,
                requiresAuth: true,
                extraHeaders: [:],
                defaultTemperature: profile.temperature,
                session: urlSession
            )

        case .doubao:
            // Volcengine Ark v3 uses /api/v3/chat/completions and accepts either
            // foundation model names or Ark Endpoint IDs (ep-xxxx).
            return OpenAICompatibleLLMClient(
                providerKind: .doubao,
                baseURL: profile.effectiveBaseURL,
                chatPath: "/chat/completions",
                modelIdentifier: profile.effectiveModel,
                apiKey: resolvedKey,
                requiresAuth: true,
                extraHeaders: [:],
                defaultTemperature: profile.temperature,
                session: urlSession
            )

        case .siliconflow:
            return OpenAICompatibleLLMClient(
                providerKind: .siliconflow,
                baseURL: profile.effectiveBaseURL,
                chatPath: "/chat/completions",
                modelIdentifier: profile.effectiveModel,
                apiKey: resolvedKey,
                requiresAuth: true,
                extraHeaders: [:],
                defaultTemperature: profile.temperature,
                session: urlSession
            )

        case .ollama:
            return OpenAICompatibleLLMClient(
                providerKind: .ollama,
                baseURL: profile.effectiveBaseURL,
                chatPath: "/chat/completions",
                modelIdentifier: profile.effectiveModel,
                apiKey: resolvedKey,
                requiresAuth: false,
                extraHeaders: [:],
                defaultTemperature: profile.temperature,
                session: urlSession
            )

        case .customOpenAI:
            return OpenAICompatibleLLMClient(
                providerKind: .customOpenAI,
                baseURL: profile.effectiveBaseURL,
                chatPath: "/chat/completions",
                modelIdentifier: profile.effectiveModel,
                apiKey: resolvedKey,
                requiresAuth: true,
                extraHeaders: [:],
                defaultTemperature: profile.temperature,
                session: urlSession
            )
        }
    }

    public static func resolveAPIKey(for provider: LLMProviderKind, override: String? = nil) -> String? {
        if let override, !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return override.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let keychainKey = LLMKeychainStore.readKey(for: provider),
           !keychainKey.isEmpty {
            return keychainKey
        }
        if let envName = provider.envKeyName,
           let envVal = ProcessInfo.processInfo.environment[envName]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envVal.isEmpty {
            return envVal
        }
        return nil
    }
}

// MARK: - Concrete Adapter 1: Unified OpenAI / DeepSeek / Qwen / Doubao Ark Adapter

public struct OpenAICompatibleLLMClient: LLMClient {
    public let providerKind: LLMProviderKind
    public let baseURL: String
    public let chatPath: String
    public let modelIdentifier: String
    private let apiKey: String?
    private let requiresAuth: Bool
    private let extraHeaders: [String: String]
    private let defaultTemperature: Double
    private let session: URLSession

    public init(
        providerKind: LLMProviderKind,
        baseURL: String,
        chatPath: String = "/chat/completions",
        modelIdentifier: String,
        apiKey: String?,
        requiresAuth: Bool,
        extraHeaders: [String: String] = [:],
        defaultTemperature: Double = 0.4,
        session: URLSession = .shared
    ) {
        self.providerKind = providerKind
        self.baseURL = baseURL
        self.chatPath = chatPath
        self.modelIdentifier = modelIdentifier
        self.apiKey = apiKey
        self.requiresAuth = requiresAuth
        self.extraHeaders = extraHeaders
        self.defaultTemperature = defaultTemperature
        self.session = session
    }

    public var endpointURL: URL? {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed + chatPath)
    }

    private struct WirePayload: Encodable {
        let model: String
        let messages: [LLMMessage]
        let temperature: Double?
        let max_tokens: Int
        let stream: Bool
    }

    private struct WireResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
                let reasoning_content: String?
            }
            let message: Message
        }
        struct WireError: Decodable {
            let message: String?
        }
        let choices: [Choice]?
        let error: WireError?
    }

    public func complete(_ request: LLMCompletionRequest) async throws -> LLMCompletionResponse {
        if requiresAuth, (apiKey == nil || apiKey?.isEmpty == true) {
            throw LLMClientError.missingAPIKey(providerKind)
        }
        guard let url = endpointURL else {
            throw LLMClientError.invalidEndpoint(baseURL)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 45
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        for (header, val) in extraHeaders {
            urlRequest.setValue(val, forHTTPHeaderField: header)
        }

        // DeepSeek reasoner / QwQ models disallow or ignore temperature in some versions
        let isReasoner = modelIdentifier.lowercased().contains("reasoner") || modelIdentifier.lowercased().hasPrefix("qwq")
        let payload = WirePayload(
            model: modelIdentifier,
            messages: request.messages,
            temperature: isReasoner ? nil : request.temperature,
            max_tokens: request.maxTokens,
            stream: false
        )
        urlRequest.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw LLMClientError.transportError(error.localizedDescription)
        }

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let decoded = try? JSONDecoder().decode(WireResponse.self, from: data)

        if !(200..<300).contains(statusCode) {
            let errMsg = decoded?.error?.message
                ?? String(data: data.prefix(240), encoding: .utf8)
                ?? "未知错误"
            throw LLMClientError.httpError(statusCode: statusCode, message: errMsg)
        }

        guard let msg = decoded?.choices?.first?.message,
              let content = msg.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw LLMClientError.emptyResponse
        }

        return LLMCompletionResponse(
            content: content,
            reasoningContent: msg.reasoning_content,
            provider: providerKind,
            model: modelIdentifier
        )
    }
}

// MARK: - Concrete Adapter 2: Offline Heuristic Companion (Zero-Key Fallback)

public struct OfflineHeuristicLLMClient: LLMClient {
    public let providerKind: LLMProviderKind = .offlineLocal
    public let modelIdentifier: String
    public var endpointURL: URL? { nil }

    public init(modelIdentifier: String = "shuzhi-local-v1") {
        self.modelIdentifier = modelIdentifier
    }

    public func complete(_ request: LLMCompletionRequest) async throws -> LLMCompletionResponse {
        let userPrompt = request.messages.last(where: { $0.role == .user })?.content ?? ""
        let contextPrompt = request.messages.first(where: { $0.role == .system })?.content ?? ""

        let reply: String
        if userPrompt.contains("总结") || userPrompt.contains("分析") {
            reply = "【本地观察摘要】已根据你在本机授权的记录完成梳理：\n\(extractContextBullets(from: contextPrompt))\n\n留下一句今天最想记住的事就足够了。如需深度语义对话，可在「设置 → AI 模型」中配置 DeepSeek、通义千问或豆包 API Key。"
        } else if userPrompt.contains("明天") || userPrompt.contains("计划") || userPrompt.contains("安排") {
            reply = "建议把最重要的一项任务拆成 1–2 根树枝（约 30–50 分钟），优先放在上午精力最稳定的时段。已在下方为你生成一条待确认的时间块提案，点击「采纳」后才会加入计划。"
        } else if userPrompt.contains("未完成") {
            reply = "未完成的任务无需勉强全部塞进今晚。建议只保留 1 项最关键的完成一枝，其余可以在「今日」或「日历」里一键顺延到明天。"
        } else if userPrompt.contains("周回顾") || userPrompt.contains("这周") {
            reply = "【本周本地回顾】\n1. 结论：你一直在保持专注与记录的习惯。\n2. 依据：\(extractContextBullets(from: contextPrompt))\n3. 下周可选行动：挑选精力最好的时段固定完成每天的第一根树枝。"
        } else {
            reply = "当前处于「纯本地离线规则模式」（未调用外部大模型）。你可以直接点击「总结今天」「安排明天」「找出未完成」「周回顾」，或前往「设置 → AI 模型」选择 DeepSeek / 通义千问 / 豆包 / 本机 Ollama 开启完整对话。"
        }

        return LLMCompletionResponse(
            content: reply,
            reasoningContent: nil,
            provider: .offlineLocal,
            model: modelIdentifier
        )
    }

    private func extractContextBullets(from systemText: String) -> String {
        let lines = systemText
            .split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("- ") || $0.hasPrefix("• ") }
            .prefix(4)
        if lines.isEmpty {
            return "当前已授权上下文已就绪。"
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - macOS Keychain Storage for Provider API Keys

public enum LLMKeychainStore {
    private static let serviceName = "com.ldh.shuzhi.llm-keys"

    public static func saveKey(_ key: String, for provider: LLMProviderKind) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        deleteKey(for: provider)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: provider.rawValue,
            kSecValueData as String: data
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    public static func readKey(for provider: LLMProviderKind) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }

    public static func deleteKey(for provider: LLMProviderKind) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: provider.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func hasConfiguredKey(for provider: LLMProviderKind) -> Bool {
        if !provider.requiresAPIKey { return true }
        if let k = readKey(for: provider), !k.isEmpty { return true }
        if let env = provider.envKeyName,
           let val = ProcessInfo.processInfo.environment[env],
           !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }
}

// MARK: - Psychological High-Risk Deterministic Safety Guard (LifeOS Section 5.3)

public enum PsychSafetyGuard {
    private static let highRiskKeywords: [String] = [
        "自杀", "轻生", "不想活", "结束生命", "自残", "割腕", "伤害自己", "跳楼", "活不下去"
    ]

    /// Deterministically checks user input before invoking any LLM. When a
    /// crisis signal is detected, normal analysis stops and local crisis help
    /// resources are returned immediately.
    public static func checkHighRiskSignal(in text: String) -> String? {
        let normalized = text.lowercased()
        guard highRiskKeywords.contains(where: { normalized.contains($0) }) else {
            return nil
        }
        return """
        【安全提示 · 非医疗服务】
        我注意到你现在可能正承受非常沉重和痛苦的感受。「树枝」只是一个本地效率与日记工具，无法替代专业的心理危机支持，但你不必一个人扛着这一切：

        • 全国心理援助热线（24 小时免费）：12356 或 400-161-9995
        • 北京心理危机研究与干预中心：800-810-1117 / 010-82951332
        • 紧急危险请立即拨打：110 或 120

        请现在联系你信任的家人、朋友，或拨打上述专业热线获取陪伴与帮助。
        """
    }
}
