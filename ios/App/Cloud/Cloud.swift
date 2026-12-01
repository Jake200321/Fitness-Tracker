// Your NeonLift account (Supabase): sign up, log in, the email links, and keeping the phone and the
// database in step. The app still works fully offline; the account adds a copy in the cloud.

import Foundation
import Observation
import Supabase
import SwiftData

@MainActor
@Observable
final class Cloud {
    enum Status: Equatable {
        case starting
        case signedOut
        case signedIn(email: String)
    }

    private(set) var status: Status = .starting
    private(set) var isSyncing = false
    private(set) var lastError: String?
    /// The reset-password email was opened; ask for a new password.
    var needsNewPassword = false
    /// The user chose "Not now" on the log-in screen.
    var skippedSignIn: Bool {
        get { UserDefaults.standard.bool(forKey: Prefs.skippedSignIn) }
        set { UserDefaults.standard.set(newValue, forKey: Prefs.skippedSignIn) }
    }

    var lastSync: Date? {
        let t = UserDefaults.standard.double(forKey: Prefs.lastCloudSync)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static let redirect = URL(string: "neonlift://auth-callback")!

    let client: SupabaseClient?
    private var container: ModelContainer?
    private var pendingSync: Task<Void, Never>?

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let args = ProcessInfo.processInfo.arguments
        if let url = (info["SupabaseURL"] as? String).flatMap(URL.init(string:)),
           let key = info["SupabaseKey"] as? String, !args.contains("-noCloud") {
            client = SupabaseClient(supabaseURL: url, supabaseKey: key,
                                    options: .init(auth: .init(emitLocalSessionAsInitialSession: true)))
        } else {
            client = nil
            status = .signedOut
        }
    }

    var isSignedIn: Bool { if case .signedIn = status { true } else { false } }
    var email: String? { if case let .signedIn(email) = status { email } else { nil } }

    /// Starts listening for sign-in changes and syncs after every local save.
    func start(_ container: ModelContainer) {
        self.container = container
        guard let client else { return }
        Task { [weak self] in
            for await (event, session) in client.auth.authStateChanges {
                guard let self else { return }
                if event == .passwordRecovery { self.needsNewPassword = true }
                if let session, !session.isExpired {
                    let wasSignedIn = self.isSignedIn
                    self.status = .signedIn(email: session.user.email ?? "")
                    if !wasSignedIn { await self.sync() }
                } else if event == .initialSession || event == .signedOut {
                    self.status = .signedOut
                }
            }
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: ModelContext.didSave) {
                self?.scheduleSync()
            }
        }
    }

    // MARK: Account

    func signUp(email: String, password: String) async -> Bool {
        await run { client in
            _ = try await client.auth.signUp(email: email, password: password, redirectTo: Self.redirect)
        }
    }

    func signIn(email: String, password: String) async -> Bool {
        await run { client in
            _ = try await client.auth.signIn(email: email, password: password)
        }
    }

    func sendPasswordReset(email: String) async -> Bool {
        await run { client in
            try await client.auth.resetPasswordForEmail(email, redirectTo: Self.redirect)
        }
    }

    func setNewPassword(_ password: String) async -> Bool {
        let ok = await run { client in
            _ = try await client.auth.update(user: UserAttributes(password: password))
        }
        if ok { needsNewPassword = false }
        return ok
    }

    func signOut() async {
        _ = await run { client in try await client.auth.signOut() }
        status = .signedOut
    }

    /// Deletes the account and its cloud copy. What's on this phone stays.
    func deleteAccount() async -> Bool {
        let ok = await run { client in
            try await client.rpc("delete_my_account").execute()
            try? await client.auth.signOut()
        }
        if ok {
            status = .signedOut
            CloudSync.forget()
        }
        return ok
    }

    /// The links in the sign-up and reset-password emails come back here.
    func handle(_ url: URL) {
        guard let client, url.scheme == "neonlift" else { return }
        Task {
            do {
                _ = try await client.auth.session(from: url)
                lastError = nil
            } catch {
                lastError = Self.describe(error)
            }
        }
    }

    // MARK: Sync

    /// A short pause after a save, so a burst of changes goes up together.
    func scheduleSync() {
        guard isSignedIn, !isSyncing else { return }
        pendingSync?.cancel()
        pendingSync = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    func sync() async {
        guard let client, let container, isSignedIn, !isSyncing,
              let user = try? await client.auth.session.user else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await CloudSync(client: client, context: container.mainContext, userID: user.id).run()
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Prefs.lastCloudSync)
            lastError = nil
        } catch {
            lastError = Self.describe(error)
        }
    }

    // MARK: Helpers

    private func run(_ work: (SupabaseClient) async throws -> Void) async -> Bool {
        guard let client else {
            lastError = "Cloud sign-in isn't set up in this build."
            return false
        }
        do {
            try await work(client)
            lastError = nil
            return true
        } catch {
            lastError = Self.describe(error)
            return false
        }
    }

    static func describe(_ error: Error) -> String {
        if let auth = error as? AuthError {
            switch auth.errorCode {
            case .invalidCredentials: return "That email and password don't match."
            case .emailNotConfirmed: return "Confirm your email first: tap the link we sent you, on this iPhone."
            case .userAlreadyExists, .emailExists: return "There's already an account for that email. Log in instead."
            case .weakPassword: return "Choose a longer password (at least 8 characters)."
            case .overEmailSendRateLimit: return "Too many emails just now. Try again in an hour."
            default: return auth.message
            }
        }
        if (error as? URLError) != nil { return "No connection. Your data is safe on this phone and will sync later." }
        return error.localizedDescription
    }
}
