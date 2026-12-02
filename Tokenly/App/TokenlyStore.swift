import SwiftUI
import AppKit
import Observation
import UniformTypeIdentifiers

enum ExportRows: Equatable {
    case sessions([ProjectSessionKey])
    case models([ProjectModelKey])
    case projects([ProjectSelection])
}

struct ExportRowsPreference: PreferenceKey {
    static let defaultValue: ExportRows? = nil
    static func reduce(value: inout ExportRows?, nextValue: () -> ExportRows?) {
        value = nextValue() ?? value
    }
}

// MARK: - Observable Application Store

@MainActor
@Observable
final class TokenlyStore {
    var activePage: TokenlyPage = .overview
    var range: TokenlyRange = .sevenDays
    var agentFilter: TokenlyAgentId? = nil
    var activitySearchSeed: String = ""
    var isDarkMode: Bool = {
        if let raw = UserDefaults.standard.string(forKey: "workspaceAppearance") {
            if raw == "Light" { return false }
        }
        return true
    }()

    func applySystemAppearance() {
        NSApp.appearance = NSAppearance(named: isDarkMode ? .darkAqua : .aqua)
    }
    private(set) var now = Date.now
    private var day = Calendar.current.startOfDay(for: .now)
    private var pricingRevision = 0
    var edgeHUDController: ScreenEdgeHUDController? = nil
    var notchHUDController: NotchHUDController? = nil
    var licenseController: LicenseController? = nil
    var desktopWidgetManager: DesktopWidgetManager? = nil

    func reloadPricing() {
        pricingRevision += 1
    }

    struct Query: Equatable {
        let range: TokenlyRange
        let agent: TokenlyAgentId?
        let calendar: Calendar
        let today: Date
        let revision: Int
        let pricingRevision: Int

        var start: Date? {
            range == .all ? nil : calendar.date(byAdding: .day, value: 1 - range.overviewRange.dayCount, to: today)
        }
    }

    var query: Query {
        let calendar = Calendar.current
        return Query(range: range, agent: agentFilter, calendar: calendar,
                     today: day, revision: projectModel?.financeRevision ?? 0, pricingRevision: pricingRevision)
    }

    private(set) var workspace: WorkspaceAnalytics?
    private(set) var readFailed = false
    private var loadedQuery: Query?
    var readStatus: String? {
        if readFailed { return "Couldn’t read recorded usage" }
        return workspace == nil ? "Loading recorded usage…" : nil
    }

    private(set) var sessions: [SessionEntry] = []
    private(set) var models: [ModelUsageEntry] = []
    var totals: UsageTotals { workspace?.usage.totals ?? UsageTotals() }

    func load(_ query: Query) async {
        if loadedQuery?.range != query.range || loadedQuery?.agent != query.agent ||
            loadedQuery?.today != query.today || loadedQuery?.calendar != query.calendar {
            workspace = nil
            sessions = []
            models = []
        }
        readFailed = false
        do {
            let repository = try await SQLiteUsageRepository.open()
            let result = try await repository.workspaceAnalytics(provider: query.agent?.providerID, starting: query.start,
                                                                 through: .now, hourly: query.range == .today, calendar: query.calendar)
            try Task.checkCancellation()
            guard self.query == query else { return }
            loadedQuery = query
            apply(result)
        } catch {
            if !Task.isCancelled && self.query == query {
                readFailed = true
                workspace = nil
                sessions = []
                models = []
            }
        }
    }

    func apply(_ result: WorkspaceAnalytics) {
        sessions = result.sessions.values.sorted {
            $0.last == $1.last ? ($0.id.provider.rawValue, $0.id.session) < ($1.id.provider.rawValue, $1.id.session) : $0.last > $1.last
        }.map { session in
            let projects = result.sessionProjects[session.id, default: []].map(result.projectName).sorted()
            return SessionEntry(report: session, project: projects.joined(separator: ", "))
        }
        models = result.models.map { id, usage in
            ModelUsageEntry(id: id, totals: usage.totals,
                            sharePct: TokenlyFormat.percentage(usage.totals.knownTokens, of: result.usage.totals.knownTokens))
        }.sorted {
            let lhs = $0.totals.knownTokens ?? -1, rhs = $1.totals.knownTokens ?? -1
            return lhs == rhs ? ($0.model, $0.agentId.rawValue) < ($1.model, $1.agentId.rawValue) : lhs > rhs
        }
        workspace = result
    }

    private(set) weak var quotaMonitor: QuotaMonitor?
    private(set) weak var usage: UsageOverviewModel?
    private(set) weak var projectModel: ProjectAnalyticsModel?
    private(set) weak var access: ProviderAccess?
    private(set) weak var wakeController: AgentWakeController?

    @ObservationIgnored private var tickerTask: Task<Void, Never>?

    init() {
        tickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                self.now = .now
                let day = Calendar.current.startOfDay(for: self.now)
                if day != self.day { self.day = day }
            }
        }
    }

    func toggleTheme() {
        isDarkMode.toggle()
        UserDefaults.standard.set(isDarkMode ? "Dark" : "Light", forKey: "workspaceAppearance")
        applySystemAppearance()
    }

    deinit {
        tickerTask?.cancel()
    }

    func connect(
        quotaMonitor: QuotaMonitor,
        usage: UsageOverviewModel,
        projects: ProjectAnalyticsModel,
        access: ProviderAccess,
        wakeController: AgentWakeController? = nil
    ) {
        self.quotaMonitor = quotaMonitor
        self.usage = usage
        self.projectModel = projects
        self.access = access
        self.wakeController = wakeController
    }

    var projects: [ProjectDirectoryEntry] {
        projectModel?.directory?.filter { $0.id != .unassigned } ?? []
    }

    func refreshProjects() {
        guard let projectModel, let access else { return }
        usage?.refreshProjects(projects: projectModel, access: access)
    }

    var preferredColorScheme: ColorScheme {
        isDarkMode ? .dark : .light
    }

    private var quotaSnapshot: QuotaSnapshot { quotaMonitor?.snapshot ?? .unavailable }
    var lastRefreshedLabel: String {
        quotaSnapshot.providers.map(\.updatedAt).max()?.formatted(date: .abbreviated, time: .shortened) ?? "Unavailable"
    }

    var nextReset: String { upcomingResets.first?.resetText ?? "Unavailable" }

    var upcomingResets: [UpcomingResetItem] {
        quotaSnapshot.upcomingResets(after: now).map { item in
            let agent = TokenlyAgentId(item.provider)
            let seconds = Int(item.reset.timeIntervalSince(now))
            return UpcomingResetItem(id: "\(agent.id)-\(item.window.id)", agentId: agent, agentName: agent.displayName,
                                     windowLabel: item.window.title, resetText: TokenlyFormat.countdown(seconds), countdownSeconds: seconds)
        }
    }

    let claudeSetup = ClaudeQuotaCapture.setupJSON()

    var providers: [ProviderStatus] {
        TokenlyAgentId.allCases.map { agent in
            let quota = quotaSnapshot.quota(for: agent.providerID)
            let windows: [ProviderQuotaWindow] = (quota?.windows ?? []).compactMap { window in
                guard let remaining = quota?.remaining(for: window, at: now) else { return nil }
                let seconds = window.resetsAt.map { Int($0.timeIntervalSince(now)) }
                return ProviderQuotaWindow(id: String(describing: window.id), label: window.title,
                                           remainingPct: remaining, consumedPct: 100 - remaining,
                                           resetLabel: seconds.map { "Resets in " + TokenlyFormat.countdown($0) } ?? "Reset unavailable",
                                           countdownSeconds: seconds)
            }.sorted { $0.remainingPct < $1.remainingPct }
            let primary = windows.first
            let status = quota?.status(for: quota?.tightestWindow, at: now) ?? .unavailable
            let setup = agent == .claudeCode ? claudeSetup : agent == .geminiCli ? "/stats model" : nil
            let lifetime = usage?.recordedUsage(for: agent.providerID)
            let lifetimeLabel: String
            if let tokens = lifetime?.tokens {
                lifetimeLabel = TokenlyFormat.count(tokens) + " lifetime tokens"
            } else if lifetime?.requests == 0 {
                lifetimeLabel = "No recorded usage"
            } else {
                lifetimeLabel = "Lifetime tokens unavailable"
            }
            return ProviderStatus(id: agent, name: agent.displayName,
                                  status: primary.map { window in
                                      if window.remainingPct == 0 { return .exhausted }
                                      return window.remainingPct <= Double(quota?.warningPercent ?? 20) ? .nearLimit : .healthy
                                  } ?? status,
                                  observedAt: quota.map { "Observed " + $0.updatedAt.formatted(date: .abbreviated, time: .shortened) },
                                  primaryWindow: primary, otherWindows: Array(windows.dropFirst()),
                                  lifetimeLabel: lifetimeLabel,
                                  setupHint: agent == .geminiCli ? "Check quota inside Gemini CLI" : agent == .claudeCode ? "Claude Code status line settings" : nil,
                                  setupActionLabel: agent == .claudeCode ? "Copy status line settings" : "Copy /stats command",
                                  setupCommand: setup, statusNote: quotaMonitor?.refreshIssues[agent.providerID])
        }
    }

    func refreshQuotas() { quotaMonitor?.refresh() }

    func viewAgentUsage(_ agent: TokenlyAgentId) {
        agentFilter = agent
        usage?.selectProvider(agent.providerID)
        activePage = .overview
    }

    func inspectProjectActivity(_ projectName: String) {
        activitySearchSeed = projectName
        activePage = .activity
    }

    func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    var visibleExportRows: ExportRows?

    var canExport: Bool {
        switch activePage {
        case .providers: return true
        case .projects: return projectModel?.selection == nil ? projectModel?.directory != nil : projectModel?.reports != nil
        default: return workspace != nil
        }
    }

    func exportCurrentViewCsv() {
        switch (activePage, visibleExportRows) {
        case (.activity, .sessions(let keys)):
            let lookup = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
            exportSessionsCsv(keys.compactMap { lookup[$0] })
        case (.models, .models(let keys)):
            let lookup = Dictionary(uniqueKeysWithValues: models.map { ($0.id, $0) })
            exportModelsCsv(keys.compactMap { lookup[$0] })
        case (.projects, .projects(let keys)):
            let lookup = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
            exportProjectsCsv(keys.compactMap { lookup[$0] })
        case (.projects, _):
            if let projectModel, let selected = projectModel.selection {
                let report = projectModel.reports?.reports[selected]
                saveCsv(filename: "tokenly-project-detail.csv", headers: ["Agent"] + UsageTotals.workspaceCSVColumns,
                        rows: (report?.providers ?? [:]).sorted { $0.key.rawValue < $1.key.rawValue }.map {
                            [TokenlyAgentId($0.key).displayName] + $0.value.totals.workspaceCSVFields
                        })
            } else { exportProjectsCsv() }
        case (.activity, _): exportSessionsCsv()
        case (.models, _): exportModelsCsv()
        case (.providers, _):
            let rows = providers.filter { providerExportFilter == nil || $0.id == providerExportFilter }.flatMap { provider -> [[String]] in
                let windows = [provider.primaryWindow].compactMap { $0 } + provider.otherWindows
                if windows.isEmpty { return [[provider.name, "", "Unavailable", ""]] }
                return windows.map { [provider.name, $0.label, String($0.remainingPct), $0.resetLabel] }
            }
            saveCsv(filename: "tokenly-quotas.csv", headers: ["Agent", "Window", "Remaining (%)", "Reset"], rows: rows)
        default:
            let agents = (workspace?.agents ?? [:]).sorted { $0.key.rawValue < $1.key.rawValue }
            saveCsv(filename: "tokenly-usage-\(range.rawValue).csv", headers: ["Agent"] + UsageTotals.workspaceCSVColumns,
                    rows: agents.map { [TokenlyAgentId($0.key).displayName] + $0.value.totals.workspaceCSVFields })
        }
    }

    var providerExportFilter: TokenlyAgentId?

    @discardableResult func exportModelsCsv(_ entries: [ModelUsageEntry]? = nil) -> Bool {
        saveCsv(filename: "tokenly-models-\(range.rawValue).csv", headers: ["Model", "Agent", "Share (%)"] + UsageTotals.workspaceCSVColumns,
                rows: (entries ?? models).map { [$0.model, $0.agentId.displayName, $0.sharePct.map { String($0) } ?? ""] + $0.totals.workspaceCSVFields })
    }

    @discardableResult func exportProjectsCsv(_ entries: [ProjectDirectoryEntry]? = nil) -> Bool {
        saveCsv(filename: "tokenly-projects-all-time.csv", headers: ["Project", "Agents", "Last active"] + UsageTotals.workspaceCSVColumns,
                rows: (entries ?? projects).map { project in
                    let names = TokenlyAgentId.allCases.filter { project.activity.providers.contains($0.providerID) }.map(\.displayName)
                    return [project.name, names.joined(separator: ", "), project.activity.lastActivity?.ISO8601Format() ?? ""] + project.activity.totals.workspaceCSVFields
                })
    }

    @discardableResult func exportSessionsCsv(_ entries: [SessionEntry]? = nil) -> Bool {
        saveCsv(filename: "tokenly-sessions-\(range.rawValue).csv", headers: ["Project", "Agent", "Model", "Last active"] + UsageTotals.workspaceCSVColumns,
                rows: (entries ?? sessions).map { [$0.project, $0.agentId.displayName, $0.model, $0.report.last.ISO8601Format()] + $0.totals.workspaceCSVFields })
    }

    @discardableResult private func saveCsv(filename: String, headers: [String], rows: [[String]]) -> Bool {
        func escape(_ value: String) -> String {
            "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        let csvLines = [headers.map(escape).joined(separator: ",")]
            + rows.map { $0.map(escape).joined(separator: ",") }
        let csvString = csvLines.joined(separator: "\n")

        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try csvString.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }
}
