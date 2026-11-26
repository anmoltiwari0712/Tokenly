import SwiftUI

struct ModelsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: TokenlyStore

    @State private var searchText = ""
    @State private var agentFilter: TokenlyAgentId? = nil
    @State private var layoutMode: ModelsLayoutMode = .ledger
    @State private var sortKey: ModelSortKey = .tokens
    @State private var sortAscending = false

    private enum ModelsLayoutMode: String, CaseIterable {
        case ledger = "Distribution"
        case matrix = "Model × Agent Matrix"
    }

    private enum ModelSortKey {
        case tokens, responses, cached, value
    }

    private var filteredModels: [ModelUsageEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = store.models.filter { model in
            if let agentFilter, model.agentId != agentFilter { return false }
            if q.isEmpty { return true }
            return model.model.lowercased().contains(q)
                || model.agentId.displayName.lowercased().contains(q)
        }

        return base.sorted { a, b in
            let asc: Bool
            switch sortKey {
            case .tokens: asc = a.tokensM < b.tokensM
            case .responses: asc = a.responses < b.responses
            case .cached: asc = a.cachedInputPct < b.cachedInputPct
            case .value: asc = (a.estApiValueUsd ?? -1) < (b.estApiValueUsd ?? -1)
            }
            return sortAscending ? asc : !asc
        }
    }

    private var maxTokensM: Double {
        max(store.models.map(\.tokensM).max() ?? 1, 1)
    }

    private var restTokensM: Double {
        store.models.dropFirst(6).reduce(0) { $0 + $1.tokensM }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Header
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Model usage")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                    Text("Compare recorded models, prompt cache reuse, and estimated API value across coding agents")
                        .font(.system(size: 13))
                        .foregroundStyle(TokenlyPalette.textSecondary)
                }

                Spacer()

                HStack(spacing: 10) {
                    // Distribution / Matrix switcher
                    HStack(spacing: 2) {
                        ForEach(ModelsLayoutMode.allCases, id: \.self) { mode in
                            Button {
                                layoutMode = mode
                            } label: {
                                Text(mode.rawValue)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(layoutMode == mode ? TokenlyPalette.textPrimary : TokenlyPalette.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(layoutMode == mode ? TokenlyPalette.segmentedActive : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(TokenlyPalette.segmentedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                    )

                    Picker("Agent", selection: $agentFilter) {
                        Text("All agents").tag(TokenlyAgentId?.none)
                        ForEach(TokenlyAgentId.allCases) { agent in
                            Text(agent.displayName).tag(TokenlyAgentId?.some(agent))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 136)

                    RangeSegmentedPicker(selection: $store.range)
                }
            }

            if layoutMode == .ledger {
                distributionSection
            } else {
                allocationMatrixSection
            }

            // Search + Full Comparison Table
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(TokenlyPalette.textMuted)
                    TextField("Find model or agent...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(TokenlyPalette.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("\(filteredModels.count) models")
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.textMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(TokenlyPalette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(TokenlyPalette.controlBorder, lineWidth: 1)
                )

                modelsComparisonTable
            }
        }
    }

    private var distributionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Model distribution")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Spacer()
                Text("Share of recorded tokens")
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textMuted)
            }

            Divider().overlay(TokenlyPalette.divider)

            VStack(spacing: 16) {
                ForEach(store.models.prefix(6)) { model in
                    VStack(spacing: 6) {
                        HStack {
                            HStack(spacing: 6) {
                                Text(model.model)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                                Text("· \(model.agentId.displayName)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(TokenlyPalette.textMuted)
                            }
                            Spacer()
                            HStack(spacing: 10) {
                                Text(TokenlyFormat.volume(model.tokensM))
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(TokenlyPalette.textPrimary)
                                Text("\(model.sharePct.formatted(.number.precision(.fractionLength(0...1))))%")
                                    .font(.system(size: 12, design: .monospaced))
                                    .monospacedDigit()
                                    .frame(width: 44, alignment: .trailing)
                                    .foregroundStyle(TokenlyPalette.textMuted)
                            }
                        }

                        HairlineProgressBar(
                            progress: max(0.8, (model.tokensM / maxTokensM) * 100),
                            color: model.agentId.tint(for: colorScheme),
                            height: 7
                        )
                    }
                }
            }

            Divider().overlay(TokenlyPalette.divider)

            HStack {
                Text("2 more model and agent combinations")
                    .font(.system(size: 12))
                    .foregroundStyle(TokenlyPalette.textSecondary)
                Spacer()
                Text("\(TokenlyFormat.volume(restTokensM)) tokens")
                    .font(.system(size: 12, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(TokenlyPalette.textSecondary)
            }
        }
        .tokenlyCard()
    }

    private var allocationMatrixSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Model × Agent Allocation Matrix")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(TokenlyPalette.textPrimary)
                Spacer()
                Text("Intensity scaled by recorded volume")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(TokenlyPalette.textMuted)
            }

            Divider().overlay(TokenlyPalette.divider)

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text("Model").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Antigravity").frame(width: 130, alignment: .trailing)
                    Text("Codex").frame(width: 130, alignment: .trailing)
                    Text("Cached Input").frame(width: 110, alignment: .trailing)
                    Text("Est. API Value").frame(width: 120, alignment: .trailing)
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(TokenlyPalette.textMuted)
                .padding(.bottom, 4)

                ForEach(store.models) { model in
                    let agVal = model.agentId == .antigravity ? model.tokensM : 0
                    let cdxVal = model.agentId == .codex ? model.tokensM : 0
                    let agRatio = agVal / maxTokensM
                    let cdxRatio = cdxVal / maxTokensM

                    HStack(spacing: 6) {
                        Text(model.model)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        matrixCell(
                            value: agVal,
                            ratio: agRatio,
                            tint: TokenlyAgentId.antigravity.tint(for: colorScheme)
                        )
                        .frame(width: 130)

                        matrixCell(
                            value: cdxVal,
                            ratio: cdxRatio,
                            tint: TokenlyAgentId.codex.tint(for: colorScheme)
                        )
                        .frame(width: 130)

                        Text("\(String(format: "%.1f", model.cachedInputPct))%")
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(width: 110, alignment: .trailing)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                            .background(TokenlyPalette.surfaceMuted)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Text(TokenlyFormat.usd(model.estApiValueUsd))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(TokenlyPalette.textPrimary)
                            .frame(width: 120, alignment: .trailing)
                    }
                }
            }
        }
        .tokenlyCard()
    }

    private func matrixCell(value: Double, ratio: Double, tint: Color) -> some View {
        Text(value > 0 ? TokenlyFormat.volume(value) : "—")
            .font(.system(size: 12, weight: ratio > 0.5 ? .semibold : .regular, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(
                value == 0
                    ? TokenlyPalette.textMuted.opacity(0.6)
                    : (ratio > 0.5 ? (colorScheme == .dark ? Color(hex: 0x0E1410) : .white) : TokenlyPalette.textPrimary)
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(
                value > 0
                    ? tint.opacity(0.12 + ratio * 0.7)
                    : TokenlyPalette.surfaceMuted
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var modelsComparisonTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Model").frame(maxWidth: .infinity, alignment: .leading)
                Text("Agent").frame(width: 120, alignment: .leading)
                sortHeader("Tokens", key: .tokens).frame(width: 110, alignment: .trailing)
                sortHeader("Responses", key: .responses).frame(width: 110, alignment: .trailing)
                sortHeader("Cached input", key: .cached).frame(width: 115, alignment: .trailing)
                sortHeader("Est. API value", key: .value).frame(width: 130, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(TokenlyPalette.textMuted)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            Divider().overlay(TokenlyPalette.divider)

            ForEach(Array(filteredModels.enumerated()), id: \.element.id) { idx, model in
                HStack(spacing: 12) {
                    Text(model.model)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    AgentSwatchLabel(agentId: model.agentId, fontSize: 12)
                        .frame(width: 120, alignment: .leading)

                    Text(TokenlyFormat.volume(model.tokensM))
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .frame(width: 110, alignment: .trailing)

                    Text(model.responses.formatted())
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.textSecondary)
                        .frame(width: 110, alignment: .trailing)

                    Text("\(String(format: "%.1f", model.cachedInputPct))%")
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.green)
                        .frame(width: 115, alignment: .trailing)

                    Text(TokenlyFormat.usd(model.estApiValueUsd))
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TokenlyPalette.textPrimary)
                        .frame(width: 130, alignment: .trailing)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 11)

                if idx < filteredModels.count - 1 {
                    Divider().overlay(TokenlyPalette.divider)
                }
            }
        }
        .tokenlySurface()
    }

    private func sortHeader(_ title: String, key: ModelSortKey) -> some View {
        Button {
            if sortKey == key {
                sortAscending.toggle()
            } else {
                sortKey = key
                sortAscending = false
            }
        } label: {
            HStack(spacing: 3) {
                Spacer(minLength: 0)
                Text(title)
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 9))
            }
            .foregroundStyle(sortKey == key ? TokenlyPalette.textPrimary : TokenlyPalette.textMuted)
        }
        .buttonStyle(.plain)
    }
}
