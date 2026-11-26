import SwiftUI
import UniformTypeIdentifiers

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct TokenlyTopBarView: View {
    let page: SidebarPage
    @Binding var appearance: WorkspaceAppearance
    let colorScheme: ColorScheme
    let quotaMonitor: QuotaMonitor
    let usage: UsageOverviewModel
    let overviewRange: OverviewRange
    var onOpenQuotas: (() -> Void)? = nil

    @State private var showHUDPreview = false
    @State private var isExporting = false
    @State private var exportDocument: CSVDocument? = nil
    @State private var exportError = false

    private var isDark: Bool {
        switch appearance {
        case .dark: true
        case .light: false
        case .system: colorScheme == .dark
        }
    }

    var body: some View {
        let palette = TokenlyPalette(colorScheme: colorScheme, referenceDashboard: true)

        HStack(spacing: 12) {
            // Breadcrumbs
            HStack(spacing: 6) {
                Text(page.group)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.mutedText)
                Text("/")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.mutedText.opacity(0.4))
                Text(page.breadcrumbTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
            }

            Spacer(minLength: 8)

            // Right Action Buttons
            HStack(spacing: 8) {
                // Menu Bar HUD preview button
                Button {
                    showHUDPreview.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.topthird.inset.filled")
                            .font(.system(size: 11.5))
                        Text("Menu Bar HUD")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(showHUDPreview ? palette.accent : palette.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(showHUDPreview ? palette.accent.opacity(0.12) : palette.secondarySurface)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(showHUDPreview ? palette.accent.opacity(0.4) : palette.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showHUDPreview, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        QuotaPanel(monitor: quotaMonitor, dashboard: false, selectedAgent: .constant(nil))
                            .padding(14)
                    }
                    .frame(width: 320)
                    .background(palette.background)
                }

                // Dark / Light Theme Toggle
                Button {
                    appearance = isDark ? .light : .dark
                } label: {
                    Image(systemName: isDark ? "sun.max" : "moon")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .frame(width: 28, height: 28)
                        .background(palette.secondarySurface)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(palette.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(isDark ? "Switch to light mode" : "Switch to dark mode")

                // Export CSV Button
                Button {
                    exportCSV()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Export CSV")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(isDark ? Color(red: 0x11/255.0, green: 0x14/255.0, blue: 0x18/255.0) : Color.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(isDark ? Color(red: 0xF1/255.0, green: 0xF3/255.0, blue: 0xF6/255.0) : Color(red: 0x11/255.0, green: 0x14/255.0, blue: 0x18/255.0))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Export recorded usage as CSV")
            }
        }
        .padding(.horizontal, 24)
        .frame(height: 44)
        .background(palette.secondarySurface)
        .overlay(alignment: .bottom) {
            Divider()
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .commaSeparatedText,
            defaultFilename: "Tokenly-\(page.breadcrumbTitle.replacingOccurrences(of: " ", with: "-")).csv"
        ) { _ in }
        .alert("Couldn’t export usage report", isPresented: $exportError) {
            Button("OK", role: .cancel) { }
        }
    }

    private func exportCSV() {
        Task {
            do {
                let calendar = Calendar.current
                let today = calendar.startOfDay(for: .now)
                let days = overviewRange == .allTime ? 365 : overviewRange.dayCount
                let start = calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today
                guard let reportRange = UsageReportRange(from: start, through: today, calendar: calendar) else { return }
                let store = try await SQLiteUsageRepository.open()
                let report = try await store.usageReport(range: reportRange, provider: usage.source.providerID)
                let data = report.csvExport()
                await MainActor.run {
                    exportDocument = CSVDocument(data: data)
                    isExporting = true
                }
            } catch {
                await MainActor.run {
                    exportError = true
                }
            }
        }
    }
}
