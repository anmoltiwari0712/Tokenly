import Foundation
import Observation

@MainActor @Observable
final class LiveBillingMonitor {
    private(set) var reports: [BillingConnection: LiveBillingReport] = [:]
    private(set) var connected: Set<BillingConnection> = []
    private(set) var issues: [BillingConnection: String] = [:]
    private(set) var busy: Set<BillingConnection> = []
    private(set) var codexPlan: String?
    private(set) var claudePlan: String?
    private(set) var antigravityCredits: Int64?
    private(set) var creditsObservedAt: Date?
    private(set) var checkingAccounts = false

    private let store = BillingConnectionStore()
    private let client = LiveBillingClient()
    @ObservationIgnored private var monitor: Task<Void, Never>?

    func startMonitoring() {
        guard monitor == nil else { return }
        monitor = Task { [weak self] in
            while let self, !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(for: .seconds(900)) }
                catch { return }
            }
        }
    }

    func refresh() async {
        async let openAI: Void = refresh(.openAI)
        async let claude: Void = refresh(.anthropic)
        async let google: Void = refresh(.googleCloud)
        async let accounts: Void = refreshAccounts()
        _ = await (openAI, claude, google, accounts)
    }

    func connect(_ source: BillingConnection, configuration: String) async -> Bool {
        guard busy.insert(source).inserted else { return false }
        defer { busy.remove(source) }
        do {
            let report = try await client.fetch(source, configuration: configuration)
            try await store.save(configuration, for: source)
            connected.insert(source)
            reports[source] = report
            issues[source] = nil
            return true
        } catch {
            issues[source] = description(for: error)
            return false
        }
    }

    func disconnect(_ source: BillingConnection) async {
        guard busy.insert(source).inserted else { return }
        defer { busy.remove(source) }
        do {
            try await store.remove(source)
            connected.remove(source)
            reports[source] = nil
            issues[source] = nil
        } catch {
            issues[source] = description(for: error)
        }
    }

    private func refresh(_ source: BillingConnection) async {
        guard busy.insert(source).inserted else { return }
        defer { busy.remove(source) }
        do {
            guard let configuration = try await store.read(source) else {
                connected.remove(source)
                reports[source] = nil
                issues[source] = nil
                return
            }
            connected.insert(source)
            reports[source] = try await client.fetch(source, configuration: configuration)
            issues[source] = nil
        } catch {
            issues[source] = description(for: error)
        }
    }

    private func refreshAccounts() async {
        guard !checkingAccounts else { return }
        checkingAccounts = true
        defer { checkingAccounts = false }
        async let codex = try? CodexQuotaClient().fetchPlan()
        async let claude = Self.claudeStatus()
        async let credits = try? AntigravityQuotaClient().fetchCredits()
        codexPlan = await codex
        claudePlan = await claude
        if let current = await credits {
            antigravityCredits = current
            creditsObservedAt = .now
        } else {
            antigravityCredits = nil
            creditsObservedAt = nil
        }
    }

    private nonisolated static func claudeStatus() async -> String? {
        await Task.detached(priority: .utility) {
            struct Status: Decodable {
                let loggedIn: Bool
                let subscriptionType: String?
            }
            guard let executable = AntigravityQuotaClient.findExecutable("claude"),
                  let data = try? AntigravityQuotaClient.execute(executable, ["auth", "status", "--json"],
                      directory: FileManager.default.homeDirectoryForCurrentUser, timeout: 8),
                  let status = try? JSONDecoder().decode(Status.self, from: data), status.loggedIn else { return nil }
            if let plan = status.subscriptionType?.lowercased(), ["pro", "max", "team", "enterprise"].contains(plan) {
                return "Claude " + plan.capitalized
            }
            return "Signed in"
        }.value
    }

    private func description(for error: any Error) -> String {
        (error as? LiveBillingError)?.errorDescription ?? "Couldn’t read this billing source. Try refreshing again."
    }
}
