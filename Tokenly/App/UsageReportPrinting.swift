import AppKit

@MainActor
enum UsageReportPrinting {
    static func printReport(_ report: UsageReport) {
        operation(for: report).run()
    }

    static func operation(for report: UsageReport) -> NSPrintOperation {
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo(dictionary: [:])
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let width = max(100, info.paperSize.width - info.leftMargin - info.rightMargin)
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.isEditable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        view.textContainer?.heightTracksTextView = false
        view.textStorage?.setAttributedString(document(for: report))
        if let manager = view.layoutManager, let container = view.textContainer {
            manager.ensureLayout(for: container)
            view.setFrameSize(NSSize(width: width, height: ceil(manager.usedRect(for: container).height) + 4))
        }
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.jobTitle = "Tokenly Usage Report"
        return operation
    }

    private static func document(for report: UsageReport) -> NSAttributedString {
        let document = NSMutableAttributedString()
        func line(_ text: String, size: CGFloat = 10, weight: NSFont.Weight = .regular) {
            document.append(NSAttributedString(string: text + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: NSColor.black
            ]))
        }
        line("Tokenly Usage Report", size: 22, weight: .bold)
        line(report.provider?.quotaName ?? "All providers")
        line("Time zone  \(report.range.calendar.timeZone.identifier)")
        line("Generated  \(report.observedAt.formatted(date: .abbreviated, time: .shortened))")
        if report.includesToday { line("The selected period includes a partial day.") }

        for (name, period) in [("Selected period", report.current), ("Previous period", report.previous)] {
            let totals = period.usage.totals
            line("")
            line(name + "  ·  " + report.range.label(for: period.interval), size: 14, weight: .semibold)
            line("Recorded tokens  \(totals.knownTokens.reportCount)   •   Requests  \(totals.requestCount.formatted())")
            line("Input  \(totals.knownInputTokens.reportCount)   •   Output  \(totals.output.value.reportCount)   •   Cached input  \(totals.cachedInput.value.reportCount)")
            line("Estimated API value  \(totals.estimatedCosts.reportAmounts)")
            line("Recorded request charges  \(totals.actualCosts.reportAmounts)")
            if period.usage.incompleteRequests > 0 {
                line("Requests with incomplete token counts  \(period.usage.incompleteRequests.formatted())")
            }
            if !period.providers.isEmpty { line("By provider", weight: .semibold) }
            for provider in period.sortedProviders {
                if let usage = period.providers[provider] {
                    line("\(provider.quotaName)   \(usage.totals.knownTokens.reportCount) tokens   •   \(usage.totals.requestCount.formatted()) requests")
                }
            }
            if !period.days.isEmpty { line("By day", weight: .semibold) }
            for day in period.days.keys.sorted() {
                if let usage = period.days[day] {
                    let next = report.range.calendar.date(byAdding: .day, value: 1, to: day) ?? day
                    let label = report.range.label(for: DateInterval(start: day, end: next))
                    line("\(label)   \(usage.totals.knownTokens.reportCount) tokens   •   \(usage.totals.requestCount.formatted()) requests")
                }
            }
        }
        return document
    }
}
