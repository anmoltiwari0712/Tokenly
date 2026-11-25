import AppIntents

extension ProviderID: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Provider"
    static let caseDisplayRepresentations: [ProviderID: DisplayRepresentation] = [
        .codex: "Codex",
        .claudeCode: "Claude Code",
        .antigravity: "Antigravity",
        .geminiCLI: "Gemini CLI"
    ]
}

protocol ProviderSelectionIntent {
    var selectedProviders: [ProviderID] { get }
}

struct SingleProviderIntent: WidgetConfigurationIntent, ProviderSelectionIntent {
    static let title: LocalizedStringResource = "Choose a provider"
    static let description = IntentDescription("Show the quota for one provider.")

    @Parameter(title: "Provider", default: .codex)
    var provider: ProviderID

    var selectedProviders: [ProviderID] { [provider] }
}

struct MultipleProvidersIntent: WidgetConfigurationIntent, ProviderSelectionIntent {
    static let title: LocalizedStringResource = "Choose providers"
    static let description = IntentDescription("Show quotas for up to four providers.")

    @Parameter(title: "Providers", default: [.codex, .claudeCode, .antigravity, .geminiCLI])
    var providers: [ProviderID]

    var selectedProviders: [ProviderID] {
        var seen = Set<ProviderID>()
        return providers.filter { seen.insert($0).inserted }
    }
}
