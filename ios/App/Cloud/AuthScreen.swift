import SwiftUI
import LineupDesign

/// Sign up or log in, so your sessions are kept in the cloud as well as on this phone.
struct AuthScreen: View {
    enum Mode: Hashable { case signUp, logIn }

    @Environment(Cloud.self) private var cloud
    @Environment(\.skyTheme) private var theme
    var showsNotNow = true
    var onDone: (() -> Void)?

    @State private var mode: Mode = .signUp
    @State private var email = ""
    @State private var password = ""
    @State private var working = false
    @State private var sentConfirmation = false
    @State private var sentReset = false
    @FocusState private var focus: Field?
    enum Field { case email, password }

    private var canSubmit: Bool {
        email.contains("@") && email.contains(".") && password.count >= (mode == .signUp ? 8 : 1) && !working
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image("Logo")
                    .resizable().scaledToFit()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .padding(.top, 48)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text("NeonLift").lineupFont(.placeTitle)
                    Text(mode == .signUp ? "Make an account so your lifts, weights and cardio are kept safe in the cloud."
                                         : "Welcome back. Log in to bring your sessions to this phone.")
                        .lineupFont(.body).foregroundStyle(LineupColor.inkMuted)
                        .multilineTextAlignment(.center)
                }

                if sentConfirmation {
                    confirmation
                } else {
                    form
                }

                if showsNotNow, !sentConfirmation {
                    Button("Not now") {
                        cloud.skippedSignIn = true
                        onDone?()
                    }
                    .lineupFont(.body).foregroundStyle(LineupColor.inkMuted)
                    .padding(.top, 6)
                    Text("You can use NeonLift without an account. Your data then stays on this phone only.")
                        .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, LineupSpace.s4)
            .padding(.bottom, 30)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(LineupColor.ink)
        .background { LineupSky(theme).ignoresSafeArea() }
        .onChange(of: cloud.isSignedIn) { _, signedIn in if signedIn { onDone?() } }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Segmented(options: [(Mode.signUp, "Sign up"), (Mode.logIn, "Log in")], selection: $mode)
                .padding(.bottom, 4)

            VStack(alignment: .leading, spacing: 8) {
                Text("Email").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                TextField("Email", text: $email, prompt: Text("you@example.com").foregroundStyle(LineupColor.ink.opacity(0.5)))
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .email)
                    .onSubmit { focus = .password }
                    .modifier(FieldLook())
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Password").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    Spacer()
                    if mode == .logIn {
                        Button("Forgot password?") { Task { await reset() } }
                            .lineupFont(.footnote).fontWeight(.semibold)
                            .disabled(!email.contains("@") || working)
                    }
                }
                SecureField("Password", text: $password,
                            prompt: Text(mode == .signUp ? "At least 8 characters" : "Your password").foregroundStyle(LineupColor.ink.opacity(0.5)))
                    .textContentType(mode == .signUp ? .newPassword : .password)
                    .submitLabel(.go)
                    .focused($focus, equals: .password)
                    .onSubmit { if canSubmit { Task { await submit() } } }
                    .modifier(FieldLook())
            }

            if let error = cloud.lastError {
                Label(error, systemImage: "exclamationmark.circle")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.ink)
            }
            if sentReset {
                Label("Check your email for a link to set a new password. Open it on this iPhone.", systemImage: "envelope")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.ink)
            }

            Button {
                Task { await submit() }
            } label: {
                HStack(spacing: 8) {
                    if working { ProgressView().tint(LineupColor.onSolid) }
                    Text(mode == .signUp ? "Create account" : "Log in")
                }
            }
            .buttonStyle(LineupPressStyle(.primary))
            .disabled(!canSubmit)
            .opacity(canSubmit ? 1 : 0.55)
            .padding(.top, 4)
        }
        .padding(LineupSpace.s4)
        .glassEffect(.regular, in: .rect(cornerRadius: LineupRadius.panel))
    }

    private var confirmation: some View {
        VStack(spacing: 12) {
            Image(systemName: "envelope.badge").font(.system(size: 34))
            Text("Check your email").lineupFont(.title)
            Text("We sent a link to \(email). Open it on this iPhone and NeonLift opens, signed in.")
                .lineupFont(.body).foregroundStyle(LineupColor.inkMuted)
                .multilineTextAlignment(.center)
            Button("Use a different email") { sentConfirmation = false }
                .buttonStyle(LineupPressStyle(.secondary))
            Button("I've confirmed, log in") {
                sentConfirmation = false
                mode = .logIn
            }
            .lineupFont(.body).fontWeight(.semibold)
        }
        .padding(LineupSpace.s4)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: LineupRadius.panel))
    }

    private func submit() async {
        focus = nil
        working = true
        defer { working = false }
        let address = email.trimmingCharacters(in: .whitespaces).lowercased()
        switch mode {
        case .signUp:
            if await cloud.signUp(email: address, password: password), !cloud.isSignedIn { sentConfirmation = true }
        case .logIn:
            _ = await cloud.signIn(email: address, password: password)
        }
    }

    private func reset() async {
        working = true
        defer { working = false }
        sentReset = await cloud.sendPasswordReset(email: email.trimmingCharacters(in: .whitespaces).lowercased())
    }
}

/// Opened from the reset-password email.
struct NewPasswordSheet: View {
    @Environment(Cloud.self) private var cloud
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var working = false

    var body: some View {
        SheetBody {
            SheetHeader(title: "New password", onCancel: { cloud.needsNewPassword = false; dismiss() }, primaryTitle: "Save") {
                Task {
                    working = true
                    if await cloud.setNewPassword(password) { dismiss() }
                    working = false
                }
            }
            SecureField("New password", text: $password, prompt: Text("At least 8 characters"))
                .textContentType(.newPassword)
                .modifier(FieldLook())
            if let error = cloud.lastError {
                Text(error).lineupFont(.footnote)
            }
        }
        .presentationDetents([.medium])
    }
}

/// Settings → Account.
struct AccountSheet: View {
    @Environment(Cloud.self) private var cloud
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        SheetBody {
            SheetHeader(title: "Account", cancelTitle: nil, onCancel: nil, primaryTitle: "Done") { dismiss() }
            if let email = cloud.email {
                VStack(spacing: 6) {
                    Image(systemName: "icloud").font(.system(size: 26))
                        .frame(width: 56, height: 56)
                        .background(LineupColor.fillQuiet, in: Circle())
                    Text(email).lineupFont(.title).lineLimit(1).minimumScaleFactor(0.6)
                    Text(syncLine).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    if let error = cloud.lastError {
                        Text(error).lineupFont(.footnote).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                Button {
                    Task { await cloud.sync() }
                } label: {
                    Label(cloud.isSyncing ? "Syncing…" : "Sync now", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(LineupPressStyle(.primary))
                .disabled(cloud.isSyncing)
                Text("Every change syncs a moment after you make it, and when the app opens. Your data also stays on this phone, so it works offline.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                Button("Log out") { Task { await cloud.signOut() } }
                    .buttonStyle(LineupPressStyle(.secondary))
                Button("Delete account", role: .destructive) { confirmDelete = true }
                    .lineupFont(.body).fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            } else {
                AuthScreen(showsNotNow: false)
                    .frame(minHeight: 560)
            }
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account and cloud copy", role: .destructive) { Task { _ = await cloud.deleteAccount() } }
        } message: {
            Text("Your account and everything stored in the cloud are deleted for good. What's on this phone stays.")
        }
    }

    private var syncLine: String {
        if cloud.isSyncing { return "Syncing…" }
        guard let last = cloud.lastSync else { return "Not synced yet" }
        return "Synced \(Fmt.day(last).lowercasedFirst) \(Fmt.timeOfDay(last))"
    }
}

/// The quiet text field look used by FieldBox.
struct FieldLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .lineupFont(.headline).fontWeight(.regular)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
            .overlay(RoundedRectangle(cornerRadius: LineupRadius.control).strokeBorder(Color.hairline, lineWidth: 0.5))
    }
}
