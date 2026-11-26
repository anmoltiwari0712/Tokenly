import AppKit
import CryptoKit
import Foundation
import Network

enum BillingSignInError: LocalizedError {
    case googleClient, browser, cancelled, timeout, token, claudeCLI, claudeLogin

    var errorDescription: String? {
        switch self {
        case .googleClient: "Choose a Google OAuth client JSON file registered for a Desktop app."
        case .browser: "Tokenly couldn’t open the browser sign-in. Try again."
        case .cancelled: "Sign-in was cancelled or the requested permissions were declined."
        case .timeout: "Browser sign-in timed out. Try again from Finances."
        case .token: "Google couldn’t authorize this connection. Check the OAuth client and sign in again."
        case .claudeCLI: "Install Anthropic’s ant CLI to sign in to Claude Console."
        case .claudeLogin: "Claude Console sign-in didn’t finish. Check that you have organization admin access."
        }
    }
}

enum GoogleBillingOAuth {
    struct Client: Codable, Sendable {
        let client_id: String
        let client_secret: String?

        static var registered: Self? {
            guard let id = Bundle.main.object(forInfoDictionaryKey: "TokenlyGoogleOAuthClientID") as? String,
                  validID(id) else { return nil }
            return Self(client_id: id, client_secret: nil)
        }

        static func read(_ file: URL) throws -> Self {
            struct Document: Decodable { let installed: Client }
            let accessed = file.startAccessingSecurityScopedResource()
            defer { if accessed { file.stopAccessingSecurityScopedResource() } }
            guard let handle = try? FileHandle(forReadingFrom: file) else { throw BillingSignInError.googleClient }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 16_385), data.count <= 16_384,
                  let client = try? JSONDecoder().decode(Document.self, from: data).installed,
                  validID(client.client_id),
                  (client.client_secret ?? "").utf8.count < 1_024 else { throw BillingSignInError.googleClient }
            return client
        }

        private static func validID(_ id: String) -> Bool {
            id.range(of: #"^[A-Za-z0-9_-]{1,200}\.apps\.googleusercontent\.com$"#,
                     options: .regularExpression) != nil
        }
    }

    struct Session: Codable, Sendable {
        let client: Client
        let refreshToken: String
        var table: String?
    }

    private struct Token: Decodable {
        let access_token: String
        let refresh_token: String?
        let token_type: String
        let scope: String?
    }

    static let scopes = [
        "https://www.googleapis.com/auth/cloud-billing.readonly",
        "https://www.googleapis.com/auth/bigquery.readonly"
    ]

    static func signIn(_ client: Client) async throws -> (Session, String) {
        let verifier = randomString() + randomString()
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = randomString()
        let callback = try GoogleBillingCallback(state: state)
        defer { callback.stop() }
        var redirect: String?
        for try await event in callback.events {
            switch event {
            case .ready(let port):
                let address = "http://127.0.0.1:\(port)/oauth/callback"
                redirect = address
                var authorize = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
                authorize.queryItems = [
                    .init(name: "client_id", value: client.client_id),
                    .init(name: "redirect_uri", value: address),
                    .init(name: "response_type", value: "code"),
                    .init(name: "access_type", value: "offline"),
                    .init(name: "prompt", value: "consent select_account"),
                    .init(name: "scope", value: scopes.joined(separator: " ")),
                    .init(name: "state", value: state),
                    .init(name: "code_challenge", value: challenge),
                    .init(name: "code_challenge_method", value: "S256")
                ]
                guard let url = authorize.url, await MainActor.run(body: { NSWorkspace.shared.open(url) }) else {
                    throw BillingSignInError.browser
                }
            case .code(let code):
                guard let redirect else { throw BillingSignInError.browser }
                let token = try await exchange(client, [
                    "code": code, "code_verifier": verifier, "redirect_uri": redirect, "grant_type": "authorization_code"
                ])
                guard let refresh = token.refresh_token, validToken(refresh),
                      let granted = token.scope.map({ Set($0.split(separator: " ").map(String.init)) }),
                      granted == Set(scopes) else { throw BillingSignInError.cancelled }
                return (Session(client: client, refreshToken: refresh, table: nil), token.access_token)
            }
        }
        throw BillingSignInError.cancelled
    }

    static func accessToken(_ session: Session) async throws -> String {
        try await exchange(session.client, ["refresh_token": session.refreshToken, "grant_type": "refresh_token"]).access_token
    }

    static func revoke(_ session: Session) async throws {
        _ = try await post("https://oauth2.googleapis.com/revoke", ["token": session.refreshToken])
    }

    private static func exchange(_ client: Client, _ fields: [String: String]) async throws -> Token {
        var form = fields
        form["client_id"] = client.client_id
        form["client_secret"] = client.client_secret
        let data = try await post("https://oauth2.googleapis.com/token", form)
        guard let reply = try? JSONDecoder().decode(Token.self, from: data),
              reply.token_type.lowercased() == "bearer", validToken(reply.access_token) else {
            throw BillingSignInError.token
        }
        return reply
    }

    private static func post(_ endpoint: String, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: endpoint)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(fields.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")
        }.joined(separator: "&").utf8)
        return try await LiveBillingClient.response(to: request, maxBytes: 64 * 1_024)
    }

    private static func validToken(_ token: String) -> Bool {
        !token.isEmpty && token.utf8.count <= 8192 && token.utf8.allSatisfy { (33...126).contains($0) }
    }

    private static func randomString() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

final class GoogleBillingCallback: Sendable {
    enum Event: Sendable { case ready(UInt16), code(String) }

    let events: AsyncThrowingStream<Event, any Error>
    private let continuation: AsyncThrowingStream<Event, any Error>.Continuation
    private let listener: NWListener

    init(state: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let (events, stream) = AsyncThrowingStream<Event, any Error>.makeStream(bufferingPolicy: .bufferingOldest(2))
        self.events = events
        continuation = stream
        let queue = DispatchQueue(label: "com.tokenly.billing.google-callback")
        listener.stateUpdateHandler = { [weak listener] status in
            switch status {
            case .ready:
                if let port = listener?.port { stream.yield(.ready(port.rawValue)) }
                else { stream.finish(throwing: BillingSignInError.browser) }
            case .failed: stream.finish(throwing: BillingSignInError.browser)
            case .cancelled: stream.finish()
            default: break
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 8) { connection.cancel() }
            Self.receive(connection, state: state, accumulated: Data(), stream: stream)
        }
        listener.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 180) { [weak listener] in
            stream.finish(throwing: BillingSignInError.timeout)
            listener?.cancel()
        }
    }

    func stop() {
        continuation.finish()
        listener.cancel()
    }

    private static func receive(_ connection: NWConnection, state: String, accumulated: Data,
                                stream: AsyncThrowingStream<Event, any Error>.Continuation) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192 - accumulated.count) { data, _, complete, error in
            let input = accumulated + (data ?? Data())
            if let end = input.range(of: Data([13, 10, 13, 10])) {
                let request = String(decoding: input[..<end.lowerBound], as: UTF8.self)
                handle(request, connection: connection, state: state, stream: stream)
            } else if complete || error != nil || input.count >= 8192 {
                connection.cancel()
            } else {
                receive(connection, state: state, accumulated: input, stream: stream)
            }
        }
    }

    private static func handle(_ request: String, connection: NWConnection, state: String,
                               stream: AsyncThrowingStream<Event, any Error>.Continuation) {
        let line = request.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
        let query = line.count == 3 && line.first == "GET" && line[1].hasPrefix("/oauth/callback?")
            ? URLComponents(string: String(line[1]))?.queryItems : nil
        let states = query?.filter { $0.name == "state" } ?? []
        let codes = query?.filter { $0.name == "code" } ?? []
        let matched = states.count == 1 && states.first?.value == state
        let code = codes.count == 1 ? codes.first?.value : nil
        let denied = matched && query?.contains(where: { $0.name == "error" }) == true
        let accepted = matched && !denied && code?.isEmpty == false
        let message = accepted ? "Google sign-in received. Return to Tokenly." :
            denied ? "Google sign-in was declined. Return to Tokenly." : "Unknown request."
        let response = "HTTP/1.1 \(accepted || denied ? "200 OK" : "400 Bad Request")\r\n" +
            "Content-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\n" +
            "Content-Length: \(message.utf8.count)\r\nConnection: close\r\n\r\n\(message)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        if accepted, let code {
            stream.yield(.code(code))
            stream.finish()
        } else if denied {
            stream.finish(throwing: BillingSignInError.cancelled)
        }
    }
}

struct ClaudeBillingSession: Codable, Sendable {
    private static let profile = "tokenly-billing"
    private static let credential = "credentials/tokenly-billing.json"
    private static let config = "configs/tokenly-billing.json"

    private let credentialData: Data
    private let configData: Data?

    static func signIn() async throws -> (Self, String) {
        try await run { executable, directory, environment in
            _ = try invoke(executable, ["login", "--scope", "org:admin", "--timeout", "3m"],
                           directory, environment, timeout: 190)
            return try readSession(executable, directory, environment)
        }
    }

    func refresh() async throws -> (Self, String) {
        try await Self.run { executable, directory, environment in
            try write(to: directory)
            return try Self.readSession(executable, directory, environment)
        }
    }

    func revoke() async throws {
        try await Self.run { executable, directory, environment in
            try write(to: directory)
            _ = try Self.invoke(executable, ["logout"], directory, environment, timeout: 20)
        }
    }

    private func write(to directory: URL) throws {
        for (name, data) in [(Self.credential, credentialData), (Self.config, configData)] {
            if let data {
                let file = directory.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: .atomic)
            }
        }
    }

    private static func readSession(_ executable: URL, _ directory: URL, _ environment: [String: String]) throws -> (Self, String) {
        let bytes = try invoke(executable, ["print-credentials", "--access-token"], directory, environment, timeout: 20)
        let token = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token.utf8.count <= 8192, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw BillingSignInError.claudeLogin
        }
        let credentialData = try Data(contentsOf: directory.appendingPathComponent(credential))
        let configData = try? Data(contentsOf: directory.appendingPathComponent(config))
        guard credentialData.count <= 16_384, (configData?.count ?? 0) <= 16_384 else { throw BillingSignInError.claudeLogin }
        return (Self(credentialData: credentialData, configData: configData), token)
    }

    private static func run<Result: Sendable>(
        _ body: @escaping @Sendable (URL, URL, [String: String]) throws -> Result
    ) async throws -> Result {
        try await Task.detached(priority: .utility) {
            guard let executable = AntigravityQuotaClient.findExecutable("ant") else {
                throw BillingSignInError.claudeCLI
            }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TokenlyBilling-\(UUID())", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: directory) }
            var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ANTHROPIC_") }
            environment["ANTHROPIC_CONFIG_DIR"] = directory.path
            do { return try body(executable, directory, environment) }
            catch { throw BillingSignInError.claudeLogin }
        }.value
    }

    private static func invoke(_ executable: URL, _ arguments: [String], _ directory: URL,
                               _ environment: [String: String], timeout: Int) throws -> Data {
        try AntigravityQuotaClient.execute(executable, ["--profile", profile, "auth"] + arguments,
                                           directory: directory, timeout: timeout, environment: environment)
    }
}
