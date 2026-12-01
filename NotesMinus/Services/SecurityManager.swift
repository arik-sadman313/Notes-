import Foundation
import CryptoKit
import LocalAuthentication

@MainActor
final class SecurityManager: ObservableObject {
    private static let passcodeHashKey = "NotesMinus.PasscodeHash.v1"

    @Published private(set) var hasPasscode: Bool

    init() {
        self.hasPasscode = UserDefaults.standard.string(forKey: Self.passcodeHashKey) != nil
    }

    func setPasscode(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UserDefaults.standard.set(hash(trimmed), forKey: Self.passcodeHashKey)
        hasPasscode = true
    }

    func verifyPasscode(_ code: String) -> Bool {
        guard let stored = UserDefaults.standard.string(forKey: Self.passcodeHashKey) else {
            return true
        }
        return hash(code.trimmingCharacters(in: .whitespacesAndNewlines)) == stored
    }

    func clearPasscode() {
        UserDefaults.standard.removeObject(forKey: Self.passcodeHashKey)
        hasPasscode = false
    }

    func authenticateWithBiometrics() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Unlock your protected notebook"
            ) { success, _ in
                DispatchQueue.main.async {
                    continuation.resume(returning: success)
                }
            }
        }
    }

    private func hash(_ code: String) -> String {
        let salted = "NotesMinus.Salt.v1::" + code
        let digest = SHA256.hash(data: Data(salted.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
