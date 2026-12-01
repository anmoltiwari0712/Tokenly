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

struct ProviderQuotaWindow: Identifiable, Hashable, Codable {
    let id: String
    let label: String
    let remainingPct: Double
    let consumedPct: Double
    let resetLabel: String
    let countdownSeconds: Int?
}

struct ProviderStatus: Identifiable {
    let id: TokenlyAgentId
    let name: String
    let status: QuotaStatus
    let observedAt: String?
    let primaryWindow: ProviderQuotaWindow?
    let otherWindows: [ProviderQuotaWindow]
    let lifetimeLabel: String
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

struct SessionEntry: Identifiable {
    let report: ProjectSessionReport
    let project: String
    var id: ProjectSessionKey { report.id }
    var agentId: TokenlyAgentId { TokenlyAgentId(id.provider) }
    var model: String { report.models.isEmpty ? "Unknown model" : report.models.sorted().joined(separator: ", ") }
    var lastActive: String { report.last.formatted(date: .abbreviated, time: .shortened) }
    var totals: UsageTotals { report.usage.totals }
    var responses: Int { totals.requestCount }
    var estApiValueUsd: Double? { totals.usdEstimate }
    var isPartialValue: Bool { totals.partiallyPriced }
}

struct ModelUsageEntry: Identifiable {
    let id: ProjectModelKey
    let totals: UsageTotals
    let sharePct: Double?
    var tokensM: Double { Double(totals.knownTokens ?? 0) / 1_000_000 }
    var model: String { id.model ?? "Unknown model" }
    var agentId: TokenlyAgentId { TokenlyAgentId(id.provider) }
    var responses: Int { totals.requestCount }
    var estApiValueUsd: Double? { totals.usdEstimate }
}

extension UsageTotals {
    var usdEstimate: Double? { estimatedCosts["USD"].map { NSDecimalNumber(decimal: $0.amount).doubleValue } }
    var usdCacheSavings: Double? { cacheSavings["USD"].map { NSDecimalNumber(decimal: $0.amount).doubleValue } }
    var partiallyPriced: Bool { (estimatedCosts["USD"]?.recordedRequests ?? 0) < requestCount }
    var cachePercent: Double? { TokenlyFormat.percentage(cachedInput.value, of: knownInputTokens) }
    var recordedCharges: String {
        guard !actualCosts.isEmpty else { return "Unavailable" }
        return actualCosts.sorted { $0.key < $1.key }.map { code, cost in
            cost.amount.formatted(.currency(code: code)) + " " + code
        }.joined(separator: ", ")
    }
}

// MARK: - Formatters

enum TokenlyFormat {
    static func count(_ value: Int64?) -> String {
        guard let value else { return "—" }
        return value < 1_000 ? value.formatted() : volume(Double(value) / 1_000_000)
    }

    static func percentage(_ part: Int64?, of whole: Int64?) -> Double? {
        guard let part, let whole, whole > 0 else { return nil }
        return Double(part) * 100 / Double(whole)
    }

    static func percent(_ value: Double?) -> String {
        value.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0...1))) } ?? "—"
    }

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
