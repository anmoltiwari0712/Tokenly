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
    private(set) var accountConnections: Set<BillingConnection> = []
    private(set) var googleAccounts: [LiveBillingClient.GoogleBillingAccount]?
    private(set) var googleTable: String?
    private(set) var googleDiscoveryIssue: String?
    private(set) var googleExports: [GoogleBillingExport] = []
    private(set) var googleAwaitingSignIn = false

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
            let previous = try await store.read(source).map(SavedBillingConnection.init(stored:))
            try await store.save(configuration, for: source)
            if case .claude(let session) = previous { try? await session.revoke() }
            accountConnections.remove(source)
            if source == .googleCloud { googleTable = configuration }
            connected.insert(source)
            reports[source] = report
            issues[source] = nil
            return true
        } catch {
            issues[source] = description(for: error)
            return false
        }
    }

    func signInWithGoogle() async {
        guard busy.insert(.googleCloud).inserted else { return }
        defer {
            busy.remove(.googleCloud)
            googleAwaitingSignIn = false
        }
        do {
            guard let clientID = GoogleBillingOAuth.Client.registered else { throw BillingSignInError.googleClient }
            googleAwaitingSignIn = true
            let (session, token) = try await GoogleBillingOAuth.signIn(clientID)
            googleAwaitingSignIn = false
            try await store.save(SavedBillingConnection.google(session).storedValue(), for: .googleCloud)
            connected.insert(.googleCloud)
            accountConnections.insert(.googleCloud)
            googleTable = nil
            googleAccounts = nil
            googleExports = []
            googleDiscoveryIssue = nil
            reports[.googleCloud] = nil
            issues[.googleCloud] = nil
            try await discoverGoogleExports(token: token)
        } catch {
            issues[.googleCloud] = description(for: error)
        }
    }

    func signInToClaudeConsole() async -> Bool {
        guard busy.insert(.anthropic).inserted else { return false }
        defer { busy.remove(.anthropic) }
        do {
            let (session, token) = try await ClaudeBillingSession.signIn()
            let report = try await client.fetch(.anthropic, configuration: token, bearer: true)
            try await store.save(SavedBillingConnection.claude(session).storedValue(), for: .anthropic)
            connected.insert(.anthropic)
            accountConnections.insert(.anthropic)
            reports[.anthropic] = report
            issues[.anthropic] = nil
            return true
        } catch {
            issues[.anthropic] = description(for: error)
            return false
        }
    }

    func attachGoogleTable(_ table: String) async -> Bool {
        guard accountConnections.contains(.googleCloud) else {
            return await connect(.googleCloud, configuration: table)
        }
        guard busy.insert(.googleCloud).inserted else { return false }
        defer { busy.remove(.googleCloud) }
        do {
            _ = try LiveBillingClient.googleTable(table)
            guard let saved = try await store.read(.googleCloud),
                  case .google(var session) = try SavedBillingConnection(stored: saved) else {
                throw LiveBillingError.keychain
            }
            let token = try await GoogleBillingOAuth.accessToken(session)
            let report = try await client.googleTableReport(table, token: token)
            session.table = table
            try await store.save(SavedBillingConnection.google(session).storedValue(), for: .googleCloud)
            googleTable = table
            reports[.googleCloud] = report
            issues[.googleCloud] = nil
            return true
        } catch {
            issues[.googleCloud] = description(for: error)
            return false
        }
    }

    private func discoverGoogleExports(token: String) async throws {
        let accounts: [LiveBillingClient.GoogleBillingAccount]
        do {
            accounts = try await client.googleAccounts(token: token)
            googleAccounts = accounts
        } catch {
            try Task.checkCancellation()
            googleAccounts = nil
            googleExports = []
            googleDiscoveryIssue = "Couldn’t list Cloud Billing accounts. Check your account permissions."
            return
        }

        do {
            googleExports = try await client.googleExports(accounts: accounts, token: token)
            googleDiscoveryIssue = nil
        } catch {
            try Task.checkCancellation()
            googleExports = []
            googleDiscoveryIssue = "Couldn’t search BigQuery for billing exports. Check BigQuery access or try Refresh."
        }
    }

    func disconnect(_ source: BillingConnection) async {
        guard busy.insert(source).inserted else { return }
        defer { busy.remove(source) }
        do {
            let previous = try await store.read(source).map(SavedBillingConnection.init(stored:))
            try await store.remove(source)
            accountConnections.remove(source)
            connected.remove(source)
            if source == .googleCloud {
                googleAccounts = nil
                googleExports = []
                googleTable = nil
                googleDiscoveryIssue = nil
            }
            reports[source] = nil
            issues[source] = nil
            do {
                switch previous {
                case .google(let session): try await GoogleBillingOAuth.revoke(session)
                case .claude(let session): try await session.revoke()
                default: break
                }
            } catch {
                issues[source] = "Disconnected locally. To revoke access, open your provider’s account settings."
            }
        } catch {
            issues[source] = description(for: error)
        }
    }

    private func refresh(_ source: BillingConnection) async {
        guard busy.insert(source).inserted else { return }
        defer { busy.remove(source) }
        do {
            guard let stored = try await store.read(source) else {
                connected.remove(source)
                accountConnections.remove(source)
                reports[source] = nil
                return
            }
            connected.insert(source)
            switch try SavedBillingConnection(stored: stored) {
            case .legacy(let configuration):
                if source == .googleCloud { googleTable = configuration }
                reports[source] = try await client.fetch(source, configuration: configuration)
            case .claude(let session):
                accountConnections.insert(source)
                let (renewed, token) = try await session.refresh()
                try await store.save(SavedBillingConnection.claude(renewed).storedValue(), for: source)
                reports[source] = try await client.fetch(source, configuration: token, bearer: true)
            case .google(let session):
                accountConnections.insert(source)
                googleTable = session.table
                let token = try await GoogleBillingOAuth.accessToken(session)
                try await discoverGoogleExports(token: token)
                if let table = session.table {
                    reports[source] = try await client.googleTableReport(table, token: token)
                }
            }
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
        (error as? BillingSignInError)?.errorDescription ?? (error as? LiveBillingError)?.errorDescription ?? "Couldn’t read this billing source. Try refreshing again."
    }
}
