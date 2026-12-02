import AppKit
import Foundation
import Security

@MainActor
@Observable
final class LicenseController {
    private(set) var state: TrialLicenseState
    private(set) var status: LicenseStatus
    private(set) var isActivating = false
    private(set) var lastError: String?

    private static let keychainService = "com.tokenly.app.license"
    private static let keychainAccount = "trial_license_state_v1"

    /// Optional public signing key (Curve25519 raw 32-byte Base64) loaded from Info.plist when distributed.
    private static var configuredPublicKeyBase64: String? {
        Bundle.main.object(forInfoDictionaryKey: "TokenlyLicensePublicKey") as? String
    }

    /// Optional remote activation endpoint (Lemon Squeezy / Polar / custom) from Info.plist.
    private static var configuredActivationURL: URL? {
        guard let str = Bundle.main.object(forInfoDictionaryKey: "TokenlyLicenseActivateURL") as? String,
              let url = URL(string: str),
              url.scheme == "https" else {
            return nil
        }
        return url
    }

    init() {
        let initial = Self.loadState() ?? Self.createAndPersistInitialState()
        self.state = initial
        self.status = LicenseEvaluator.evaluate(state: initial, now: .now)
    }

    func refresh(at date: Date = .now) {
        status = LicenseEvaluator.evaluate(state: state, now: date)
    }

    func openCheckout() {
        let fallback = "https://tokenly.app/buy"
        let configured = Bundle.main.object(forInfoDictionaryKey: "TokenlyCheckoutURL") as? String
        let target = URL(string: configured ?? state.checkoutURLString) ?? URL(string: fallback)!
        NSWorkspace.shared.open(target)
    }

    func activate(rawKey: String, email: String? = nil) async {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = LicenseVerificationError.invalidFormat.localizedDescription
            return
        }

        isActivating = true
        lastError = nil
        defer { isActivating = false }

        do {
            if trimmed.hasPrefix("TKN1.") {
                guard let pubKey = Self.configuredPublicKeyBase64 else {
                    throw LicenseVerificationError.invalidSignature
                }
                let payload = try LicenseEvaluator.verifySignedOfflineLicense(trimmed, publicKeyBase64: pubKey)
                applyActivatedLicense(key: payload.licenseId, email: payload.email ?? email)
                return
            }

            if let endpoint = Self.configuredActivationURL {
                let verifiedEmail = try await Self.activateRemotely(key: trimmed, endpoint: endpoint)
                applyActivatedLicense(key: trimmed, email: verifiedEmail ?? email)
                return
            }

            guard LicenseEvaluator.looksLikeStandardLicenseKey(trimmed) else {
                throw LicenseVerificationError.invalidFormat
            }
            applyActivatedLicense(key: trimmed, email: email)
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func deactivate() {
        state.activatedKey = nil
        state.activatedEmail = nil
        state.activatedAt = nil
        lastError = nil
        Self.saveState(state)
        refresh()
    }

    private func applyActivatedLicense(key: String, email: String?) {
        state.activatedKey = key
        state.activatedEmail = email?.trimmingCharacters(in: .whitespacesAndNewlines)
        state.activatedAt = .now
        Self.saveState(state)
        refresh()
    }

    private nonisolated static func activateRemotely(key: String, endpoint: URL) async throws -> String? {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let body: [String: String] = [
            "license_key": key,
            "instance_name": Host.current().localizedName ?? "Mac",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw LicenseVerificationError.remoteRejected("License activation server rejected this key.")
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let valid = json["activated"] as? Bool, !valid {
                let msg = (json["error"] as? String) ?? "License key is invalid or reached activation limit."
                throw LicenseVerificationError.remoteRejected(msg)
            }
            if let meta = json["meta"] as? [String: Any], let customerEmail = meta["customer_email"] as? String {
                return customerEmail
            }
        }
        return nil
    }

    // MARK: - Keychain Persistence (with safe UserDefaults anchor mirror)

    private static func createAndPersistInitialState() -> TrialLicenseState {
        let created = TrialLicenseState.initial(now: .now)
        saveState(created)
        return created
    }

    private static func loadState() -> TrialLicenseState? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let decoded = try? JSONDecoder().decode(TrialLicenseState.self, from: data) {
            return decoded
        }
        if let fallbackData = UserDefaults.standard.data(forKey: keychainAccount),
           let decoded = try? JSONDecoder().decode(TrialLicenseState.self, from: fallbackData) {
            return decoded
        }
        return nil
    }

    private static func saveState(_ state: TrialLicenseState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        UserDefaults.standard.set(data, forKey: keychainAccount)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addItem = query
            addItem[kSecValueData as String] = data
            addItem[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(addItem as CFDictionary, nil)
        }
    }
}
