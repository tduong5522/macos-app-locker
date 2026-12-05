import LocalAuthentication

enum AuthService {
    /// Touch ID, falling back to the Mac login password (`.deviceOwnerAuthentication`).
    /// We never see or store the password — macOS handles it.
    /// `reason` is shown as: "AppLocker is trying to <reason>."
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            NSLog("AppLocker: auth unavailable: \(error?.localizedDescription ?? "unknown")")
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}
