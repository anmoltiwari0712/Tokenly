import Foundation

struct ListeningPortEntry: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let port: Int
    let pid: Int32
    let command: String
    let address: String
    let workspaceName: String?

    var localhostURL: URL? {
        URL(string: "http://localhost:\(port)")
    }

    var portLabel: String { ":\(port)" }

    var subtitle: String {
        if let workspaceName, !workspaceName.isEmpty {
            return "\(command) · \(workspaceName)"
        }
        return command
    }
}

enum DevPortParser {
    private static let ignoredSystemCommands: Set<String> = [
        "rapportd",
        "controlce",
        "controlcenter",
        "airplayxpchelper",
        "sharingd",
        "mdnsresponder",
        "launchd",
        "identityservicesd",
        "systemd",
        "loginwindow",
        "remotemanagementd",
        "httpd",
    ]

    private static let knownDevCommands: Set<String> = [
        "node", "bun", "deno", "next-server", "vite", "esbuild", "webpack",
        "python", "python3", "uvicorn", "gunicorn", "flask", "django",
        "ruby", "rails", "puma", "go", "cargo", "rustc", "swift",
        "java", "gradle", "mvn", "php", "artisan", "dotnet", "hugo",
        "jekyll", "caddy", "nginx", "postgres", "redis-server", "docker-proxy",
    ]

    /// Parses `lsof -nP -iTCP -sTCP:LISTEN -F pcn` field output into normalized dev port entries.
    static func parseLsof(_ output: String, cwdsByPID: [Int32: String] = [:]) -> [ListeningPortEntry] {
        var entries: [String: ListeningPortEntry] = [:]
        var currentPID: Int32?
        var currentCommand = ""

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let tag = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())

            switch tag {
            case "p":
                currentPID = Int32(value)
                currentCommand = ""
            case "c":
                currentCommand = value.trimmingCharacters(in: .whitespacesAndNewlines)
            case "n":
                guard let pid = currentPID, pid > 1, !currentCommand.isEmpty else { continue }
                guard let (address, port) = parseEndpoint(value) else { continue }
                let lower = currentCommand.lowercased()
                if ignoredSystemCommands.contains(lower) { continue }
                let isKnownDev = knownDevCommands.contains { lower.contains($0) }
                guard isKnownDev || (1024...49151).contains(port) else { continue }

                let cwdName = cwdsByPID[pid].flatMap(cleanWorkspaceLabel(from:))
                let id = "\(pid)-\(port)"
                let entry = ListeningPortEntry(
                    id: id,
                    port: port,
                    pid: pid,
                    command: currentCommand,
                    address: address,
                    workspaceName: cwdName
                )
                if entries[id] == nil {
                    entries[id] = entry
                }
            default:
                break
            }
        }

        // Prefer lower port first, dedupe overlapping addresses on the same port.
        var byPort: [Int: ListeningPortEntry] = [:]
        for entry in entries.values {
            if let existing = byPort[entry.port] {
                if existing.workspaceName == nil && entry.workspaceName != nil {
                    byPort[entry.port] = entry
                }
            } else {
                byPort[entry.port] = entry
            }
        }

        return byPort.values.sorted {
            if $0.port != $1.port { return $0.port < $1.port }
            return $0.pid < $1.pid
        }
    }

    /// Parses `lsof -a -d cwd -Fn -p <pids>` output into `[pid: path]`.
    static func parseCwdOutput(_ output: String) -> [Int32: String] {
        var result: [Int32: String] = [:]
        var currentPID: Int32?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let tag = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())
            if tag == "p" {
                currentPID = Int32(value)
            } else if tag == "n", let pid = currentPID, value.hasPrefix("/") {
                result[pid] = value
            }
        }
        return result
    }

    private static func parseEndpoint(_ endpoint: String) -> (String, Int)? {
        guard let lastColon = endpoint.lastIndex(of: ":") else { return nil }
        let host = String(endpoint[..<lastColon])
        let portStr = endpoint[endpoint.index(after: lastColon)...]
            .split(separator: " ")
            .first
            .map(String.init) ?? ""
        guard let port = Int(portStr), (1...65535).contains(port) else { return nil }
        return (host, port)
    }

    private static func cleanWorkspaceLabel(from path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "/" else { return nil }
        let name = URL(fileURLWithPath: trimmed).lastPathComponent
        return (name.isEmpty || name == "/") ? nil : name
    }
}
