import Foundation

enum ProviderID: String, Codable, Hashable, Sendable {
    case codex
    case claudeCode = "claude-code"
    case antigravity
    case geminiCLI = "gemini-cli"
}

enum UsageReliability: String, Codable, Sendable {
    case verified
    case estimated
    case incomplete
}

struct TokenCounts: Codable, Equatable, Sendable {
    // Input buckets are disjoint. Output includes reasoning when reported.
    let freshInput: Int64?
    let cachedInput: Int64?
    let cacheCreation: Int64?
    let output: Int64?
    let reasoning: Int64?
}

struct UsageRecord: Codable, Equatable, Sendable {
    let providerID: ProviderID
    let modelID: String?
    let projectID: String?
    let sessionID: String?
    let requestID: String
    let timestamp: Date
    let tokens: TokenCounts
    let estimatedCost: UsageCost?
    let actualCost: UsageCost?
    let sourceID: String
    let reliability: UsageReliability
}

struct UsageCost: Codable, Equatable, Sendable {
    let amount: Decimal
    let currencyCode: String
}
