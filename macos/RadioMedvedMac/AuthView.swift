import SwiftUI
import WebKit
import AppKit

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

    private var titleText: String {
        if mode == .password { return "Вход по паролю" }
        return step == .email ? "Вход" : "Подтверждение"
    }

    private var codeBinding: Binding<String> {
        Binding(
            get: { code },
            set: { code = String($0.filter { $0.isNumber }.prefix(6)) }
        )
    }

    private var usernameBinding: Binding<String> {
        Binding(
            get: { username },
            set: { username = String($0.prefix(50)) }
        )
    }

    private var genderOptions: [RmMenuOption] {
        [
            RmMenuOption(id: "", title: "Не выбран"),
            RmMenuOption(id: "male", title: "Мужской"),
            RmMenuOption(id: "female", title: "Женский"),
            RmMenuOption(id: "other", title: "Другой"),
        ]
    }

    private var modeSegments: [RmSegment] {
        AuthMode.allCases.map { RmSegment(id: $0.rawValue, title: $0.rawValue) }
    }

    var body: some View {
        ZStack {
            RmBackground {
                VStack(spacing: 0) {
                    sheetHeader
                    if showVK {
                        vkPanel
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                if let error = error {
                                    ErrorBannerView(message: error)
                                }
                                RmSegmentedControl(
                                    segments: modeSegments,
                                    selection: mode.rawValue,
                                    onSelect: { value in
                                        mode = AuthMode(rawValue: value) ?? .code
                                    }
                                )
                                .accessibilityLabel("Способ входа")

                                if mode == .code {
                                    codeSections
                                } else {
                                    passwordSections
                                }

                                if vkEnabled {
                                    vkSection
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 20)
                        }
                        .scrollIndicators(.hidden)
                    }
                }
            }
        }
        .frame(width: 388, height: 580)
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
        .onChange(of: mode) { _ in
            step = .email
            error = nil
        }
    }

    // MARK: Header

    private var sheetHeader: some View {
        HStack(spacing: 4) {
            if showVK {
                RmIconButton(
                    systemName: "chevron.left",
                    accessibilityLabel: "Назад к входу",
                    size: 15,
                    tint: rmAccentText
                ) {
                    showVK = false
                }
                Text("Вход через ВКонтакте")
                    .font(rmFont(20, .heavy))
                    .foregroundColor(rmText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Button("Готово") {
                    finishVK()
                }
                .rmTypography(.subheadline, weight: .semibold)
                .foregroundColor(rmAccentText)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
                .disabled(vkVerifying)
            } else {
                Text(titleText)
                    .font(rmFont(20, .heavy))
                    .foregroundColor(rmText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Отмена") {
                    dismiss()
                }
                .rmTypography(.subheadline, weight: .semibold)
                .foregroundColor(rmAccentText)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .frame(minHeight: 48)
    }

    // MARK: Code flow

    @ViewBuilder
    private var codeSections: some View {
        if step == .email {
            RmGroupHeader(title: "Электронная почта")
            RmListCard {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("name@example.com", text: $email)
                        .textFieldStyle(.plain)
                        .rmTypography(.body)
                        .foregroundColor(rmText)
                        .rmField()
                        .accessibilityLabel("Электронная почта")
                    PrimaryPillButton(
                        title: "Получить код",
                        isLoading: loading,
                        loadingTitle: "Отправляем…",
                        isEnabled: !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        sendCode(email)
                    }
                }
                .padding(12)
            }
            RmFootnote(text: "Отправим 6-значный код для входа или регистрации.")
        } else {
            RmGroupHeader(title: "Код из письма")
            RmListCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Код отправлен на")
                                .rmTypography(.caption)
                                .foregroundColor(rmTextSub)
                            Text(email)
                                .rmTypography(.subheadline, weight: .semibold)
                                .foregroundColor(rmText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button("Изменить") {
                            step = .email
                            error = nil
                        }
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmAccentText)
                        .frame(minHeight: 44)
                        .buttonStyle(.plain)
                    }
                    TextField("6-значный код", text: codeBinding)
                        .textFieldStyle(.plain)
                        .rmTypography(.title3, weight: .medium, monospacedDigits: true)
                        .foregroundColor(rmText)
                        .rmField()
                        .accessibilityLabel("Код из письма")

                    if isNew {
                        RmDivider()
                        Text("Регистрация")
                            .rmTypography(.subheadline, weight: .semibold)
                            .foregroundColor(rmTextSub)
                        HStack(spacing: 8) {
                            RmMenuPicker(
                                title: "Пол",
                                value: gender,
                                options: genderOptions,
                                onSelect: { gender = $0 }
                            )
                            Spacer(minLength: 4)
                        }
                        TextField("Имя или ник (необязательно)", text: usernameBinding)
                            .textFieldStyle(.plain)
                            .rmTypography(.body)
                            .foregroundColor(rmText)
                            .rmField()
                            .accessibilityLabel("Имя или ник")
                        Text("Пол нужен для завершения регистрации, имя можно указать позже.")
                            .rmTypography(.caption)
                            .foregroundColor(rmTextSub)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    PrimaryPillButton(
                        title: "Войти",
                        isLoading: loading,
                        loadingTitle: "Проверяем…",
                        isEnabled: code.count == 6 && (!isNew || !gender.isEmpty)
                    ) {
                        verifyCode()
                    }

                    if cooldown > 0 {
                        Text("Отправить код повторно можно через \(cooldown) с")
                            .rmTypography(.footnote)
                            .foregroundColor(rmTextSub)
                    } else {
                        Button("Отправить код повторно") {
                            sendCode(email)
                        }
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmAccentText)
                        .frame(minHeight: 44)
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
            RmFootnote(text: "Введите код из письма. Если письма нет, проверьте папку «Спам».")
        }
    }

    // MARK: Password flow

    @ViewBuilder
    private var passwordSections: some View {
        RmGroupHeader(title: "Почта и пароль")
        RmListCard {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Email", text: $email)
                    .textFieldStyle(.plain)
                    .rmTypography(.body)
                    .foregroundColor(rmText)
                    .rmField()
                    .accessibilityLabel("Email")
                HStack(spacing: 6) {
                    Group {
                        if passwordVisible {
                            TextField("Пароль", text: $password)
                        } else {
                            SecureField("Пароль", text: $password)
                        }
                    }
                    .textFieldStyle(.plain)
                    .rmTypography(.body)
                    .foregroundColor(rmText)
                    .rmField()
                    .accessibilityLabel("Пароль")

                    Button {
                        passwordVisible.toggle()
                    } label: {
                        Image(systemName: passwordVisible ? "eye.slash" : "eye")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(passwordVisible ? "Скрыть пароль" : "Показать пароль")
                }
                PrimaryPillButton(
                    title: "Войти",
                    isLoading: loading,
                    loadingTitle: "Проверяем…",
                    isEnabled: !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
                ) {
                    loginWithPassword()
                }
            }
            .padding(12)
        }
        RmFootnote(text: "Для пользователей, которые входят по старому паролю.")
    }

    private var vkSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                showVK = true
                error = nil
            } label: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Text("Войти через ВКонтакте")
                        .rmTypography(.headline)
                    Spacer(minLength: 0)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(Color(hex: "#0066CC")))
                .contentShape(Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Войти через ВКонтакте")
            RmFootnote(text: "Откроется страница ВКонтакте для подтверждения входа.")
        }
        .padding(.top, 2)
    }

    // MARK: VK panel

    private var vkPanel: some View {
        VStack(spacing: 0) {
            if let error = error {
                ErrorBannerView(message: error)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            VKWebView(urlString: model.api.vkLoginURL) { cookies in
                model.api.importCookies(cookies)
                finishVKLogin()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if vkVerifying {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(rmAccentText)
                        .scaleEffect(0.8)
                    Text("Проверяем вход…")
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                }
                .padding(.vertical, 8)
            }
        }
        .background(rmBgElev)
    }

    // MARK: Actions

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
                let trimmedName = username.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await model.verifyAuthCode(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    code: cleanCode,
                    username: trimmedName.isEmpty ? nil : trimmedName,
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

    private func finishVK() {
        let api = model.api
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            Task { @MainActor in
                api.importCookies(cookies)
                self.finishVKLogin()
            }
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

// MARK: - VK WebView

struct VKWebView: NSViewRepresentable {
    let urlString: String
    let onCookies: @MainActor ([HTTPCookie]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.navigationDelegate = context.coordinator
        if let url = URL(string: urlString) {
            _ = view.load(URLRequest(url: url))
        }
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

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
                    Task { @MainActor in
                        self?.parent.onCookies(cookies)
                    }
                }
            }
        }
    }
}
