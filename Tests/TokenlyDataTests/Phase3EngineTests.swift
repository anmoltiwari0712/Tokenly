import Foundation
import Testing
@testable import TokenlyData

struct Phase3EngineTests {
    @Test func focusEngineDetectsExpiringSprintAndWeeklyQuotasSortedByUrgency() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let codexSprint = QuotaWindow(
            id: .primary,
            remainingPercent: 88,
            durationMinutes: 300,
            resetsAt: now.addingTimeInterval(30 * 60)
        )
        let claudeWeekly = QuotaWindow(
            id: .secondary,
            remainingPercent: 72,
            durationMinutes: 10_080,
            resetsAt: now.addingTimeInterval(24 * 3_600)
        )
        let exhaustedWindow = QuotaWindow(
            id: .named("flash"),
            remainingPercent: 0,
            durationMinutes: 300,
            resetsAt: now.addingTimeInterval(20 * 60)
        )
        let staleQuota = ProviderQuota(
            id: .antigravity,
            updatedAt: now.addingTimeInterval(-30 * 60),
            windows: [
                QuotaWindow(
                    id: .primary,
                    remainingPercent: 95,
                    durationMinutes: 300,
                    resetsAt: now.addingTimeInterval(15 * 60)
                )
            ]
        )

        let snapshot = QuotaSnapshot(providers: [
            ProviderQuota(id: .codex, updatedAt: now, windows: [codexSprint]),
            ProviderQuota(id: .claudeCode, updatedAt: now, windows: [claudeWeekly]),
            ProviderQuota(id: .geminiCLI, updatedAt: now, windows: [exhaustedWindow]),
            staleQuota,
        ])

        var disabledConfig = BuilderFocusConfig.default
        disabledConfig.isEnabled = false
        #expect(BuilderFocusEngine.evaluate(snapshot: snapshot, at: now, config: disabledConfig).isEmpty)

        var enabledConfig = BuilderFocusConfig.default
        enabledConfig.isEnabled = true
        let nudges = BuilderFocusEngine.evaluate(snapshot: snapshot, at: now, config: enabledConfig)

        #expect(nudges.count == 2)
        #expect(nudges[0].provider == .codex)
        #expect(nudges[0].kind == .sprintExpiring)
        #expect(nudges[1].provider == .claudeCode)
        #expect(nudges[1].kind == .weeklyExpiring)
        #expect(nudges[0].urgencyScore >= nudges[1].urgencyScore)
    }

    @Test func focusConfigQuietHoursHandlesOvernightWrapAround() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(secondsFromGMT: 0))

        func date(hour: Int) throws -> Date {
            try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: 30)))
        }

        var overnight = BuilderFocusConfig.default
        overnight.quietHoursStartHour = 23
        overnight.quietHoursEndHour = 7

        #expect(overnight.isWithinQuietHours(at: try date(hour: 23), calendar: utc))
        #expect(overnight.isWithinQuietHours(at: try date(hour: 2), calendar: utc))
        #expect(!overnight.isWithinQuietHours(at: try date(hour: 7), calendar: utc))
        #expect(!overnight.isWithinQuietHours(at: try date(hour: 14), calendar: utc))

        var daytime = BuilderFocusConfig.default
        daytime.quietHoursStartHour = 9
        daytime.quietHoursEndHour = 17
        #expect(daytime.isWithinQuietHours(at: try date(hour: 12), calendar: utc))
        #expect(!daytime.isWithinQuietHours(at: try date(hour: 20), calendar: utc))
    }

    @Test func wakePolicyRespectsBatterySafetyFloorACGuardAndGraceWindow() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        let acGuardPaused = AgentWakePolicy.evaluate(
            mode: .smartAuto,
            manualUntil: nil,
            now: now,
            activeAgents: [.codex],
            lastAgentActivityAt: now,
            idleGraceSeconds: 180,
            acPowerOnly: true,
            minimumBatteryPercent: 20,
            power: AgentPowerStatus(hasBattery: true, isOnACPower: false, batteryPercent: 85)
        )
        #expect(!acGuardPaused.shouldHoldAssertion)

        let lowBatteryPaused = AgentWakePolicy.evaluate(
            mode: .timed,
            manualUntil: now.addingTimeInterval(1_800),
            now: now,
            activeAgents: [],
            lastAgentActivityAt: nil,
            idleGraceSeconds: 180,
            acPowerOnly: false,
            minimumBatteryPercent: 20,
            power: AgentPowerStatus(hasBattery: true, isOnACPower: false, batteryPercent: 15)
        )
        #expect(!lowBatteryPaused.shouldHoldAssertion)

        let smartActive = AgentWakePolicy.evaluate(
            mode: .smartAuto,
            manualUntil: nil,
            now: now,
            activeAgents: [.claudeCode],
            lastAgentActivityAt: now,
            idleGraceSeconds: 180,
            acPowerOnly: false,
            minimumBatteryPercent: 20,
            power: AgentPowerStatus(hasBattery: true, isOnACPower: false, batteryPercent: 55)
        )
        #expect(smartActive.shouldHoldAssertion)

        let graceHold = AgentWakePolicy.evaluate(
            mode: .smartAuto,
            manualUntil: nil,
            now: now,
            activeAgents: [],
            lastAgentActivityAt: now.addingTimeInterval(-90),
            idleGraceSeconds: 180,
            acPowerOnly: true,
            minimumBatteryPercent: 20,
            power: .desktopAC
        )
        #expect(graceHold.shouldHoldAssertion)

        let graceExpired = AgentWakePolicy.evaluate(
            mode: .smartAuto,
            manualUntil: nil,
            now: now,
            activeAgents: [],
            lastAgentActivityAt: now.addingTimeInterval(-240),
            idleGraceSeconds: 180,
            acPowerOnly: true,
            minimumBatteryPercent: 20,
            power: .desktopAC
        )
        #expect(!graceExpired.shouldHoldAssertion)

        let timedActive = AgentWakePolicy.evaluate(
            mode: .timed,
            manualUntil: now.addingTimeInterval(600),
            now: now,
            activeAgents: [],
            lastAgentActivityAt: nil,
            idleGraceSeconds: 180,
            acPowerOnly: true,
            minimumBatteryPercent: 20,
            power: .desktopAC
        )
        #expect(timedActive.shouldHoldAssertion)
        #expect((timedActive.remainingManualSeconds ?? 0) >= 599)

        let timedExpired = AgentWakePolicy.evaluate(
            mode: .timed,
            manualUntil: now.addingTimeInterval(-5),
            now: now,
            activeAgents: [],
            lastAgentActivityAt: nil,
            idleGraceSeconds: 180,
            acPowerOnly: true,
            minimumBatteryPercent: 20,
            power: .desktopAC
        )
        #expect(!timedExpired.shouldHoldAssertion)
    }
}
