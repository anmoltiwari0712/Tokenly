import Darwin
import Foundation

struct AntigravityQuotaClient: Sendable {
    enum Failure: Error {
        case executableUnavailable, unsupportedVersion, timeout, unreadableReply
    }

    func fetch() async throws -> ProviderQuota {
        try Self.decode(try await command("/quota"), at: .now)
    }

    func fetchCredits() async throws -> Int64? {
        try Self.decodeCredits(try await command("/credits"))
    }

    static func decodeCredits(_ data: Data) throws -> Int64? {
        struct Reply: Decodable {
            struct Command: Decodable {
                struct Balance: Decodable { let remainingCredits: Int64? }
                let name: String
                let data: Balance
            }
            let status: String
            let numTurns: Int
            let command: Command
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let reply = try decoder.decode(Reply.self, from: data)
        guard reply.status == "SUCCESS", reply.numTurns == 0, reply.command.name == "credits" else {
            throw Failure.unreadableReply
        }
        return reply.command.data.remainingCredits.flatMap { $0 >= 0 ? $0 : nil }
    }

    private func command(_ command: String) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let home = FileManager.default.homeDirectoryForCurrentUser
            guard let executable = Self.findExecutable("agy") else { throw Failure.executableUnavailable }
            let observedVersion = try Self.execute(executable, ["--version"], directory: home, timeout: 5)
            guard let version = String(data: observedVersion, encoding: .utf8), Self.supportsQuota(version) else {
                throw Failure.unsupportedVersion
            }
            // Built-in slash commands return locally without starting an agent turn.
            return try Self.execute(executable, ["-p", command, "--output-format", "json"], directory: home, timeout: 30)
        }.value
    }

    static func findExecutable(_ name: String) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
            .filter { $0.hasPrefix("/") } + [home.appendingPathComponent(".local/bin").path,
                home.appendingPathComponent("google-cloud-sdk/bin").path,
                "/opt/homebrew/bin", "/usr/local/bin", "/opt/homebrew/Caskroom/gcloud-cli/latest/google-cloud-sdk/bin"]
        return directories.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func supportsQuota(_ version: String) -> Bool {
        let components = version.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard components.count == 3, components[0] == "1",
              let minor = Int(components[1]), let patch = Int(components[2]) else { return false }
        return minor > 1 || (minor == 1 && patch >= 11)
    }

    private struct Reply: Decodable {
        let status: String
        let numTurns: Int
        let command: Command

        struct Command: Decodable {
            let name: String
            let data: Groups
        }

        struct Groups: Decodable {
            let groups: [Group]
        }

        struct Group: Decodable {
            let name: String
            let buckets: [Bucket]
        }

        struct Bucket: Decodable {
            let id: String
            let name: String
            let window: String
            let remainingFraction: Double?
            let resetTime: String?
            let disabled: Bool?
        }
    }

    static func decode(_ data: Data, at date: Date) throws -> ProviderQuota {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let reply = try decoder.decode(Reply.self, from: data)
        guard reply.status == "SUCCESS", reply.numTurns == 0, ["usage", "quota"].contains(reply.command.name) else {
            throw Failure.unreadableReply
        }

        var identifiers = Set<QuotaWindow.Slot>()
        let windows: [QuotaWindow] = try reply.command.data.groups.flatMap { group in
            try group.buckets.compactMap { bucket in
                guard bucket.disabled != true, let fraction = bucket.remainingFraction,
                      (0...1).contains(fraction), !bucket.id.isEmpty else { return nil }
                let id = QuotaWindow.Slot.named(bucket.id)
                guard identifiers.insert(id).inserted else { throw Failure.unreadableReply }
                let timing: Int?
                switch bucket.window {
                case "weekly": timing = 10_080
                case "5h": timing = 300
                default: timing = nil
                }
                let parsedReset = bucket.resetTime.flatMap(HistoricalJSONLImport.timestamp)
                // A full bucket can still report the previous reset. It has no upcoming reset to show.
                let reset = fraction == 1 ? parsedReset.flatMap { $0 > date ? $0 : nil } : parsedReset
                return QuotaWindow(id: id, remainingPercent: fraction * 100,
                                   durationMinutes: timing, resetsAt: reset, scope: group.name,
                                   reportedWindow: timing == nil ? bucket.name : nil)
            }
        }
        return ProviderQuota(id: .antigravity, updatedAt: date, windows: windows)
    }

    static func execute(_ executable: URL, _ arguments: [String], directory: URL,
                                timeout: Int, environment: [String: String]? = nil) throws -> Data {
        let process = Process()
        let output = Pipe()
        let reader = output.fileHandleForReading
        let terminated = DispatchSemaphore(value: 0)
        let deadline = DispatchTime.now() + .seconds(timeout)

        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment ?? ProcessInfo.processInfo.environment.merging(["CLOUDSDK_CORE_DISABLE_PROMPTS": "1"]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in terminated.signal() }

        try process.run()
        defer {
            try? reader.close()
            if process.isRunning { process.terminate() }
        }

        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 16_384)
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline.uptimeNanoseconds else { throw Failure.timeout }
            let milliseconds = Int32((deadline.uptimeNanoseconds - now + 999_999) / 1_000_000)
            var descriptor = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, milliseconds)
            if ready < 0 && errno == EINTR { continue }
            if ready == 0 { throw Failure.timeout }
            guard ready > 0 else { throw Failure.unreadableReply }
            let count = bytes.withUnsafeMutableBytes { Darwin.read(reader.fileDescriptor, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            if count == 0 { break }
            guard count > 0, data.count + count <= 1_048_576 else { throw Failure.unreadableReply }
            data.append(contentsOf: bytes.prefix(count))
        }
        guard terminated.wait(timeout: deadline) == .success else { throw Failure.timeout }
        guard process.terminationStatus == 0 else { throw Failure.unreadableReply }
        return data
    }
}
