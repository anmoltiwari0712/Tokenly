import Charts
import SwiftUI
import UniformTypeIdentifiers

struct UsageReportsDashboard: View {
    let showsInsights: Bool
    let revision: Int
    let quotas: QuotaMonitor

    private enum Preset: String, CaseIterable, Identifiable {
        case day = "Today"
        case week = "7 days"
        case month = "30 days"
        case custom = "Custom"

        var id: Self { self }
        var days: Int {
            switch self {
            case .day, .custom: 1
            case .week: 7
            case .month: 30
            }
        }
    }

    private struct Query: Equatable {
        let start: Date
        let end: Date
        let calendar: Calendar
        let provider: ProviderID?
        let revision: Int
        let retry: Int
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var chartRequests = false
    @State private var preset: Preset = .week
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
    @State private var customEnd = Date.now
    @State private var selectedProvider: ProviderID?
    @State private var retry = 0
    @State private var loaded: (query: Query, report: UsageReport)?
    @State private var failedQuery: Query?
    @State private var export: ReportFile?
    @State private var exportType = UTType.commaSeparatedText
    @State private var exporting = false
    @State private var preparingExport = false
    @State private var exportIssue = false

    private var palette: TokenlyPalette { TokenlyPalette(colorScheme: colorScheme) }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let lastCompleteDay = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let presetEnd = showsInsights && preset != .day ? lastCompleteDay : today
        let start = preset == .custom ? calendar.startOfDay(for: customStart) :
            calendar.date(byAdding: .day, value: 1 - preset.days, to: presetEnd) ?? presetEnd
        let end = preset == .custom ? calendar.startOfDay(for: customEnd) : presetEnd
        let query = Query(start: start, end: end, calendar: calendar, provider: selectedProvider,
                          revision: revision, retry: retry)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DashboardHeading(showsInsights ? "Usage insights" : "Usage reports",
                    showsInsights ? "Trends, cache utilization, and quota signals." : "Compare periods and export the underlying usage.")
                filters(today: today)
                if let loaded, loaded.query == query {
                    if showsInsights {
                        insightCards(loaded.report)
                    } else {
                        reportSections(loaded.report)
                    }
                } else if failedQuery == query {
                    ContentUnavailableView {
                        Label("Couldn’t load usage", systemImage: "exclamationmark.circle")
                    } actions: {
                        Button("Try Again") { retry += 1 }
                    }
                } else {
                    ProgressView("Loading recorded usage…")
                        .frame(maxWidth: .infinity, minHeight: 150)
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .task(id: query) { await load(query) }
        .fileExporter(isPresented: $exporting, document: export, contentType: exportType,
                      defaultFilename: "Tokenly Usage Report") { result in
            exportIssue = (try? result.get()) == nil
        }
        .alert("Couldn’t export the report", isPresented: $exportIssue) {
            Button("OK", role: .cancel) {}
        }
    }

    private func filters(today: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { periodPicker; Spacer(minLength: 0); providerPicker }
                VStack(alignment: .leading, spacing: 10) { periodPicker; providerPicker }
            }
            if preset == .custom {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { startPicker; endPicker(today: today) }
                    VStack(alignment: .leading, spacing: 10) { startPicker; endPicker(today: today) }
                }
            }
        }
    }

    private var periodPicker: some View {
        Picker("Report period", selection: $preset) {
            ForEach(Preset.allCases) { Text($0.rawValue).tag($0) }
        }
        .labelsHidden()
        .accessibilityLabel("Report period")
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var providerPicker: some View {
        AgentFilterMenu(provider: $selectedProvider)
    }

    private var startPicker: some View {
        DatePicker("From", selection: $customStart, in: ...customEnd, displayedComponents: .date)
    }

    private func endPicker(today: Date) -> some View {
        let endOfToday = Calendar.current.dateInterval(of: .day, for: today)?.end ?? .now
        return DatePicker("Through", selection: $customEnd, in: customStart...max(customStart, endOfToday.addingTimeInterval(-1)),
                          displayedComponents: .date)
    }

    private func reportSections(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) { reportHeading(report); Spacer(); exportMenu(report) }
                VStack(alignment: .leading, spacing: 8) { reportHeading(report); exportMenu(report) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    periodSummary(report.current, title: "Selected period", report: report)
                    periodSummary(report.previous, title: "Previous period", report: report)
                }
                VStack(spacing: 12) {
                    periodSummary(report.current, title: "Selected period", report: report)
                    periodSummary(report.previous, title: "Previous period", report: report)
                }
            }
            if report.current.usage.totals.requestCount > 0 || report.previous.usage.totals.requestCount > 0 {
                dailyChart(report)
            }
            if report.current.usage.totals.requestCount == 0 {
                ContentUnavailableView("No recorded requests", systemImage: "chart.bar",
                                       description: Text("Choose another date range or provider."))
            } else {
                if !report.current.providers.isEmpty {
                    card {
                        Text("By provider").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(report.current.sortedProviders, id: \.self) { provider in
                            if let usage = report.current.providers[provider] {
                                Divider()
                                HStack {
                                    AgentGlyph(provider: provider)
                                    metric(usage.totals.knownTokens.reportCount, provider.quotaName,
                                           detail: "\(usage.totals.requestCount.formatted()) requests")
                                }
                                if let tokens = usage.totals.knownTokens, let total = report.current.usage.totals.knownTokens, total > 0 {
                                    ProgressView(value: Double(tokens) / Double(total)).progressViewStyle(.linear)
                                        .tint(palette.tint(for: provider)).accessibilityLabel("Share of recorded tokens")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func reportHeading(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recorded usage").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if report.includesToday {
                Text("Today’s data is partial. The previous period shows full days.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func exportMenu(_ report: UsageReport) -> some View {
        Menu {
            Button("Export CSV…") { save(report, as: .commaSeparatedText) }
            Button("Export JSON…") { save(report, as: .json) }
            Button("Print or Save PDF…") { UsageReportPrinting.printReport(report) }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .fixedSize()
        .disabled(preparingExport)
    }

    private func periodSummary(_ period: UsageReportPeriod, title: String, report: UsageReport) -> some View {
        let totals = period.usage.totals
        return card {
            Text(title).font(.headline)
            Text(report.range.label(for: period.interval)).font(.caption).foregroundStyle(.secondary)
            Text(totals.knownTokens.reportCount)
                .font(.system(.title, design: .monospaced, weight: .semibold))
                .accessibilityLabel("\(totals.knownTokens.reportCount) recorded tokens")
            Text("\(totals.requestCount.formatted()) requests").font(.caption).foregroundStyle(.secondary)
            Divider()
            metric(totals.knownInputTokens.reportCount, "Input tokens")
            metric(totals.output.value.reportCount, "Output tokens")
            metric(totals.cachedInput.value.reportCount, "Cached input")
            metric(totals.estimatedCosts.reportAmounts, "Estimated API value")
            metric(totals.actualCosts.reportAmounts, "Recorded request charges")
            if period.usage.incompleteRequests > 0 {
                Text("\(period.usage.incompleteRequests.formatted()) requests have incomplete token counts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 245)
    }

    private struct ComparisonDay: Identifiable {
        let period: String
        let day: Date
        let index: Int
        let count: Int64
        var id: String { "\(period)/\(index)" }
    }

    private func dailyChart(_ report: UsageReport) -> some View {
        let calendar = report.range.calendar
        var samples: [ComparisonDay] = []
        for (name, period) in [("Selected", report.current), ("Previous", report.previous)] {
            for day in period.days.keys.sorted() {
                guard let totals = period.days[day]?.totals,
                      let value = chartRequests ? Int64(totals.requestCount) : totals.knownTokens,
                      let offset = calendar.dateComponents([.day], from: period.interval.start, to: day).day else { continue }
                samples.append(ComparisonDay(period: name, day: day, index: offset + 1, count: value))
            }
        }
        let points = samples
        return card {
            HStack {
                Text("Period comparison").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Compare by", selection: $chartRequests) {
                    Text("Tokens").tag(false)
                    Text("Responses").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Text("Days from the start of each period").font(.caption).foregroundStyle(.secondary)
            if points.isEmpty {
                Text("No reported counts for this measure.").font(.callout).foregroundStyle(.secondary)
            } else {
                Chart(points) { point in
                    BarMark(x: .value("Day", point.index), y: .value(chartRequests ? "Responses" : "Tokens", point.count))
                        .position(by: .value("Period", point.period)).foregroundStyle(by: .value("Period", point.period))
                        .accessibilityLabel(point.period + " · " + point.day.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue(point.count.formatted() + (chartRequests ? " responses" : " tokens"))
                }
                .chartForegroundStyleScale(domain: ["Selected", "Previous"], range: [palette.accent, palette.tint(for: .antigravity)])
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 7)) { value in
                    if let day = value.as(Int.self), day > 0 { AxisValueLabel { Text("Day \(day)") } }
                } }
                .frame(height: 190)
            }
        }
    }

    private func insightCards(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            card {
                Text("Usage trend").font(.headline).accessibilityAddTraits(.isHeader)
                metric(report.current.usage.totals.knownTokens.reportCount, report.range.label(for: report.current.interval))
                metric(report.previous.usage.totals.knownTokens.reportCount, report.range.label(for: report.previous.interval))
                let current = report.current.usage.totals.knownTokens
                let previous = report.previous.usage.totals.knownTokens
                if let current, let previous, max(current, previous) > 0 {
                    Chart {
                        BarMark(x: .value("Tokens", previous), y: .value("Period", "Previous"))
                            .foregroundStyle(palette.mutedText.opacity(0.6)).cornerRadius(4)
                        BarMark(x: .value("Tokens", current), y: .value("Period", "Selected"))
                            .foregroundStyle(palette.accent).cornerRadius(4)
                    }.frame(height: 82)
                }
                if let change = report.tokenChange {
                    Text(change == 0 ? "No change in recorded tokens." :
                        "\(abs(change).formatted(.percent.precision(.fractionLength(0...1)))) \(change > 0 ? "more" : "fewer") recorded tokens.")
                        .foregroundStyle(.secondary)
                } else if report.includesToday {
                    Text("Today’s data is partial. Compare completed days for a percentage change.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("A percentage change needs comparable token totals and a nonzero previous period.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 246), spacing: 14, alignment: .top)], spacing: 14) {
                card {
                    Text("Cache efficiency").font(.headline).accessibilityAddTraits(.isHeader)
                    let percent = report.recordedCacheShare
                    HStack(spacing: 16) {
                        ZStack {
                            Circle().stroke(palette.mutedText.opacity(0.16), lineWidth: 7)
                            if let percent {
                                Circle().trim(from: 0, to: percent)
                                    .stroke(palette.accent, style: StrokeStyle(lineWidth: 7, lineCap: .butt))
                                    .rotationEffect(.degrees(-90))
                            }
                            Text(percent.map { $0.formatted(.percent.precision(.fractionLength(0...1))) } ?? "—")
                                .font(.title3.weight(.semibold)).monospacedDigit()
                        }.frame(width: 86, height: 86)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(percent == nil ? "Share unavailable" : "of recorded input cached").font(.callout.weight(.medium))
                            Text("\(report.current.usage.totals.cachedInput.recordedRequests.formatted()) of \(report.current.usage.totals.requestCount.formatted()) responses reported cache reads")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 6).accessibilityElement(children: .combine)
                }
                card {
                    Label("Leading project", systemImage: "folder").font(.headline)
                    if let project = report.insights.topProject {
                        Text(project.name).font(.title3.weight(.semibold))
                        Text("\(project.tokens.formatted()) recorded tokens").font(.callout).monospacedDigit()
                        if let total = report.current.usage.totals.knownTokens, total > 0 {
                            let share = Double(project.tokens) / Double(total)
                            ShareMeter(fraction: share, tint: palette.tint(for: .antigravity))
                            Text(share.formatted(.percent.precision(.fractionLength(0...1))) + " of period usage")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else { Text("No attributed usage in this period.").foregroundStyle(.secondary) }
                }
            }
            card {
                Text("Highest estimated session value").font(.headline).accessibilityAddTraits(.isHeader)
                if report.insights.sessions.isEmpty {
                    Text("No session with a recorded cost estimate in this period.").foregroundStyle(.secondary)
                }
                ForEach(report.insights.sessions) { session in
                    metric(session.estimated.amount.reportMoney(session.currency), session.provider.quotaName,
                           detail: "\(session.last.formatted(date: .abbreviated, time: .shortened)) · \(session.estimated.recordedRequests.formatted()) of \(session.requests.formatted()) requests priced")
                }
            }
            quotaInsights
        }
    }

    private var quotaInsights: some View {
        card {
            Text("Quota near limit").font(.headline).accessibilityAddTraits(.isHeader)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let limits = UsageReportInsights.limits(in: quotas.snapshot, at: context.date)
                    .filter { selectedProvider == nil || $0.provider == selectedProvider }
                if limits.isEmpty {
                    Text("No current quota alert for this selection.").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(limits.indices, id: \.self) { index in
                            let limit = limits[index]
                            metric(limit.window.percentLabel + " left",
                                   limit.provider.quotaName + " · " + limit.window.title,
                                   detail: limit.window.resetsAt.map { "Resets " + $0.formatted(date: .abbreviated, time: .shortened) })
                        }
                    }
                }
            }
        }
    }

    private func metric(_ value: String, _ label: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(label).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(value).fontWeight(.medium).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).foregroundStyle(.secondary)
                    Text(value).fontWeight(.medium).monospacedDigit()
                }
            }
            .font(.callout)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dashboardSurface()
    }

    private func load(_ query: Query) async {
        guard let range = UsageReportRange(from: query.start, through: query.end, calendar: query.calendar) else {
            failedQuery = query
            return
        }
        do {
            let repository = try await SQLiteUsageRepository.open()
            let report = try await repository.usageReport(range: range, provider: query.provider, includeInsights: showsInsights)
            try Task.checkCancellation()
            loaded = (query, report)
            failedQuery = nil
        } catch {
            if !Task.isCancelled { failedQuery = query }
        }
    }

    private func save(_ report: UsageReport, as type: UTType) {
        preparingExport = true
        let json = type == .json
        Task {
            defer { preparingExport = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    if json { return try report.jsonExport() }
                    return report.csvExport()
                }.value
                export = ReportFile(data: data)
                exportType = type
                exporting = true
            } catch {
                exportIssue = true
            }
        }
    }
}

private struct ReportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { .init(regularFileWithContents: data) }
}

extension Optional where Wrapped == Int64 {
    var reportCount: String { self?.formatted() ?? "Unavailable" }
}

extension Decimal {
    func reportMoney(_ currency: String) -> String {
        formatted(.currency(code: currency).precision(.fractionLength(2...6)))
    }
}

extension Dictionary where Key == String, Value == CurrencyTotal {
    var reportAmounts: String {
        isEmpty ? "Unavailable" : sorted { $0.key < $1.key }
            .map { $0.value.amount.reportMoney($0.key) }.joined(separator: " · ")
    }
}
