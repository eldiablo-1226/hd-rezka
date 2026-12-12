import SwiftUI

/// Login form (body 0x100067114, content 0x100065440, login 0x100066dc8…).
struct LogInView: View {
    enum Field: Hashable { case username, password }

    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    @State var username: String = ""
    @State var password: String = ""
    @State var isShowingError: Bool = false
    /// improvement: the site's own reason for a refused sign-in, when its answer gave one.
    @State var refusalMessage: String? = nil
    /// improvement: the site could not be reached (1.6.0 dropped the error, so the button seemed to do nothing).
    @State var isShowingNetworkError: Bool = false
    /// improvement: one sign-in at a time; a double tap (or Return, then the button) sent two, each loading the start page.
    @State var isLoggingIn: Bool = false
    @FocusState var focused: Field?
    var accountService: AccountService
    /// improvement: told about a successful sign-in, so a caller can reload what depended on the session.
    var onLoggedIn: () -> Void = {}
    @Environment(\.dismiss) var dismiss

    // improvement: a native form (and password AutoFill); 1.6.0 drew its own grey field and button backgrounds.
    var body: some View {
        Form {
            Section {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .autocorrectionDisabled(true)
                    .noAutocapitalization()
                    .focused($focused, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focused = .password }
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .autocorrectionDisabled(true)
                    .noAutocapitalization()
                    .focused($focused, equals: .password)
                    .submitLabel(.done)
                    .onSubmit { login() }
            } footer: {
                if isShowingError {
                    Group {
                        if let refusalMessage {
                            Text(verbatim: refusalMessage)
                        } else {
                            Text("key_wrong_login_or_password")
                        }
                    }
                    .foregroundStyle(Color.red)
                } else if isShowingNetworkError {
                    Text("key_login_network_error")
                        .foregroundStyle(Color.red)
                }
            }
            Section {
                Button(action: login) {
                    ZStack {
                        Text("login").opacity(isLoggingIn ? 0 : 1)
                        if isLoggingIn { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .defaultActionButton()
                .disabled(isLoggingIn)
            }
        }
        .accountFormStyle()
        .micaBackground(grouped: true)
        // improvement: titled wherever it opens (the Profile push had an empty bar).
        .navigationTitle("login")
        .inlineNavigationTitle()
    }

    /// The session is the cookie Alamofire keeps; only the flag is stored.
    private func login() {
        guard !isLoggingIn else { return }
        isLoggingIn = true
        isShowingNetworkError = false
        Task {
            defer { isLoggingIn = false }
            do {
                switch try await accountService.login(username: username, password: password) {
                case .signedIn:
                    isLoggedIn = true
                    onLoggedIn()
                    dismiss()
                case .refused(let message):
                    refusalMessage = message
                    withAnimation(DesignTokens.Motion.contentChange) {
                        isShowingError = true
                    }
                }
            } catch {
                withAnimation(DesignTokens.Motion.contentChange) {
                    isShowingError = false
                    isShowingNetworkError = true
                }
            }
        }
    }
}
