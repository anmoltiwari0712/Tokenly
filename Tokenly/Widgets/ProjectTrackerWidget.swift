import AppIntents
import Charts
import SwiftUI
import WidgetKit

struct ProjectTrackerWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: TokenlyWidgetKind.project.rawValue, intent: ProjectTrackerIntent.self,
                               provider: ProjectTrackerTimeline()) { entry in
            ProjectTrackerView(entry: entry)
        }
        .configurationDisplayName("Project Tracker")
        .description("Track one project’s recorded tokens and activity over the past seven days.")
        .supportedFamilies([.systemMedium])
    }
}

struct WidgetProjectChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Project"
    static let defaultQuery = ProjectChoicesQuery()

    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProjectChoicesQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [WidgetProjectChoice] {
        guard let projects = Self.snapshot()?.projects else { return [] }
        return identifiers.compactMap { id in
            projects.project(for: id).map { WidgetProjectChoice(id: id, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [WidgetProjectChoice] {
        Self.snapshot()?.projects?.items.map { WidgetProjectChoice(id: $0.id, name: $0.name) } ?? []
    }

    static func snapshot() -> WidgetSnapshot? { WidgetSnapshotStore.sharedFile().flatMap(WidgetSnapshotStore.load) }
}

struct ProjectTrackerIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a project"
    static let description = IntentDescription("Show recorded usage for a selected workspace.")

    @Parameter(title: "Project")
    var project: WidgetProjectChoice?
}

struct ProjectTrackerEntry: TimelineEntry {
    let date: Date
    let selectedID: UUID?
    let project: WidgetProject?
    let isDemo: Bool
}

struct ProjectTrackerTimeline: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ProjectTrackerEntry { Self.preview(at: .now) }

    func snapshot(for configuration: ProjectTrackerIntent, in context: Context) async -> ProjectTrackerEntry {
        if context.isPreview { return Self.preview(at: .now) }
        return Self.entry(for: configuration, snapshot: ProjectChoicesQuery.snapshot()?.projects, at: .now)
    }

    func timeline(for configuration: ProjectTrackerIntent, in context: Context) async -> Timeline<ProjectTrackerEntry> {
        let snapshot = ProjectChoicesQuery.snapshot()?.projects
        let now = Date.now
        let entry = Self.entry(for: configuration, snapshot: snapshot, at: now)
        if let expiry = snapshot?.validUntil, expiry > now {
            let expired = Self.entry(for: configuration, snapshot: snapshot, at: expiry)
            return Timeline(entries: [entry, expired], policy: .after(expiry))
        }
        return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60)))
    }

    static func entry(for configuration: ProjectTrackerIntent, snapshot: WidgetProjects?, at date: Date) -> ProjectTrackerEntry {
        let id = configuration.project?.id
        let current = snapshot.flatMap { $0.validUntil > date && $0.timeZone == Calendar.current.timeZone ? $0 : nil }
        return ProjectTrackerEntry(date: date, selectedID: id, project: id.flatMap { current?.project(for: $0) }, isDemo: false)
    }

    private static func preview(at date: Date) -> ProjectTrackerEntry {
        let id = UUID()
        let calendar = Calendar.current
        let counts: [Int64] = [100_000, 73_000, 168_000, 55_000, 122_000, 46_000, 131_000]
        let days = counts.enumerated().compactMap { index, count in
            calendar.date(byAdding: .day, value: index - 6, to: calendar.startOfDay(for: date))
                .map { WidgetProjectDay(date: $0, tokens: count) }
        }
        let project = WidgetProject(id: id, name: "Tokenly", days: days, tokens: counts.reduce(0, +), requestCount: 24,
                                    incomplete: false, estimatedValue: [WidgetProjectValue(currencyCode: "USD", amount: 2, requestCount: 24)])
        return ProjectTrackerEntry(date: date, selectedID: id, project: project, isDemo: true)
    }
}

private struct ProjectTrackerView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: ProjectTrackerEntry

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(entry.project?.name ?? "Project tracker", systemImage: "folder")
                    .font(.headline).lineLimit(1)
                Spacer()
                Text(entry.isDemo ? "Demo · 7 days" : "7 days")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let project = entry.project {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(project.tokens?.formatted(.number.notation(.compactName)) ?? "Unavailable")
                        .font(.title2.weight(.semibold)).monospacedDigit()
                        .accessibilityLabel(project.tokens?.formatted() ?? "Unavailable")
                    Text(project.incomplete ? "recorded tokens · partial" : "recorded tokens")
                        .font(.caption2).foregroundStyle(.secondary)
                }.accessibilityElement(children: .combine)
                Chart(project.days, id: \.date) { day in
                    if let tokens = day.tokens {
                        BarMark(x: .value("Day", day.date, unit: .day), y: .value("Recorded tokens", tokens))
                            .foregroundStyle(palette.accent)
                            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
                            .accessibilityValue("\(tokens.formatted()) recorded tokens")
                    } else {
                        PointMark(x: .value("Day", day.date, unit: .day), y: .value("Recorded tokens", 0))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
                            .accessibilityValue("Token count unavailable")
                    }
                }
                .chartXAxis { AxisMarks(values: project.days.map(\.date)) { AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .chartYAxis(.hidden)
                if project.estimatedValue.isEmpty {
                    Text("Est. API-equivalent value unavailable")
                        .font(.caption2).foregroundStyle(.secondary)
                } else {
                    let estimates = project.estimatedValue.map {
                        let value = $0.amount.formatted(.currency(code: $0.currencyCode))
                        return $0.requestCount < project.requestCount ? "\(value) (partial)" : value
                    }
                    Text("Est. API-equivalent value \(estimates.joined(separator: ", "))")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                Spacer()
                Text(entry.selectedID == nil ? "Choose a project in Edit Widget." : "Open Tokenly to update project usage.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { palette.background }
        .widgetURL(TokenlyWidgetLink.project(entry.isDemo ? nil : entry.selectedID).url)
    }
}
