import Foundation

enum ClaudeQuotaCapture {
    static func setupJSON(executable: URL? = Bundle.main.executableURL) -> String? {
        guard let executable else { return nil }
        let escaped = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        let settings = ["statusLine": ["type": "command", "command": "'\(escaped)' --capture-claude-quota"]]
        guard let bytes = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: bytes, encoding: .utf8) else { return nil }
        return text
    }

    static func decode(_ data: Data, at date: Date) throws -> ProviderQuota {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let limits = try decoder.decode(StatusLine.self, from: data).rateLimits
        let windows = [
            limits?.fiveHour?.window(.primary, minutes: 300, at: date),
            limits?.sevenDay?.window(.secondary, minutes: 10_080, at: date)
        ].compactMap { $0 }
        return ProviderQuota(id: .claudeCode, updatedAt: date, windows: windows)
    }

    private struct StatusLine: Decodable {
        let rateLimits: Limits?

        struct Limits: Decodable {
            let fiveHour: ObservedWindow?
            let sevenDay: ObservedWindow?
        }

        struct ObservedWindow: Decodable {
            let usedPercentage: Double?
            let resetsAt: Int64?

            func window(_ slot: QuotaWindow.Slot, minutes: Int, at date: Date) -> QuotaWindow? {
                guard let usedPercentage, (0...100).contains(usedPercentage), let resetsAt else { return nil }
                let reset = Date(timeIntervalSince1970: Double(resetsAt))
                let secondsUntilReset = reset.timeIntervalSince(date)
                guard secondsUntilReset > 0, secondsUntilReset <= Double(minutes * 60) + 300 else { return nil }
                return QuotaWindow(id: slot, remainingPercent: 100 - usedPercentage, durationMinutes: minutes, resetsAt: reset)
            }
        }
    }

    static func capture(from input: FileHandle, at date: Date = .now, to file: URL? = nil) throws -> ProviderQuota {
        var data = Data()
        let limit = 256 * 1024
        while let chunk = try input.read(upToCount: 16_384), !chunk.isEmpty {
            guard data.count + chunk.count <= limit else { throw CocoaError(.fileReadCorruptFile) }
            data.append(chunk)
        }
        let latest = try decode(data, at: date)
        let target = try file ?? captureFile()
        let previous = read(from: target)
        // Repaints can send the same quota again without a new provider reading.
        if let previous, previous.windows == latest.windows { return previous }
        guard !latest.windows.isEmpty || previous != nil else { return latest }

        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(latest).write(to: target, options: .atomic)
        return latest
    }

    static func read(from file: URL? = nil) -> ProviderQuota? {
        guard let target = try? (file ?? captureFile()),
              let capture = try? HistoricalJSONLFile(url: target, format: "claude-quota"),
              let data = try? capture.readBytes(limit: 16_384),
              let quota = try? JSONDecoder().decode(ProviderQuota.self, from: data),
              quota.id == .claudeCode, !quota.windows.isEmpty else { return nil }
        return quota
    }

    private static func captureFile() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: false)
            .appendingPathComponent("Tokenly/claude-quota.json")
    }
}
