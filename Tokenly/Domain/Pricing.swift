import Foundation

enum PricingCatalog {
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var manifest: SchemaManifest = .bundled
        private var customRates: [String: ModelRateRule] = [:]

        func currentManifest() -> SchemaManifest {
            lock.withLock { manifest }
        }

        func currentCustomRates() -> [String: ModelRateRule] {
            lock.withLock { customRates }
        }

        func setManifest(_ newManifest: SchemaManifest) {
            lock.withLock { manifest = newManifest }
        }

        func setCustomRates(_ newRates: [String: ModelRateRule]) {
            lock.withLock { customRates = newRates }
        }
    }

    private static let state = State()

    static var version: String { state.currentManifest().version }
    static var activeManifest: SchemaManifest { state.currentManifest() }
    static var customRates: [String: ModelRateRule] { state.currentCustomRates() }

    static func applyManifest(_ manifest: SchemaManifest) {
        state.setManifest(manifest)
    }

    static func applyCustomRates(_ rates: [String: ModelRateRule]) {
        state.setCustomRates(rates)
    }

    static func loadSavedConfiguration() async {
        if let manifest = try? await ManifestStore.shared.loadCached() {
            state.setManifest(manifest)
        }
        if let custom = try? await CustomPricingStore.shared.load() {
            state.setCustomRates(custom)
        }
    }

    static func estimate(_ record: UsageRecord) -> UsageCost? {
        guard let model = record.modelID?.lowercased(),
              let fresh = record.tokens.freshInput, let cached = record.tokens.cachedInput,
              let output = record.tokens.output else { return nil }
        guard let rate = rate(for: model, provider: record.providerID) else { return nil }
        let write = record.tokens.cacheCreation
        // Claude Code reports cache writes separately. A missing bucket makes its estimate unavailable.
        if record.providerID == .claudeCode && write == nil { return nil }
        if let write, write > 0, rate.assumedWrite == nil { return nil }
        let dollars = (
            Decimal(fresh) * rate.fresh + Decimal(cached) * rate.cached
            + Decimal(write ?? 0) * (rate.assumedWrite ?? 0) + Decimal(output) * rate.output
        ) / 1_000_000
        return UsageCost(amount: dollars, currencyCode: "USD")
    }

    static func cacheSavings(_ record: UsageRecord) -> UsageCost? {
        guard let model = record.modelID?.lowercased(),
              let cached = record.tokens.cachedInput, cached > 0 else { return nil }
        guard let rate = rate(for: model, provider: record.providerID) else { return nil }
        let write = record.tokens.cacheCreation
        if record.providerID == .claudeCode && write == nil { return nil }
        if let write, write > 0, rate.assumedWrite == nil { return nil }
        let delta = rate.fresh - rate.cached
        guard delta > 0 else { return nil }
        let saved = (Decimal(cached) * delta) / 1_000_000
        return UsageCost(amount: saved, currencyCode: "USD")
    }

    static func rate(for lowercaseModel: String, provider: ProviderID) -> ModelRateRule? {
        let manifest = state.currentManifest()
        let custom = state.currentCustomRates()

        // 1. User custom exact override takes highest priority.
        if let exactCustom = custom[lowercaseModel] {
            return exactCustom
        }
        // 2. Longest matching custom prefix override (handles date-suffixed custom models).
        if let prefixCustom = custom
            .filter({ lowercaseModel.hasPrefix($0.key) })
            .max(by: { $0.key.count < $1.key.count })?.value {
            return prefixCustom
        }
        // 3. Provider-qualified manifest entry.
        if let scoped = manifest.providerModels["\(provider.rawValue)|\(lowercaseModel)"] {
            return scoped
        }
        // 4. Exact manifest entry.
        if let exact = manifest.models[lowercaseModel] {
            return exact
        }
        // 5. Longest matching manifest prefix fallback so new snapshots price smoothly.
        return manifest.prefixRules
            .filter { lowercaseModel.hasPrefix($0.prefix.lowercased()) }
            .max { $0.prefix.count < $1.prefix.count }?.rate
    }
}
