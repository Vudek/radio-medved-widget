import SwiftUI
import WebKit

private enum AuthMode: String, CaseIterable, Hashable {
    case code = "Код на почту"
    case password = "Пароль"
}

private enum CodeStep: Hashable {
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
    @State private var passwordVisible = false
    @State private var vkEnabled = false
    @State private var showVK = false
    @State private var vkVerifying = false

    var body: some View {
        NavigationStack {
            Form {
                if let error = error {
                    Section {
                        ErrorBannerView(message: error)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                Section {
                    Picker("Способ входа", selection: $mode) {
                        ForEach(AuthMode.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel("Способ входа")
                    .onChange(of: mode) { _ in
                        step = .email
                        error = nil
                    }
                }

                if mode == .code {
                    codeSections
                } else {
                    passwordSections
                }

                if vkEnabled {
                    vkSection
                }
            }
            .navigationTitle(titleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") {
                        dismiss()
                    }
                }
            }
            .navigationDestination(isPresented: $showVK) {
                VKLoginView(urlString: model.api.vkLoginURL, api: model.api) {
                    finishVKLogin()
                }
            }
            .task {
                email = model.persistedEmail()
                if let config = try? await model.api.vkConfig() {
                    vkEnabled = config.enabled
                }
            }
            .task(id: cooldown) {
                guard cooldown > 0 else { return }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if !Task.isCancelled, cooldown > 0 {
                    cooldown -= 1
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var titleText: String {
        if mode == .password { return "Вход по паролю" }
        return step == .email ? "Вход" : "Подтверждение"
    }

    @ViewBuilder
    private var codeSections: some View {
        if step == .email {
            Section {
                TextField("name@example.com", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.continue)
                    .onSubmit {
                        sendCode(email)
                    }
            } header: {
                Text("Электронная почта")
            } footer: {
                Text("Отправим 6-значный код для входа или регистрации.")
            }

            Section {
                PrimaryPillButton(
                    title: "Получить код",
                    isLoading: loading,
                    loadingTitle: "Отправляем…",
                    isEnabled: !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    sendCode(email)
                }
                .listRowBackground(Color.clear)
            }
        } else {
            Section {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Код отправлен на")
                            .font(.caption)
                            .foregroundColor(rmTextSub)
                        Text(email)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(rmText)
                    }
                    Spacer(minLength: 4)
                    Button("Изменить") {
                        step = .email
                        error = nil
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                }
                TextField(
                    "6-значный код",
                    text: Binding(
                        get: { code },
                        set: { code = String($0.filter { $0.isNumber }.prefix(6)) }
                    )
                )
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.title3.monospacedDigit())
            } header: {
                Text("Код из письма")
            } footer: {
                Text("Введите код из письма. Если письма нет, проверьте папку «Спам».")
            }

            if isNew {
                Section {
                    Picker("Пол", selection: $gender) {
                        Text("Не выбран").tag("")
                        Text("Мужской").tag("male")
                        Text("Женский").tag("female")
                        Text("Другой").tag("other")
                    }
                    .pickerStyle(.menu)
                    TextField(
                        "Имя или ник (необязательно)",
                        text: Binding(get: { username }, set: { username = String($0.prefix(50)) })
                    )
                    .textInputAutocapitalization(.words)
                } header: {
                    Text("Регистрация")
                } footer: {
                    Text("Пол нужен для завершения регистрации, имя можно указать позже.")
                }
            }

            Section {
                PrimaryPillButton(
                    title: "Войти",
                    isLoading: loading,
                    loadingTitle: "Проверяем…",
                    isEnabled: code.count == 6 && (!isNew || !gender.isEmpty)
                ) {
                    verifyCode()
                }
                .listRowBackground(Color.clear)
                if cooldown > 0 {
                    Text("Отправить код повторно можно через \(cooldown) с")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                } else {
                    Button("Отправить код повторно") {
                        sendCode(email)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var passwordSections: some View {
        Section {
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
            HStack(spacing: 8) {
                Group {
                    if passwordVisible {
                        TextField("Пароль", text: $password)
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        SecureField("Пароль", text: $password)
                            .textContentType(.password)
                    }
                }
                Button {
                    passwordVisible.toggle()
                } label: {
                    Image(systemName: passwordVisible ? "eye.slash" : "eye")
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmTextSub)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(passwordVisible ? "Скрыть пароль" : "Показать пароль")
            }
        } footer: {
            Text("Для пользователей, которые входят по старому паролю.")
        }

        Section {
            PrimaryPillButton(
                title: "Войти",
                isLoading: loading,
                loadingTitle: "Проверяем…",
                isEnabled: !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
            ) {
                loginWithPassword()
            }
            .listRowBackground(Color.clear)
        }
    }

    private var vkSection: some View {
        Section {
            Button {
                showVK = true
            } label: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Text("Войти через ВКонтакте")
                        .font(.headline)
                    Spacer(minLength: 0)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(Color(hex: "#0066CC")))
            }
            .buttonStyle(ScaleButtonStyle())
            .listRowBackground(Color.clear)
            .accessibilityLabel("Войти через ВКонтакте")
        } footer: {
            Text("Откроется страница ВКонтакте для подтверждения входа.")
        }
    }

    private func sendCode(_ target: String) {
        let address = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@"), address.count >= 3 else {
            error = "Введите корректный адрес почты, например name@example.com."
            RmHaptics.error()
            return
        }
        loading = true
        error = nil
        Task {
            do {
                let result = try await model.sendAuthCode(email: address)
                cooldown = result.cooldown
                isNew = result.isNew
                step = .verify
                code = ""
                RmHaptics.success()
            } catch {
                self.error = error.localizedDescription
                RmHaptics.error()
            }
            loading = false
        }
    }

    private func verifyCode() {
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanCode.count == 6 else {
            error = "Введите 6-значный код из письма."
            return
        }
        guard !isNew || !gender.isEmpty else {
            error = "Выберите пол для завершения регистрации."
            return
        }
        loading = true
        error = nil
        Task {
            do {
                _ = try await model.verifyAuthCode(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    code: cleanCode,
                    username: username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil
                        : username.trimmingCharacters(in: .whitespacesAndNewlines),
                    gender: gender.isEmpty ? nil : gender
                )
                RmHaptics.success()
                dismiss()
            } catch {
                self.error = error.localizedDescription
                RmHaptics.error()
            }
            loading = false
        }
    }

    private func loginWithPassword() {
        guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            error = "Введите email и пароль."
            return
        }
        loading = true
        error = nil
        Task {
            do {
                _ = try await model.login(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: password
                )
                RmHaptics.success()
                dismiss()
            } catch {
                self.error = error.localizedDescription
                RmHaptics.error()
            }
            loading = false
        }
    }

    private func finishVKLogin() {
        guard !vkVerifying else { return }
        vkVerifying = true
        error = nil
        Task { @MainActor in
            await model.refreshSession()
            vkVerifying = false
            if model.user != nil {
                showVK = false
                RmHaptics.success()
                dismiss()
            } else {
                showVK = false
                error = "Не удалось войти через ВКонтакте. Попробуйте ещё раз."
                RmHaptics.error()
            }
        }
    }
}

struct VKLoginView: View {
    let urlString: String
    let api: RadioAPI
    let onFinish: () -> Void

    var body: some View {
        VKWebView(urlString: urlString) { cookies in
            api.importCookies(cookies)
            onFinish()
        }
        .navigationTitle("Вход через ВКонтакте")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Готово") {
                    finish()
                }
            }
        }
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
