import Darwin
import Foundation

struct CodexQuotaClient: Sendable {
    func fetch() async throws -> QuotaSnapshot {
        // Process and pipe I/O belong off the main actor.
        try await Task.detached(priority: .utility) {
            try Self.decodeSnapshot(from: Self.read(message: #"{"method":"account/rateLimits/read","id":1}"#), at: .now)
        }.value
    }

    func fetchPlan() async throws -> String? {
        try await Task.detached(priority: .utility) {
            let data = try Self.read(message: #"{"method":"account/read","id":1,"params":{"refreshToken":false}}"#)
            guard let result = try JSONDecoder().decode(Reply<AccountResult>.self, from: data).result else {
                throw Failure.unsupportedReply
            }
            guard let account = result.account else { return nil }
            if account.type == "apiKey" { return "API key sign-in" }
            guard account.type == "chatgpt", let plan = account.planType,
                  plan.range(of: #"^[a-zA-Z0-9_-]{1,32}$"#, options: .regularExpression) != nil else { return nil }
            return "ChatGPT " + plan.replacingOccurrences(of: "_", with: " ").capitalized
        }.value
    }

    private struct AccountResult: Decodable {
        struct Account: Decodable {
            let type: String
            let planType: String?
        }
        let account: Account?
    }

    private enum Failure: Error {
        case executableUnavailable, communication, timeout, unsupportedReply
    }

    private struct Envelope: Decodable {
        let id: Int?
    }

    private struct Reply<Result: Decodable>: Decodable {
        let result: Result?
    }

    private struct Acknowledgement: Decodable {}

    private struct Limits: Decodable {
        let rateLimits: Bucket
        // Decode only the Codex bucket. Other buckets have independent allowances.
        let rateLimitsByLimitId: CodexBucket?

        struct CodexBucket: Decodable {
            let codex: Bucket?
        }

        struct Bucket: Decodable {
            let limitId: String?
            let primary: Window?
            let secondary: Window?
        }

        struct Window: Decodable {
            let usedPercent: Int?
            let windowDurationMins: Int?
            let resetsAt: Int64?

            func normalized(as slot: QuotaWindow.Slot) -> QuotaWindow? {
                guard let usedPercent, usedPercent >= 0 else { return nil }
                // Plans can exceed the included allowance. Available quota bottoms out at zero.
                return QuotaWindow(
                    id: slot,
                    remainingPercent: Double(100 - min(usedPercent, 100)),
                    durationMinutes: windowDurationMins.flatMap { $0 > 0 ? $0 : nil },
                    resetsAt: resetsAt.flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0)) : nil }
                )
            }
        }
    }

    static func decodeSnapshot(from data: Data, at date: Date) throws -> QuotaSnapshot {
        guard let result = try JSONDecoder().decode(Reply<Limits>.self, from: data).result else {
            throw Failure.unsupportedReply
        }
        let bucket = result.rateLimitsByLimitId?.codex ?? result.rateLimits
        let windows = bucket.limitId == nil || bucket.limitId == "codex"
            ? [bucket.primary?.normalized(as: .primary), bucket.secondary?.normalized(as: .secondary)].compactMap { $0 }
            : []
        return QuotaSnapshot(providers: [ProviderQuota(id: .codex, updatedAt: date, windows: windows)])
    }

    private static func read(message: String) throws -> Data {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let writer = input.fileHandleForWriting
        let reader = output.fileHandleForReading
        let environment = ProcessInfo.processInfo.environment
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
            + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let desktopExecutable = "ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        let candidates = path.map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("codex") } + [
            home.appendingPathComponent(".local/bin/codex"),
            home.appendingPathComponent(".cargo/bin/codex"),
            URL(fileURLWithPath: "/Applications").appendingPathComponent(desktopExecutable),
            home.appendingPathComponent("Applications").appendingPathComponent(desktopExecutable)
        ]
        guard let executable = candidates.first(where: { files.isExecutableFile(atPath: $0.path) }) else {
            throw Failure.executableUnavailable
        }

        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://", "-c", "analytics.enabled=false"]
        process.currentDirectoryURL = home
        process.environment = environment.merging(["PATH": path.joined(separator: ":")]) { _, path in path }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw Failure.communication }

        try process.run()
        defer {
            try? writer.close()
            try? reader.close()
            if process.isRunning { process.terminate() }
        }

        var readerState = ResponseReader(fileDescriptor: reader.fileDescriptor)
        try writer.write(contentsOf: Data(#"{"method":"initialize","id":0,"params":{"clientInfo":{"name":"tokenly","title":"Tokenly","version":"0.1.0"}}}"#.utf8) + Data([10]))
        let initialization = try readerState.response(id: 0)
        guard try JSONDecoder().decode(Reply<Acknowledgement>.self, from: initialization).result != nil else {
            throw Failure.unsupportedReply
        }
        try writer.write(contentsOf: Data((#"{"method":"initialized"}"# + "\n" + message + "\n").utf8))
        return try readerState.response(id: 1)
    }

    private struct ResponseReader {
        let fileDescriptor: Int32
        private let deadline = DispatchTime.now().uptimeNanoseconds + 12_000_000_000
        private var buffer = Data()

        init(fileDescriptor: Int32) {
            self.fileDescriptor = fileDescriptor
        }

        mutating func response(id: Int) throws -> Data {
            let decoder = JSONDecoder()
            var bytes = [UInt8](repeating: 0, count: 16_384)
            while DispatchTime.now().uptimeNanoseconds < deadline {
                while let end = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<end])
                    buffer.removeSubrange(...end)
                    if (try? decoder.decode(Envelope.self, from: line))?.id == id { return line }
                }
                let now = DispatchTime.now().uptimeNanoseconds
                guard now < deadline else { break }
                let milliseconds = Int32((deadline - now + 999_999) / 1_000_000)
                var descriptor = pollfd(fd: fileDescriptor, events: Int16(POLLIN), revents: 0)
                let ready = poll(&descriptor, 1, milliseconds)
                if ready < 0 && errno == EINTR { continue }
                if ready == 0 { break }
                guard ready > 0 else { throw Failure.communication }
                let count = bytes.withUnsafeMutableBytes { Darwin.read(fileDescriptor, $0.baseAddress, $0.count) }
                if count < 0 && errno == EINTR { continue }
                guard count > 0, buffer.count + count <= 1_048_576 else { throw Failure.communication }
                buffer.append(contentsOf: bytes.prefix(count))
            }
            throw Failure.timeout
        }
    }
}
