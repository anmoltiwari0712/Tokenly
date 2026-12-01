import CryptoKit
import Foundation

struct SemanticVersion: Equatable, Comparable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int

    static func parse(_ raw: String) -> SemanticVersion? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let core = trimmed.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init)?
            .split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init) ?? trimmed
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let major = Int(parts[0]), major >= 0,
              let minor = Int(parts[1]), minor >= 0 else { return nil }
        let patch: Int
        if parts.count == 3 {
            guard let parsedPatch = Int(parts[2]), parsedPatch >= 0 else { return nil }
            patch = parsedPatch
        } else {
            patch = 0
        }
        return SemanticVersion(major: major, minor: minor, patch: patch)
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    func isAtLeast(_ major: Int, _ minor: Int, _ patch: Int) -> Bool {
        self >= SemanticVersion(major: major, minor: minor, patch: patch)
    }
}

struct ModelRateRule: Codable, Equatable, Sendable {
    let fresh: Decimal
    let cached: Decimal
    let output: Decimal
    let assumedWrite: Decimal?

    init(fresh: Decimal, cached: Decimal, output: Decimal, assumedWrite: Decimal? = nil) {
        self.fresh = fresh
        self.cached = cached
        self.output = output
        self.assumedWrite = assumedWrite
    }

    init(_ fresh: String, _ cached: String, _ output: String, write: String? = nil) {
        let locale = Locale(identifier: "en_US_POSIX")
        self.fresh = Decimal(string: fresh, locale: locale) ?? 0
        self.cached = Decimal(string: cached, locale: locale) ?? 0
        self.output = Decimal(string: output, locale: locale) ?? 0
        self.assumedWrite = write.flatMap { Decimal(string: $0, locale: locale) }
    }

    var isValid: Bool {
        !fresh.isNaN && !cached.isNaN && !output.isNaN
            && fresh >= 0 && cached >= 0 && output >= 0
            && (assumedWrite.map { !$0.isNaN && $0 >= 0 } ?? true)
    }
}

struct PrefixModelRule: Codable, Equatable, Sendable {
    let prefix: String
    let rate: ModelRateRule
}

struct ParserFieldAliases: Codable, Equatable, Sendable {
    var codexUsageEvents: [String]
    var claudeAssistantTypes: [String]
    var antigravityEventTypes: [String]
    var geminiMessageTypes: [String]

    var inputKeys: [String]
    var cachedInputKeys: [String]
    var cacheWriteKeys: [String]
    var outputKeys: [String]
    var reasoningKeys: [String]
    var totalKeys: [String]

    static let `default` = ParserFieldAliases(
        codexUsageEvents: ["token_usage_record", "response_usage", "usage_record"],
        claudeAssistantTypes: ["assistant"],
        antigravityEventTypes: ["PLANNER_RESPONSE", "MODEL_RESPONSE"],
        geminiMessageTypes: ["gemini"],
        inputKeys: ["input_tokens", "inputTokens", "prompt_tokens", "promptTokens", "input"],
        cachedInputKeys: ["cached_input_tokens", "cachedInputTokens", "cache_read_input_tokens", "cacheReadInputTokens", "cache_read_tokens", "cacheReadTokens", "cached_tokens", "cached"],
        cacheWriteKeys: ["cache_write_input_tokens", "cacheWriteInputTokens", "cache_creation_input_tokens", "cacheCreationInputTokens", "cache_write_tokens"],
        outputKeys: ["output_tokens", "outputTokens", "completion_tokens", "completionTokens", "output"],
        reasoningKeys: ["reasoning_output_tokens", "reasoningOutputTokens", "reasoning_tokens", "thinking_tokens", "thoughts"],
        totalKeys: ["total_tokens", "totalTokens", "total"]
    )
}

struct SchemaManifest: Codable, Equatable, Sendable {
    let version: String
    var models: [String: ModelRateRule]
    var providerModels: [String: ModelRateRule]
    var prefixRules: [PrefixModelRule]
    var aliases: ParserFieldAliases

    static let bundled: SchemaManifest = {
        let gpt62Sol = ModelRateRule("2", "0.10", "10", write: "2.50")
        let gpt62Astra = ModelRateRule("8", "0.40", "40", write: "10")
        let claudeOpus46 = ModelRateRule("5", "0.50", "25", write: "6.25")
        let claudeSonnet46 = ModelRateRule("3", "0.30", "15", write: "3.75")
        let claudeHaiku45 = ModelRateRule("1", "0.10", "5", write: "1.25")
        let gemini3Flash = ModelRateRule("0.50", "0.05", "3")
        let gemini25Flash = ModelRateRule("0.30", "0.03", "2.50")
        let gemini38Flash = ModelRateRule("0.75", "0.075", "3.75")

        let exactModels: [String: ModelRateRule] = [
            "gpt-6.2-sol": gpt62Sol,
            "gpt-6.2-astra": gpt62Astra,
            "gpt-6.1-sol": gpt62Sol,
            "claude-opus-4-6": claudeOpus46,
            "claude-sonnet-4-6": claudeSonnet46,
            "claude-haiku-4-5-20251001": claudeHaiku45,
            "gemini-3-flash-preview": gemini3Flash,
            "gemini-2.5-flash": gemini25Flash
        ]

        let providerOverrides: [String: ModelRateRule] = [
            "antigravity|gemini-3.8-flash-medium": gemini38Flash,
            "antigravity|gemini-3.8-flash-high": gemini38Flash,
            "antigravity|gemini-3.8-flash": gemini38Flash,
            "gemini-cli|gemini-3.8-flash": gemini38Flash,
            "antigravity|claude-opus-4-6-thinking": claudeOpus46
        ]

        let prefixFallbacks: [PrefixModelRule] = [
            PrefixModelRule(prefix: "gpt-6.2-astra", rate: gpt62Astra),
            PrefixModelRule(prefix: "gpt-6.2-sol", rate: gpt62Sol),
            PrefixModelRule(prefix: "gpt-6.1-sol", rate: gpt62Sol),
            PrefixModelRule(prefix: "claude-opus-4-6", rate: claudeOpus46),
            PrefixModelRule(prefix: "claude-sonnet-4-6", rate: claudeSonnet46),
            PrefixModelRule(prefix: "claude-opus-4", rate: claudeOpus46),
            PrefixModelRule(prefix: "claude-sonnet-4", rate: claudeSonnet46),
            PrefixModelRule(prefix: "claude-haiku-4-5", rate: claudeHaiku45),
            PrefixModelRule(prefix: "claude-haiku-4", rate: claudeHaiku45),
            PrefixModelRule(prefix: "gemini-3.8-flash", rate: gemini38Flash),
            PrefixModelRule(prefix: "gemini-3-flash", rate: gemini3Flash),
            PrefixModelRule(prefix: "gemini-2.5-flash", rate: gemini25Flash)
        ]

        return SchemaManifest(
            version: "2026-12-01.1",
            models: exactModels,
            providerModels: providerOverrides,
            prefixRules: prefixFallbacks,
            aliases: .default
        )
    }()
}

enum ManifestValidationError: Error, Sendable {
    case invalidPayload
    case invalidSignature
    case invalidPublicKey
    case invalidRates
    case fetchFailed
}

struct SignedManifestEnvelope: Codable, Sendable {
    let payloadBase64: String
    let signatureBase64: String

    func verify(using publicKeyRawBase64: String) throws -> SchemaManifest {
        guard let keyData = Data(base64Encoded: publicKeyRawBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
            throw ManifestValidationError.invalidPublicKey
        }
        guard let payload = Data(base64Encoded: payloadBase64),
              let signature = Data(base64Encoded: signatureBase64) else {
            throw ManifestValidationError.invalidPayload
        }
        guard publicKey.isValidSignature(signature, for: payload) else {
            throw ManifestValidationError.invalidSignature
        }
        let manifest = try JSONDecoder().decode(SchemaManifest.self, from: payload)
        guard !manifest.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.models.values.allSatisfy(\.isValid),
              manifest.providerModels.values.allSatisfy(\.isValid),
              manifest.prefixRules.allSatisfy({ !$0.prefix.isEmpty && $0.rate.isValid }) else {
            throw ManifestValidationError.invalidRates
        }
        return manifest
    }
}

enum JSONAliasLookup {
    static func object(from data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
    }

    static func string(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    static func int64(in dict: [String: Any], keys: [String]) -> Int64? {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull) else { continue }
            if let number = raw as? NSNumber {
                // Reject booleans bridged into NSNumber.
                if CFGetTypeID(number) == CFBooleanGetTypeID() { continue }
                let value = number.doubleValue
                if value.isFinite, value.rounded(.towardZero) == value,
                   value >= Double(Int64.min), value <= Double(Int64.max) {
                    return number.int64Value
                }
            } else if let str = raw as? String, let parsed = Int64(str) {
                return parsed
            }
        }
        return nil
    }

    static func containsAnyKey(in dict: [String: Any], keys: [String]) -> Bool {
        keys.contains { dict[$0] != nil }
    }
}

actor CustomPricingStore {
    static let shared = CustomPricingStore()
    private let file: URL?

    init(file: URL? = nil) { self.file = file }

    func load() throws -> [String: ModelRateRule] {
        let target = try location()
        do {
            let data = try Data(contentsOf: target)
            return try JSONDecoder().decode([String: ModelRateRule].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        }
    }

    func save(model: String, rate: ModelRateRule) throws -> [String: ModelRateRule] {
        let key = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty, rate.isValid else { throw ManifestValidationError.invalidRates }
        var current = try load()
        current[key] = rate
        try write(current)
        PricingCatalog.applyCustomRates(current)
        return current
    }

    func remove(model: String) throws -> [String: ModelRateRule] {
        let key = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var current = try load()
        current.removeValue(forKey: key)
        try write(current)
        PricingCatalog.applyCustomRates(current)
        return current
    }

    private func write(_ rates: [String: ModelRateRule]) throws {
        let target = try location()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(rates).write(to: target, options: .atomic)
    }

    private func location() throws -> URL {
        if let file { return file }
        return try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
            .appendingPathComponent("Tokenly/custom-pricing.json")
    }
}

actor ManifestStore {
    static let shared = ManifestStore()
    private let file: URL?

    init(file: URL? = nil) { self.file = file }

    func loadCached() throws -> SchemaManifest? {
        let target = try location()
        do {
            let data = try Data(contentsOf: target)
            return try JSONDecoder().decode(SchemaManifest.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func installSigned(_ data: Data, publicKeyBase64: String) throws -> SchemaManifest {
        let envelope = try JSONDecoder().decode(SignedManifestEnvelope.self, from: data)
        let manifest = try envelope.verify(using: publicKeyBase64)
        try save(manifest)
        PricingCatalog.applyManifest(manifest)
        return manifest
    }

    func refreshRemote(from url: URL, publicKeyBase64: String) async throws -> SchemaManifest {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              data.count <= 512 * 1024 else {
            throw ManifestValidationError.fetchFailed
        }
        return try installSigned(data, publicKeyBase64: publicKeyBase64)
    }

    private func save(_ manifest: SchemaManifest) throws {
        let target = try location()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(manifest).write(to: target, options: .atomic)
    }

    private func location() throws -> URL {
        if let file { return file }
        return try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
            .appendingPathComponent("Tokenly/schema-manifest.json")
    }
}
