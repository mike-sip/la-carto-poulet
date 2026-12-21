import AuthenticationServices
import SwiftUI

/// Sign in with Apple, or email → "Recevoir le code" → 6-digit code; then nickname the first time.
struct SignInView: View {
    @Bindable var model: AccountViewModel
    @FocusState private var focused: AccountViewModel.Step?  // per step: a shared Bool is reset by the field that leaves
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.step {
            case .email:
                Text("Connecte-toi pour donner ton avis, avec Apple ou avec un code reçu par email. Pas besoin de mot de passe.")
                // Apple's own button: its text, VoiceOver label and look come from the system (HIG).
                SignInWithAppleButton(.signIn, onRequest: model.prepareApple) { result in
                    submit { await model.finishApple(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .id(colorScheme)  // the button keeps its first style otherwise
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Text("ou par email")
                    .font(.subheadline)
                    .foregroundStyle(Color("InkSoft"))
                    .frame(maxWidth: .infinity)
                TextField("Adresse email", text: $model.email, prompt: .hint("Adresse email"))
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { submit(model.sendCode) }
                    .modifier(FieldStyle())
                    .focused($focused, equals: .email)
                errorText
                Button("Recevoir le code") { submit(model.sendCode) }
                    .buttonStyle(PrimaryButtonStyle(isWorking: model.isWorking))
            case .code:
                Text("Code envoyé à \(model.email). Il arrive en général en quelques secondes.")
                TextField("Code à 6 chiffres", text: $model.code, prompt: .hint("Code à 6 chiffres"))
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .modifier(FieldStyle())
                    .focused($focused, equals: .code)
                    .onChange(of: model.code) {
                        if model.code.count == 6 { submit(model.verify) }
                    }
                errorText
                Button("Me connecter") { submit(model.verify) }
                    .buttonStyle(PrimaryButtonStyle(isWorking: model.isWorking))
                    .disabled(model.code.count != 6)
                let change = Button("Changer d'adresse") { model.changeEmail() }
                let resend = Button("Renvoyer le code") { submit(model.sendCode) }
                ViewThatFits(in: .horizontal) {
                    HStack { change; Spacer(); resend }
                    VStack(alignment: .leading, spacing: 0) { change; resend }
                }
                .font(.subheadline)
                .foregroundStyle(Color("Feet"))
                .buttonStyle(LinkButtonStyle())
            case .nickname:
                Text("Choisis ton pseudo. Il s'affiche avec tes avis ; ton email reste privé.")
                TextField("Pseudo", text: $model.nickname, prompt: .hint("Pseudo"))
                    .textContentType(.nickname)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { submit(model.saveNickname) }
                    .modifier(FieldStyle())
                    .focused($focused, equals: .nickname)
                errorText
                Button("C'est parti") { submit(model.saveNickname) }
                    .buttonStyle(PrimaryButtonStyle(isWorking: model.isWorking))
            case .signedIn:
                EmptyView()
            }
        }
        .foregroundStyle(Color("Ink"))
        .disabled(model.isWorking)
        // A task, not onChange: it runs once the new field is on screen and enabled.
        .task(id: "\(model.step) \(model.isWorking)") { focused = model.isWorking ? nil : model.step }
    }

    /// Closes the keyboard first: a field disabled or removed while focused leaves it over the next screen.
    private func submit(_ work: @escaping () async -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task { await work() }
    }

    @ViewBuilder private var errorText: some View {
        if let error = model.error {
            Label(error, systemImage: "exclamationmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(Color("Comb"))
        }
    }
}

extension Text {
    /// Placeholder of a text field; the system grey is too pale to read.
    static func hint(_ text: String) -> Text { Text(text).foregroundStyle(Color("InkSoft")) }
}

struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color("Feather"), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.4)))
    }
}
