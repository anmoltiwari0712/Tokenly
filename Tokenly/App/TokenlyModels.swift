import SwiftUI

// MARK: - Navigation & Filter Enums

enum TokenlyAgentId: String, CaseIterable, Identifiable, Codable, Hashable {
    case codex
    case antigravity
    case claudeCode = "claude-code"
    case geminiCli = "gemini-cli"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .claudeCode: return "Claude Code"
        case .geminiCli: return "Gemini CLI"
        }
    }

    var shortCode: String {
        switch self {
        case .codex: return "CDX"
        case .antigravity: return "AGV"
        case .claudeCode: return "CLC"
        case .geminiCli: return "GEM"
        }
    }

    var lightHex: UInt32 {
        switch self {
        case .codex: return 0x16A34A
        case .antigravity: return 0x6366F1
        case .claudeCode: return 0xD97706
        case .geminiCli: return 0x0284C7
        }
    }

    var darkHex: UInt32 {
        switch self {
        case .codex: return 0x86EFAC
        case .antigravity: return 0xA78BFA
        case .claudeCode: return 0xFBBF24
        case .geminiCli: return 0x38BDF8
        }
    }

    func tint(for scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? darkHex : lightHex)
    }
}

enum TokenlyPage: String, CaseIterable, Identifiable, Hashable {
    case overview
    case providers
    case projects
    case activity
    case models
    case finances
    case insights
    case reports
    case widgets
    case settings

    var id: String { rawValue }

    var label: String {
        switch self {
        case .overview: return "Overview"
        case .providers: return "Providers"
        case .projects: return "Projects"
        case .activity: return "Activity"
        case .models: return "Models"
        case .finances: return "Finances"
        case .insights: return "Insights"
        case .reports: return "Reports"
        case .widgets: return "Widgets"
        case .settings: return "Settings"
        }
    }

    var breadcrumbTitle: String {
        switch self {
        case .overview: return "Usage overview"
        case .providers: return "Provider quotas"
        case .projects: return "Project directory"
        case .activity: return "Session activity"
        case .models: return "Model usage"
        case .finances: return "Finances & API value"
        case .insights: return "Usage insights"
        case .reports: return "Reports & exports"
        case .widgets: return "macOS widgets"
        case .settings: return "Settings & bridges"
        }
    }

    var sectionGroup: String {
        switch self {
        case .overview, .providers, .projects, .activity, .models:
            return "Workspace"
        case .finances, .insights, .reports:
            return "Analysis"
        case .widgets, .settings:
            return "Preferences"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "chart.bar"
        case .providers: return "network"
        case .projects: return "folder"
        case .activity: return "waveform.path.ecg"
        case .models: return "cpu"
        case .finances: return "creditcard"
        case .insights: return "lightbulb"
        case .reports: return "doc.text"
        case .widgets: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }

    static let workspaceItems: [TokenlyPage] = [.overview, .providers, .projects, .activity, .models]
    static let analysisItems: [TokenlyPage] = [.finances, .insights, .reports]
    static let preferenceItems: [TokenlyPage] = [.widgets, .settings]
}

enum TokenlyRange: String, CaseIterable, Identifiable {
    case today
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "Today"
        case .sevenDays: return "7 days"
        case .thirtyDays: return "30 days"
        case .all: return "All time"
        }
    }

    var subtitle: String {
        switch self {
        case .today: return "Thursday, 26 November 2026"
        case .sevenDays: return "20 – 26 Nov 2026 · Thursday, 26 November 2026"
        case .thirtyDays: return "28 Oct – 26 Nov 2026"
        case .all: return "May – Nov 2026 · 935.88M lifetime recorded"
        }
    }
}

enum OverviewMeasure: String, CaseIterable, Identifiable {
    case tokens
    case cost
    case responses

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tokens: return "Recorded tokens"
        case .cost: return "Est. API value (USD)"
        case .responses: return "Responses"
        }
    }
}

enum ChartStyleMode: String, CaseIterable, Identifiable {
    case area
    case bar

    var id: String { rawValue }

    var label: String {
        switch self {
        case .area: return "Trend"
        case .bar: return "Agent Split"
        }
    }
}

// MARK: - Domain Models

enum ProviderHealthStatus: String, Codable {
    case healthy
    case warning
    case unconfigured
    case cliCheck
}

struct ProviderQuotaWindow: Identifiable, Hashable, Codable {
    let id: String
    let label: String
    let remainingPct: Double
    let consumedPct: Double
    let resetLabel: String
    let countdownSeconds: Int?
}

struct ProviderStatus: Identifiable, Hashable, Codable {
    let id: TokenlyAgentId
    let name: String
    let status: ProviderHealthStatus
    let observedAt: String?
    let primaryWindow: ProviderQuotaWindow?
    let otherWindows: [ProviderQuotaWindow]
    let lifetimeTokensM: Double
    let setupHint: String?
    let setupActionLabel: String?
    let setupCommand: String?
    let statusNote: String?
}

struct UpcomingResetItem: Identifiable, Hashable, Codable {
    let id: String
    let agentId: TokenlyAgentId
    let agentName: String
    let windowLabel: String
    let resetText: String
    let countdownSeconds: Int?
}

struct DailyAgentPoint: Identifiable, Hashable, Codable {
    var id: String { "\(dayShort)-\(dateLabel)" }
    let dayShort: String
    let dateLabel: String
    let codexM: Double
    let antigravityM: Double
    let claudeCodeM: Double
    let geminiCliM: Double
    let totalM: Double
    let estCostUsd: Double
    let responses: Int
}

struct ProjectEntry: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let agentId: TokenlyAgentId
    let lastActive: String
    let recordedTokensM: Double?
    let inputTokensM: Double?
    let outputTokensK: Double?
    let estApiValueUsd: Double?
    let isPartialValue: Bool
    let recent7dTokensM: Double
    let sparkBars: [Double]
}

struct SessionEntry: Identifiable, Hashable, Codable {
    let id: String
    let project: String
    let agentId: TokenlyAgentId
    let model: String
    let dayShort: String
    let lastActive: String
    let tokensM: Double
    let responses: Int
    let estApiValueUsd: Double?
    let isPartialValue: Bool
    let cacheSharePct: Double
    let avgTokensPerResponseK: Double
}

struct ModelUsageEntry: Identifiable, Hashable, Codable {
    let id: String
    let model: String
    let agentId: TokenlyAgentId
    let tokensM: Double
    let sharePct: Double
    let responses: Int
    let cachedInputPct: Double
    let estApiValueUsd: Double?
}

// MARK: - Formatters

enum TokenlyFormat {
    static func volume(_ millions: Double) -> String {
        if millions == 0 { return "0" }
        if millions < 1 {
            let k = millions * 1_000
            let formatted = String(format: "%.2f", k).replacingOccurrences(of: ".00", with: "")
            return "\(formatted)K"
        }
        let formatted = String(format: "%.2f", millions).replacingOccurrences(of: ".00", with: "")
        return "\(formatted)M"
    }

    static func usd(_ amount: Double?, isPartial: Bool = false) -> String {
        guard let amount else { return "Unavailable" }
        let formatted = amount < 1
            ? String(format: "$%.4f", amount)
            : String(format: "$%.2f", amount)
        return isPartial ? "\(formatted) (partial)" : formatted
    }

    static func countdown(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let hrs = clamped / 3600
        let mins = (clamped % 3600) / 60
        let secs = clamped % 60
        return String(format: "%d:%02d:%02d", hrs, mins, secs)
    }
}

// MARK: - Tokenly Domain Bridges

extension TokenlyAgentId {
    var providerID: ProviderID {
        switch self {
        case .codex: return .codex
        case .antigravity: return .antigravity
        case .claudeCode: return .claudeCode
        case .geminiCli: return .geminiCLI
        }
    }
    init(_ provider: ProviderID) {
        switch provider {
        case .codex: self = .codex
        case .antigravity: self = .antigravity
        case .claudeCode: self = .claudeCode
        case .geminiCLI: self = .geminiCli
        }
    }
}

extension TokenlyPage {
    var sidebarPage: SidebarPage {
        switch self {
        case .overview: return .overview
        case .providers: return .providers
        case .projects: return .projects
        case .activity: return .activity
        case .models: return .models
        case .finances: return .finances
        case .insights: return .insights
        case .reports: return .reports
        case .widgets: return .widgets
        case .settings: return .settings
        }
    }
    init(_ page: SidebarPage) {
        switch page {
        case .overview: self = .overview
        case .providers: self = .providers
        case .projects: self = .projects
        case .activity: self = .activity
        case .models: self = .models
        case .finances: self = .finances
        case .insights: self = .insights
        case .reports: self = .reports
        case .widgets: self = .widgets
        case .settings: self = .settings
        }
    }
}

extension TokenlyRange {
    var overviewRange: OverviewRange {
        switch self {
        case .today: return .today
        case .sevenDays: return .week
        case .thirtyDays: return .month
        case .all: return .allTime
        }
    }
    init(_ range: OverviewRange) {
        switch range {
        case .today: self = .today
        case .week: self = .sevenDays
        case .month: self = .thirtyDays
        case .allTime: self = .all
        }
    }
}
