import CryptoKit
import Foundation
import Testing
@testable import TokenlyData

struct LicenseEngineTests {
    @Test func evaluates48HourTrialExpiryAndActivationStateCleanly() {
        let start = Date(timeIntervalSince1970: 1_760_000_000)
        var state = TrialLicenseState.initial(now: start)

        let early = LicenseEvaluator.evaluate(state: state, now: start.addingTimeInterval(3_600))
        #expect(early == .trialActive(remainingHours: 47, remainingMinutes: 0))
        #expect(early.allowsFullAccess)

        let expired = LicenseEvaluator.evaluate(state: state, now: start.addingTimeInterval(48 * 3_600 + 60))
        #expect(expired == .trialExpired)
        #expect(!expired.allowsFullAccess)

        state.activatedKey = "TKNLY-9921-ABCD-8812"
        state.activatedEmail = "builder@example.com"
        let licensed = LicenseEvaluator.evaluate(state: state, now: start.addingTimeInterval(400 * 3_600))
        #expect(licensed == .licensed(keyMask: "TKNL-••••-8812", email: "builder@example.com"))
        #expect(licensed.allowsFullAccess)
        #expect(licensed.badgeText == nil)
    }

    @Test func verifiesSignedOfflineLicenseAndRejectsTamperedPayload() throws {
        let signingKey = Curve25519.Signing.PrivateKey()
        let pubBase64 = signingKey.publicKey.rawRepresentation.base64EncodedString()

        let payload = SignedOfflineLicensePayload(
            licenseId: "TKNLY-LIFETIME-0001",
            email: "founder@example.com",
            issuedAt: Date(timeIntervalSince1970: 1_760_000_000)
        )
        let data = try JSONEncoder().encode(payload)
        let sig = try signingKey.signature(for: data)
        let token = "TKN1.\(data.base64EncodedString()).\(sig.base64EncodedString())"

        let decoded = try LicenseEvaluator.verifySignedOfflineLicense(token, publicKeyBase64: pubBase64)
        #expect(decoded.licenseId == "TKNLY-LIFETIME-0001")
        #expect(decoded.email == "founder@example.com")

        let tamperedToken = "TKN1.\(data.base64EncodedString()).\(Data(repeating: 0, count: 64).base64EncodedString())"
        #expect(throws: LicenseVerificationError.invalidSignature) {
            try LicenseEvaluator.verifySignedOfflineLicense(tamperedToken, publicKeyBase64: pubBase64)
        }
    }
}
