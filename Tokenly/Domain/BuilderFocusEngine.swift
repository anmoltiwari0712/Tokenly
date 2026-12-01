import Foundation

struct BuilderFocusConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var weeklyThresholdHours: Int
    var weeklyMinRemainingPercent: Double
    var sprintThresholdMinutes: Int
    var sprintMinRemainingPercent: Double
    var quietHoursStartHour: Int?
    var quietHoursEndHour: Int?

    static let `default` = BuilderFocusConfig(
        isEnabled: false,
        weeklyThresholdHours: 48,
        weeklyMinRemainingPercent: 50,
        sprintThresholdMinutes: 90,
        sprintMinRemainingPercent: 60,
        quietHoursStartHour: nil,
        quietHoursEndHour: nil
    )

    func isWithinQuietHours(at date: Date, calendar: Calendar = .current) -> Bool {
        guard let start = quietHoursStartHour, let end = quietHoursEndHour,
              (0...23).contains(start), (0...23).contains(end), start != end else {
            return false
        }
        let hour = calendar.component(.hour, from: date)
        if start < end {
            return hour >= start && hour < end
        }
        // Handles overnight windows such as 23:00 -> 07:00.
        return hour >= start || hour < end
    }
}

struct FocusNudge: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case sprintExpiring = "5-hour window"
        case weeklyExpiring = "Weekly limit"
    }

    let id: String
    let provider: ProviderID
    let windowTitle: String
    let remainingPercent: Double
    let resetsAt: Date
    let remainingSeconds: TimeInterval
    let kind: Kind
    let urgencyScore: Double
    let headline: String
    let detail: String
}

enum BuilderFocusEngine {
    static func evaluate(snapshot: QuotaSnapshot, at date: Date, config: BuilderFocusConfig) -> [FocusNudge] {
        guard config.isEnabled else { return [] }

        var nudges: [FocusNudge] = []
        for quota in snapshot.providers {
            for window in quota.windows {
                guard let remaining = quota.remaining(for: window, at: date),
                      remaining > 0,
                      let resetsAt = window.resetsAt,
                      resetsAt > date else {
                    continue
                }
                let secondsLeft = resetsAt.timeIntervalSince(date)
                let isShortWindow = (window.durationMinutes.map { $0 <= 480 }) ?? (secondsLeft <= 21_600)

                if isShortWindow {
                    let thresholdSeconds = TimeInterval(max(15, config.sprintThresholdMinutes) * 60)
                    guard secondsLeft <= thresholdSeconds,
                          remaining >= config.sprintMinRemainingPercent else { continue }
                    let timeRatio = max(0.05, 1.0 - (secondsLeft / thresholdSeconds))
                    let score = (remaining / 100.0) * 60.0 + timeRatio * 40.0
                    let minsLeft = max(1, Int((secondsLeft / 60.0).rounded()))
                    let resetStamp = Int64(resetsAt.timeIntervalSince1970)
                    nudges.append(FocusNudge(
                        id: "\(quota.id.rawValue)|\(windowIdKey(window.id))|\(resetStamp)",
                        provider: quota.id,
                        windowTitle: window.title,
                        remainingPercent: remaining,
                        resetsAt: resetsAt,
                        remainingSeconds: secondsLeft,
                        kind: .sprintExpiring,
                        urgencyScore: score,
                        headline: "\(quota.id.quotaName) · \(window.percentLabel) unused sprint capacity",
                        detail: "\(window.title) resets in \(minsLeft)m — time to build before it expires."
                    ))
                } else {
                    let thresholdSeconds = TimeInterval(max(1, config.weeklyThresholdHours) * 3_600)
                    guard secondsLeft <= thresholdSeconds,
                          remaining >= config.weeklyMinRemainingPercent else { continue }
                    let timeRatio = max(0.05, 1.0 - (secondsLeft / thresholdSeconds))
                    let score = (remaining / 100.0) * 55.0 + timeRatio * 35.0
                    let hoursLeft = max(1, Int((secondsLeft / 3_600.0).rounded()))
                    let timeLabel = hoursLeft >= 24
                        ? "\(hoursLeft / 24)d \(hoursLeft % 24)h"
                        : "\(hoursLeft)h"
                    let resetStamp = Int64(resetsAt.timeIntervalSince1970)
                    nudges.append(FocusNudge(
                        id: "\(quota.id.rawValue)|\(windowIdKey(window.id))|\(resetStamp)",
                        provider: quota.id,
                        windowTitle: window.title,
                        remainingPercent: remaining,
                        resetsAt: resetsAt,
                        remainingSeconds: secondsLeft,
                        kind: .weeklyExpiring,
                        urgencyScore: score,
                        headline: "\(quota.id.quotaName) · \(window.percentLabel) weekly limit unused",
                        detail: "\(window.title) resets in \(timeLabel) — use it before your quota resets."
                    ))
                }
            }
        }
        return nudges.sorted {
            if $0.urgencyScore != $1.urgencyScore { return $0.urgencyScore > $1.urgencyScore }
            return $0.resetsAt < $1.resetsAt
        }
    }

    private static func windowIdKey(_ slot: QuotaWindow.Slot) -> String {
        switch slot {
        case .primary: "primary"
        case .secondary: "secondary"
        case .named(let name): name
        }
    }
}
