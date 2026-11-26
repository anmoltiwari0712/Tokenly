import Foundation
import Testing
@testable import TokenlyData

struct CodexQuotaTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func accountBucketKeepsBothIndependentWindows() throws {
        let snapshot = try decode(#"""
        {
          "result": {
            "rateLimits": {"limitId": "codex_other", "primary": {"usedPercent": 99}},
            "rateLimitsByLimitId": {
              "codex": {
                "limitId": "codex",
                "primary": {"usedPercent": 23, "windowDurationMins": 300, "resetsAt": 1800000120},
                "secondary": {"usedPercent": 82, "windowDurationMins": 10080, "resetsAt": 1800000300}
              },
              "codex_other": {"primary": {"usedPercent": 90}}
            },
            "accountId": "fixture-account"
          }
        }
        """#)
        let quota = try #require(snapshot.quota(for: .codex))
        #expect(quota.windows.map(\.remainingPercent) == [77, 18])
        #expect(quota.windows.map(\.title) == ["5-hour window", "Weekly window"])
        #expect(quota.tightestWindow?.id == .secondary)
        #expect(quota.windows.first?.resetsAt == now.addingTimeInterval(120))
        #expect(snapshot.quota(for: .claudeCode) == nil)
    }

    @Test
    func missingAndInvalidQuotaStayUnavailable() throws {
        let snapshot = try decode(#"""
        {"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":-1},"secondary":{"usedPercent":102}}}}
        """#)
        let windows = try #require(snapshot.quota(for: .codex)?.windows)
        #expect(windows.count == 1)
        #expect(windows.first?.id == .secondary)
        #expect(windows.first?.remainingPercent == 0)
        #expect(windows.first?.resetsAt == nil)
        #expect(windows.first?.durationMinutes == nil)

        let other = try decode(#"""
        {"result":{"rateLimits":{"limitId":"codex_other","primary":{"usedPercent":10}}}}
        """#)
        #expect(other.quota(for: .codex)?.windows.isEmpty == true)
        #expect(throws: (any Error).self) { try decode(#"{"id":1,"error":{"code":-32603}}"#) }
    }

    @Test
    func resetAndExpirySuppressPreviousPercentages() throws {
        let snapshot = try decode(#"""
        {"result":{"rateLimits":{
            "primary":{"usedPercent":25,"resetsAt":1800000120},
            "secondary":{"usedPercent":10,"resetsAt":1800001800}
        }}}
        """#)
        let quota = try #require(snapshot.quota(for: .codex))
        let windows = quota.windows
        let primary = try #require(windows.first)
        let secondary = try #require(windows.last)
        let reset = now.addingTimeInterval(120)
        let stale = quota.staleAt
        #expect(snapshot.transitions(after: now) == [reset, stale])
        #expect(quota.remaining(for: primary, at: reset.addingTimeInterval(-1)) == 75)
        #expect(quota.remaining(for: primary, at: reset) == nil)
        #expect(quota.status(for: primary, at: reset) == .awaitingRefresh)
        #expect(quota.remaining(for: secondary, at: reset) == 90)
        #expect(quota.remaining(for: secondary, at: stale) == nil)
        #expect(quota.status(for: secondary, at: stale) == .stale)
        #expect(snapshot.upcomingResets(after: stale).isEmpty)
    }

    @Test
    func alertsFollowObservedThresholdCrossingsInTheSameWindow() {
        let healthy = observation(percent: 21, at: 0)
        let approaching = observation(percent: 20, at: 60)
        let unchanged = observation(percent: 18, at: 120)
        let exhausted = observation(percent: 0, at: 180)
        #expect(approaching.alerts(since: .unavailable).isEmpty)
        #expect(approaching.alerts(since: healthy).map(\.status) == [.nearLimit])
        #expect(unchanged.alerts(since: approaching).isEmpty)
        #expect(exhausted.alerts(since: unchanged).map(\.status) == [.exhausted])
        #expect(observation(percent: 0, at: 240).alerts(since: exhausted).isEmpty)
        #expect(observation(percent: 0, at: 240, reset: 3_600).alerts(since: approaching).isEmpty)
        #expect(observation(percent: 0, at: 960).alerts(since: healthy).isEmpty)
    }

    @Test
    func configuredWarningAppliesToStatusAndCrossings() throws {
        let older = observation(percent: 35, at: 0)
        var quota = try #require(observation(percent: 29, at: 60).providers.first)
        quota.warningPercent = 30
        let current = QuotaSnapshot(providers: [quota])
        #expect(quota.status(for: quota.tightestWindow, at: quota.updatedAt) == .nearLimit)
        #expect(current.alerts(since: older).count == 1)
        #expect(current.alerts(since: observation(percent: 29, at: 0)).isEmpty)
        #expect(UsageReportInsights.limits(in: current, at: quota.updatedAt).count == 1)
    }

    @Test
    func widgetSnapshotRoundTripsWithoutSyntheticUsage() throws {
        let quota = observation(percent: 42, at: 0)
        let snapshot = WidgetSnapshot(version: WidgetSnapshot.currentVersion, isDemo: false, quotas: quota, usage: nil)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try WidgetSnapshotStore.write(snapshot, to: file)
        #expect(WidgetSnapshotStore.load(from: file) == snapshot)
        #expect(WidgetSnapshotStore.load(from: file)?.usage == nil)

        try Data(#"""
        {"version":1,"isDemo":true,"updatedAt":1,"quotas":[],"usage":{}}
        """#.utf8).write(to: file)
        #expect(WidgetSnapshotStore.load(from: file) == nil)
    }

    private func decode(_ json: String) throws -> QuotaSnapshot {
        try CodexQuotaClient.decodeSnapshot(from: Data(json.utf8), at: now)
    }

    private func observation(percent: Double, at seconds: TimeInterval, reset: TimeInterval = 1_800) -> QuotaSnapshot {
        let window = QuotaWindow(id: .primary, remainingPercent: percent, durationMinutes: 300,
                                 resetsAt: now.addingTimeInterval(reset))
        return QuotaSnapshot(providers: [ProviderQuota(id: .codex, updatedAt: now.addingTimeInterval(seconds), windows: [window])])
    }
}
