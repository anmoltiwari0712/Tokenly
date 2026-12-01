import Foundation

enum AgentWakeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "Off"
    case smartAuto = "Auto when agents run"
    case timed = "Manual timer"

    var id: Self { self }
}

struct AgentPowerStatus: Equatable, Sendable {
    let hasBattery: Bool
    let isOnACPower: Bool
    let batteryPercent: Int?

    static let desktopAC = AgentPowerStatus(hasBattery: false, isOnACPower: true, batteryPercent: nil)
}

struct WakeEvaluation: Equatable, Sendable {
    let shouldHoldAssertion: Bool
    let reason: String
    let remainingManualSeconds: Int?
}

enum AgentWakePolicy {
    static func evaluate(
        mode: AgentWakeMode,
        manualUntil: Date?,
        now: Date,
        activeAgents: Set<ProviderID>,
        lastAgentActivityAt: Date?,
        idleGraceSeconds: TimeInterval,
        acPowerOnly: Bool,
        minimumBatteryPercent: Int,
        power: AgentPowerStatus
    ) -> WakeEvaluation {
        if acPowerOnly && !power.isOnACPower {
            return WakeEvaluation(
                shouldHoldAssertion: false,
                reason: "Paused on battery power (AC-only guard enabled)",
                remainingManualSeconds: nil
            )
        }

        if power.hasBattery, !power.isOnACPower,
           let level = power.batteryPercent, level < minimumBatteryPercent {
            return WakeEvaluation(
                shouldHoldAssertion: false,
                reason: "Paused below \(minimumBatteryPercent)% battery safety floor (\(level)%)",
                remainingManualSeconds: nil
            )
        }

        switch mode {
        case .off:
            return WakeEvaluation(
                shouldHoldAssertion: false,
                reason: "Keep-Awake is off",
                remainingManualSeconds: nil
            )

        case .timed:
            if let manualUntil {
                let left = manualUntil.timeIntervalSince(now)
                if left <= 0 {
                    return WakeEvaluation(
                        shouldHoldAssertion: false,
                        reason: "Timed Keep-Awake finished",
                        remainingManualSeconds: 0
                    )
                }
                return WakeEvaluation(
                    shouldHoldAssertion: true,
                    reason: "Manual timer active",
                    remainingManualSeconds: Int(left.rounded())
                )
            }
            return WakeEvaluation(
                shouldHoldAssertion: true,
                reason: "Manual Keep-Awake active indefinitely",
                remainingManualSeconds: nil
            )

        case .smartAuto:
            if !activeAgents.isEmpty {
                let names = activeAgents.map(\.quotaName).sorted().joined(separator: ", ")
                return WakeEvaluation(
                    shouldHoldAssertion: true,
                    reason: "Keeping Mac awake for \(names)",
                    remainingManualSeconds: nil
                )
            }
            if let lastAgentActivityAt,
               now.timeIntervalSince(lastAgentActivityAt) < idleGraceSeconds {
                let graceLeft = max(1, Int((idleGraceSeconds - now.timeIntervalSince(lastAgentActivityAt)).rounded()))
                return WakeEvaluation(
                    shouldHoldAssertion: true,
                    reason: "Agent idle grace (\(graceLeft)s remaining)",
                    remainingManualSeconds: nil
                )
            }
            return WakeEvaluation(
                shouldHoldAssertion: false,
                reason: "Watching for Codex, Claude Code, Antigravity, or Gemini CLI activity",
                remainingManualSeconds: nil
            )
        }
    }
}
