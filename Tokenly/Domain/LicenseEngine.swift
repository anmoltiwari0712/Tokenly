import CryptoKit
import Foundation

struct TrialLicenseState: Equatable, Codable, Sendable {
    var firstLaunchAt: Date
    var activatedKey: String?
    var activatedEmail: String?
    var activatedAt: Date?
    var checkoutURLString: String

    static func initial(now: Date = .now) -> TrialLicenseState {
        TrialLicenseState(
            firstLaunchAt: now,
            activatedKey: nil,
            activatedEmail: nil,
            activatedAt: nil,
            checkoutURLString: "https://tokenly.app/buy"
        )
    }
}

enum LicenseStatus: Equatable, Sendable {
    case licensed(keyMask: String, email: String?)
    case trialActive(remainingHours: Int, remainingMinutes: Int)
    case trialExpired

    var allowsFullAccess: Bool {
        switch self {
        case .licensed, .trialActive: true
        case .trialExpired: false
        }
    }

    var badgeText: String? {
        switch self {
        case .licensed:
            nil
        case let .trialActive(hours, mins):
            hours >= 1 ? "Trial · \(hours)h left" : "Trial · \(max(1, mins))m left"
        case .trialExpired:
            "Unlock $4.99"
        }
    }
}

enum LicenseVerificationError: Error, LocalizedError, Equatable, Sendable {
    case invalidFormat
    case invalidSignature
    case remoteRejected(String)

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            "Enter a valid Tokenly license key."
        case .invalidSignature:
            "License signature could not be verified."
        case let .remoteRejected(message):
            message
        }
    }
}

struct SignedOfflineLicensePayload: Codable, Equatable, Sendable {
    let licenseId: String
    let email: String?
    let issuedAt: Date
}

enum LicenseEvaluator {
    static let defaultTrialDurationSeconds: TimeInterval = 48 * 3_600

    static func evaluate(
        state: TrialLicenseState,
        now: Date,
        trialDurationSeconds: TimeInterval = defaultTrialDurationSeconds
    ) -> LicenseStatus {
        if let key = state.activatedKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           key.count >= 8 {
            return .licensed(keyMask: maskKey(key), email: state.activatedEmail)
        }

        let elapsed = max(0, now.timeIntervalSince(state.firstLaunchAt))
        let remaining = trialDurationSeconds - elapsed
        if remaining <= 0 {
            return .trialExpired
        }
        let totalMinutes = Int(remaining / 60)
        return .trialActive(remainingHours: totalMinutes / 60, remainingMinutes: totalMinutes % 60)
    }

    static func maskKey(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 8 else { return trimmed }
        let prefix = String(trimmed.prefix(4))
        let suffix = String(trimmed.suffix(4))
        return "\(prefix)-••••-\(suffix)"
    }

    static func looksLikeStandardLicenseKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12, trimmed.count <= 128 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func verifySignedOfflineLicense(
        _ token: String,
        publicKeyBase64: String
    ) throws -> SignedOfflineLicensePayload {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "TKN1",
              let payloadData = Data(base64Encoded: String(parts[1])),
              let signatureData = Data(base64Encoded: String(parts[2])),
              let pubKeyData = Data(base64Encoded: publicKeyBase64) else {
            throw LicenseVerificationError.invalidFormat
        }
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: pubKeyData)
        guard publicKey.isValidSignature(signatureData, for: payloadData) else {
            throw LicenseVerificationError.invalidSignature
        }
        return try JSONDecoder().decode(SignedOfflineLicensePayload.self, from: payloadData)
    }
}
