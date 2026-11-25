enum ProviderID: String, CaseIterable, Codable, Hashable, Sendable {
    case codex
    case claudeCode = "claude-code"
    case antigravity
    case geminiCLI = "gemini-cli"

    var quotaName: String {
        switch self {
        case .codex: "Codex"
        case .claudeCode: "Claude Code"
        case .antigravity: "Antigravity"
        case .geminiCLI: "Gemini CLI"
        }
    }

    var quotaSymbol: String {
        switch self {
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .claudeCode: "asterisk"
        case .antigravity: "sparkles"
        case .geminiCLI: "terminal"
        }
    }
}
