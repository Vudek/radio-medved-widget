import SwiftUI
import WebKit

private enum AuthMode {
    case code
    case password
}

private enum CodeStep {
    case email
    case verify
}

struct AuthView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: AuthMode = .code
    @State private var step: CodeStep = .email
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var username = ""
    @State private var gender = ""
    @State private var isNew = false
    @State private var cooldown = 0
    @State private var loading = false
    @State private var error: String?
    @State private var success: String?
    @State private var passwordVisible = false
    @State private var vkEnabled = false
    @State private var showVK = false

    var body: some View {
        ZStack {
            rmBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(titleText)
                                .font(rmFont(24, .black))
                                .foregroundColor(.white)
                            Text(subtitleText)
                                .font(rmFont(12, .regular))
                                .foregroundColor(rmTextSub)
                        }
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(rmTextSub)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                    ErrorBannerView(message: error)
                    SuccessBannerView(message: success)

                    if mode == .code {
                        if step == .email {
                            Text("Ваш адрес электронной почты")
                                .font(rmFont(12, .semibold))
                                .foregroundColor(rmTextSub)
                            RmTextField(
                                placeholder: "name@example.com",
                                text: $email,
                                keyboard: .emailAddress,
                                leadingSystemImage: "envelope"
                            )
                            PrimaryPillButton(
                                title: "Получить код",
                                isLoading: loading,
                                isEnabled: !email.trimmingCharacters(in: .whitespaces).isEmpty
                            ) {
                                sendCode(email)
                            }
                        } else {
                            HStack {
                                Text("Отправлено на \(email)")
                                    .font(rmFont(11, .regular))
                                    .foregroundColor(rmTextSub)
                                    .lineLimit(1)
                                Spacer()
                                Button("Изменить") {
                                    step = .email
                                    error = nil
                                    success = nil
                                }
                                .font(rmFont(11, .bold))
                                .foregroundColor(rmOrange)
                                .buttonStyle(.plain)
                            }
                            RmTextField(
                                placeholder: "••••••",
                                text: Binding(
                                    get: { code },
                                    set: { code = String($0.filter { $0.isNumber }.prefix(6)) }
                                ),
                                keyboard: .numberPad,
                                leadingSystemImage: "lock"
                            )
                            if isNew {
                                Text("Ваш пол *")
                                    .font(rmFont(12, .semibold))
                                    .foregroundColor(rmTextSub)
                                HStack(spacing: 8) {
                                    ChipButton(title: "Мужской", selected: gender == "male") { gender = "male" }
                                    ChipButton(title: "Женский", selected: gender == "female") { gender = "female" }
                                    ChipButton(title: "Другой", selected: gender == "other") { gender = "other" }
                                }
                                Text("Имя или ник (необязательно)")
                                    .font(rmFont(12, .semibold))
                                    .foregroundColor(rmTextSub)
                                RmTextField(
                                    placeholder: "Как к вам обращаться",
                                    text: Binding(get: { username }, set: { username = String($0.prefix(50)) })
                                )
                            }
                            PrimaryPillButton(
                                title: "Войти",
                                isLoading: loading,
                                isEnabled: code.count == 6 && (!isNew || !gender.isEmpty)
                            ) {
                                verifyCode()
                            }
                            HStack {
                                Spacer()
                                if cooldown > 0 {
                                    Text("Повторный код через \(cooldown / 60):\(String(format: "%02d", cooldown % 60))")
                                        .font(rmFont(11, .regular))
                                        .foregroundColor(rmTextSub.opacity(0.7))
                                } else {
                                    Button("Отправить код повторно") {
                                        sendCode(email)
                                    }
                                    .font(rmFont(12, .bold))
                                    .foregroundColor(rmOrange)
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                        }
                    } else {
                        RmTextField(
                            placeholder: "Email",
                            text: $email,
                            keyboard: .emailAddress,
                            leadingSystemImage: "envelope"
                        )
                        RmTextField(
                            placeholder: "Пароль",
                            text: $password,
                            secure: !passwordVisible,
                            keyboard: .default,
                            leadingSystemImage: "lock",
                            trailing: AnyView(
                                Button {
                                    passwordVisible.toggle()
                                } label: {
                                    Image(systemName: passwordVisible ? "eye.slash" : "eye")
                                        .foregroundColor(rmTextSub)
                                }
                                .buttonStyle(.plain)
                            )
                        )
                        PrimaryPillButton(
                            title: "Войти",
                            isLoading: loading,
                            isEnabled: !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
                        ) {
                            loginWithPassword()
                        }
                    }

                    if vkEnabled {
                        HStack {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                            Text("или")
                                .font(rmFont(11, .regular))
                                .foregroundColor(rmTextSub.opacity(0.6))
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                        }
                        .padding(.top, 4)
                        Button {
                            showVK = true
                        } label: {
                            Text("Войти через ВКонтакте")
                                .font(rmFont(12, .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Capsule().fill(Color(hex: "#0077FF")))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack {
                        Spacer()
                        Button(mode == .code ? "Войти по паролю" : "Войти по коду на почту") {
                            mode = mode == .code ? .password : .code
                            step = .email
                            error = nil
                            success = nil
                        }
                        .font(rmFont(12, .bold))
                        .foregroundColor(mode == .code ? rmTextSub : rmOrange)
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.top, 8)
                }
                .padding(22)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            email = model.persistedEmail()
            if let config = try? await model.api.vkConfig() {
                vkEnabled = config.enabled
            }
        }
        .task(id: cooldown) {
            if cooldown > 0 {
                while cooldown > 0 && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if !Task.isCancelled {
                        cooldown -= 1
                    }
                }
            }
        }
        .sheet(isPresented: $showVK) {
            VKLoginView(
                urlString: model.api.vkLoginURL,
                api: model.api,
                onFinish: {
                    Task { @MainActor in
                        showVK = false
                        model.importWebViewSession()
                        dismiss()
                    }
                },
                onClose: {
                    Task { @MainActor in
                        showVK = false
                    }
                }
            )
        }
    }

    private var titleText: String {
        if mode == .password { return "Вход по паролю" }
        return step == .email ? "Вход по почте" : "Подтверждение"
    }

    private var subtitleText: String {
        if mode == .password { return "Для пользователей со старым паролем" }
        return step == .email
            ? "Без паролей: вышлем 6-значный код на email"
            : "Введите код, отправленный на почту"
    }

    private func sendCode(_ target: String) {
        let address = target.trimmingCharacters(in: .whitespaces)
        guard address.contains("@"), address.count >= 3 else {
            error = "Введите корректный email"
            return
        }
        loading = true
        error = nil
        success = nil
        Task {
            do {
                let result = try await model.sendAuthCode(email: address)
                cooldown = result.cooldown
                isNew = result.isNew
                success = "Код отправлен на \(address)"
                step = .verify
                code = ""
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }

    private func verifyCode() {
        let cleanCode = code.trimmingCharacters(in: .whitespaces)
        guard cleanCode.count == 6 else {
            error = "Введите 6-значный код из письма"
            return
        }
        guard !isNew || !gender.isEmpty else {
            error = "Выберите пол для завершения регистрации"
            return
        }
        loading = true
        error = nil
        Task {
            do {
                _ = try await model.verifyAuthCode(
                    email: email.trimmingCharacters(in: .whitespaces),
                    code: cleanCode,
                    username: username.trimmingCharacters(in: .whitespaces).isEmpty ? nil : username,
                    gender: gender.isEmpty ? nil : gender
                )
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }

    private func loginWithPassword() {
        guard !email.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else {
            error = "Введите email и пароль"
            return
        }
        loading = true
        error = nil
        Task {
            do {
                _ = try await model.login(email: email.trimmingCharacters(in: .whitespaces), password: password)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}

struct VKLoginView: View {
    let urlString: String
    let api: RadioAPI
    let onFinish: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Вход через ВКонтакте")
                    .font(rmFont(16, .bold))
                    .foregroundColor(.white)
                Spacer()
                Button("Готово") {
                    finish()
                }
                .font(rmFont(13, .bold))
                .foregroundColor(rmOrange)
                .buttonStyle(.plain)
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(rmTextSub)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(rmBgElev)
            VKWebView(urlString: urlString) { cookies in
                api.importCookies(cookies)
                onFinish()
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func finish() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            DispatchQueue.main.async {
                api.importCookies(cookies)
                onFinish()
            }
        }
    }
}

struct VKWebView: UIViewRepresentable {
    let urlString: String
    let onCookies: ([HTTPCookie]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        if let url = URL(string: urlString) {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: VKWebView
        private var finished = false

        init(_ parent: VKWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let url = webView.url, url.host == "www.radiomedved.ru" else { return }
            if url.path.isEmpty || url.path == "/" {
                if finished { return }
                finished = true
                WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
                    DispatchQueue.main.async {
                        self?.parent.onCookies(cookies)
                    }
                }
            }
        }
    }
}
