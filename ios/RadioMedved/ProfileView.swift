import SwiftUI
import PhotosUI
import UIKit

private enum ProfileTab {
    case profile
    case security
}

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    let navigate: (AppRoute) -> Void

    @State private var profile: ProfileData?
    @State private var ratings: [TestHistoryItem] = []
    @State private var myComments: [MyComment] = []
    @State private var tab: ProfileTab = .profile
    @State private var username = ""
    @State private var bio = ""
    @State private var fieldsLoadedFor = -1
    @State private var savingProfile = false
    @State private var uploadingAvatar = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var currentPassword = ""
    @State private var nextPassword = ""
    @State private var confirmPassword = ""
    @State private var savingPassword = false
    @State private var verifyCodeSent = false
    @State private var verifyCode = ""
    @State private var sendingVerifyCode = false
    @State private var verifyingEmail = false
    @State private var verifyCooldown = 0
    @State private var message: String?
    @State private var messageIsError = false
    @State private var reloadKey = 0

    private var user: User? { model.user }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Профиль", subtitle: "Аккаунт") {
                    if user != nil {
                        Button {
                            Task {
                                await model.logout()
                                profile = nil
                                fieldsLoadedFor = -1
                                showMessage("Вы вышли из аккаунта")
                            }
                        } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(rmTextSub)
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let user = user {
                    loggedInContent(user)
                } else if model.authLoading {
                    LoadingView(text: "Проверяем сессию...")
                } else {
                    EmptyStateView(
                        title: "Профиль",
                        subtitle: "Войдите в аккаунт, чтобы сохранять избранные треки, настраивать профиль и писать комментарии.",
                        systemImage: "person.fill"
                    )
                    PrimaryPillButton(title: "Войти") {
                        model.requestAuth()
                    }
                    .padding(.horizontal, 40)
                    Button {
                        navigate(.about)
                    } label: {
                        Text("О проекте, контакты и правообладателям")
                            .font(rmFont(12, .regular))
                            .foregroundColor(rmTextSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(padding: 16)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(model.user?.id ?? -1)-\(reloadKey)") {
            guard let current = model.user else {
                profile = nil
                ratings = []
                myComments = []
                fieldsLoadedFor = -1
                return
            }
            if let loaded = try? await model.api.profile() {
                profile = loaded
                if fieldsLoadedFor != current.id {
                    username = loaded.user.username ?? ""
                    bio = loaded.user.bio ?? ""
                    fieldsLoadedFor = current.id
                }
            }
            if let loadedRatings = try? await model.api.testHistory() {
                ratings = loadedRatings
            }
            if let loadedComments = try? await model.api.myComments() {
                myComments = loadedComments
            }
        }
        .task(id: verifyCooldown) {
            if verifyCooldown > 0 {
                while verifyCooldown > 0 && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if !Task.isCancelled { verifyCooldown -= 1 }
                }
            }
        }
        .onChange(of: pickedPhoto) { item in
            guard let item = item else { return }
            Task {
                await MainActor.run { uploadingAvatar = true }
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let uploadData: Data
                    if let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.86) {
                        uploadData = jpeg
                    } else {
                        uploadData = data
                    }
                    do {
                        _ = try await model.api.uploadAvatar(data: uploadData, filename: "avatar.jpg", mimeType: "image/jpeg")
                        await model.refreshUser()
                        await MainActor.run {
                            reloadKey += 1
                            showMessage("Аватар обновлён")
                        }
                    } catch {
                        await MainActor.run {
                            showMessage(error.localizedDescription, isError: true)
                        }
                    }
                } else {
                    await MainActor.run { showMessage("Не удалось прочитать изображение", isError: true) }
                }
                await MainActor.run {
                    uploadingAvatar = false
                    pickedPhoto = nil
                }
            }
        }
    }

    @ViewBuilder
    private func loggedInContent(_ authUser: User) -> some View {
        let displayUser = profile?.user ?? authUser
        if let message = message {
            Group {
                if messageIsError {
                    ErrorBannerView(message: message)
                } else {
                    SuccessBannerView(message: message)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        accountCard(displayUser)
            .padding(.horizontal, 16)
        HStack(spacing: 8) {
            ChipButton(title: "Данные профиля", selected: tab == .profile) { tab = .profile }
            ChipButton(title: "Пароль и вход", selected: tab == .security) { tab = .security }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        profileForm(displayUser)
            .padding(.horizontal, 16)
        if !ratings.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: "Мои оценки (\(ratings.count))")
                    .padding(.horizontal, 16)
                ForEach(ratings) { rating in
                    MediaRow(
                        title: rating.title.isEmpty ? "Трек #\(rating.trackId)" : rating.title,
                        subtitle: rating.artist,
                        coverURL: rating.coverURL,
                        onTap: { navigate(.track(rating.trackId)) },
                        trailing: AnyView(
                            HStack(spacing: 3) {
                                ForEach(0..<5, id: \.self) { index in
                                    Circle()
                                        .fill(index < rating.score ? rmOrange : Color.white.opacity(0.14))
                                        .frame(width: 6, height: 6)
                                }
                            }
                        )
                    )
                    .padding(.horizontal, 10)
                }
            }
            .padding(.top, 18)
        }
        if !myComments.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Мои комментарии (\(myComments.count))")
                    .padding(.horizontal, 16)
                ForEach(myComments) { comment in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(comment.title.isEmpty ? "Трек" : comment.title)
                                .font(rmFont(12, .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            if comment.isHidden {
                                Text("скрыт")
                                    .font(rmFont(10, .bold))
                                    .foregroundColor(rmLive)
                            }
                            Spacer()
                            Text(formatDateTime(comment.createdAt))
                                .font(rmFont(10, .regular))
                                .foregroundColor(rmTextSub.opacity(0.7))
                        }
                        Text(comment.body)
                            .font(rmFont(13, .regular))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16).fill(rmBgElev))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(rmBorder, lineWidth: 1))
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                    .onTapGesture { navigate(.track(comment.trackId)) }
                }
            }
            .padding(.top, 18)
        }
        SecondaryPillButton(title: "Выйти из аккаунта", icon: "rectangle.portrait.and.arrow.right") {
            Task {
                await model.logout()
                profile = nil
                fieldsLoadedFor = -1
                showMessage("Вы вышли из аккаунта")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 22)
    }

    private func accountCard(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22)
                        .fill(rmOrange.opacity(0.18))
                    if let avatar = user.avatarURL, !avatar.isEmpty {
                        CoverArt(url: avatar, cornerRadius: 22)
                    } else {
                        Text(String(user.displayName.prefix(1)).uppercased())
                            .font(rmFont(30, .black))
                            .foregroundColor(rmOrange)
                    }
                }
                .frame(width: 78, height: 78)
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(rmBorder, lineWidth: 1))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(user.displayName)
                            .font(rmFont(20, .heavy))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        if user.emailVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 15))
                                .foregroundColor(rmGreen)
                        }
                    }
                    Text(user.email)
                        .font(rmFont(12, .regular))
                        .foregroundColor(rmTextSub)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        PhotosPicker(selection: $pickedPhoto, matching: .images) {
                            Label(uploadingAvatar ? "Загрузка..." : "Аватар", systemImage: "arrow.up.circle")
                                .font(rmFont(12, .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                        }
                        .disabled(uploadingAvatar)
                        if let avatar = user.avatarURL, !avatar.isEmpty {
                            Button {
                                Task {
                                    do {
                                        try await model.api.deleteAvatar()
                                        await model.refreshUser()
                                        await MainActor.run {
                                            reloadKey += 1
                                            showMessage("Аватар удалён")
                                        }
                                    } catch {
                                        await MainActor.run {
                                            showMessage(error.localizedDescription, isError: true)
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(rmLive)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(Color.white.opacity(0.05)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                StatCard(
                    title: "Избранное",
                    value: "\(profile?.stats.favorites ?? 0)",
                    icon: "heart.fill"
                ) { navigate(.favorites) }
                StatCard(
                    title: "Комментарии",
                    value: "\(profile?.stats.comments ?? 0)",
                    icon: "bubble.left.fill"
                )
                StatCard(
                    title: "Оценки",
                    value: "\(ratings.count)",
                    icon: "checkmark.seal.fill"
                ) { navigate(.test) }
            }
        }
        .glassCard(padding: 16)
    }

    @ViewBuilder
    private func profileForm(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if tab == .profile {
                Text("Имя (ник)")
                    .font(rmFont(12, .semibold))
                    .foregroundColor(rmTextSub)
                RmTextField(
                    placeholder: "Как тебя подписывать",
                    text: Binding(get: { username }, set: { username = String($0.prefix(50)) })
                )
                Text("О себе")
                    .font(rmFont(12, .semibold))
                    .foregroundColor(rmTextSub)
                TextField("Пару слов о себе...", text: Binding(get: { bio }, set: { bio = String($0.prefix(500)) }), axis: .vertical)
                    .font(rmFont(14, .regular))
                    .foregroundColor(.white)
                    .lineLimit(3...5)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.32)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.10), lineWidth: 1))
                PrimaryPillButton(title: "Сохранить", isLoading: savingProfile) {
                    saveProfile()
                }
            } else {
                Text("Смена пароля нужна только если ты используешь вход по паролю. Вход по одноразовому коду на почту работает всегда.")
                    .font(rmFont(11, .regular))
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                RmTextField(placeholder: "Текущий пароль", text: $currentPassword, secure: true, leadingSystemImage: "lock")
                RmTextField(placeholder: "Новый пароль (минимум 6 символов)", text: $nextPassword, secure: true, leadingSystemImage: "lock")
                RmTextField(placeholder: "Повтори новый пароль", text: $confirmPassword, secure: true, leadingSystemImage: "lock")
                SecondaryPillButton(
                    title: "Сменить пароль",
                    isLoading: savingPassword,
                    isEnabled: !currentPassword.isEmpty && !nextPassword.isEmpty
                ) {
                    changePassword()
                }
                Rectangle().fill(rmBorder).frame(height: 1).padding(.vertical, 6)
                if user.emailVerified {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(rmGreen)
                        Text("Почта подтверждена")
                            .font(rmFont(13, .bold))
                            .foregroundColor(rmGreen)
                    }
                } else {
                    Text("Подтверждение почты")
                        .font(rmFont(14, .bold))
                        .foregroundColor(.white)
                    Text("Подтвердите email, чтобы завершить настройку аккаунта.")
                        .font(rmFont(11, .regular))
                        .foregroundColor(rmTextSub)
                    if !verifyCodeSent {
                        PrimaryPillButton(title: "Получить код", isLoading: sendingVerifyCode) {
                            sendVerifyCode()
                        }
                    } else {
                        RmTextField(
                            placeholder: "6-значный код",
                            text: Binding(
                                get: { verifyCode },
                                set: { verifyCode = String($0.filter { $0.isNumber }.prefix(6)) }
                            ),
                            keyboard: .numberPad,
                            leadingSystemImage: "lock"
                        )
                        HStack(spacing: 10) {
                            PrimaryPillButton(
                                title: "Готово",
                                isLoading: verifyingEmail,
                                isEnabled: verifyCode.count == 6
                            ) {
                                verifyEmail()
                            }
                            .frame(width: 130)
                            if verifyCooldown > 0 {
                                Text("Повторно через \(verifyCooldown)s")
                                    .font(rmFont(11, .regular))
                                    .foregroundColor(rmTextSub)
                            } else {
                                Button("Отправить ещё") {
                                    sendVerifyCode()
                                }
                                .font(rmFont(12, .bold))
                                .foregroundColor(rmOrange)
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .glassCard(padding: 16)
    }

    private func showMessage(_ text: String, isError: Bool = false) {
        message = text
        messageIsError = isError
    }

    private func saveProfile() {
        savingProfile = true
        Task {
            do {
                try await model.api.updateProfile(username: username, bio: bio)
                await model.refreshUser()
                await MainActor.run {
                    reloadKey += 1
                    showMessage("Профиль сохранён")
                }
            } catch {
                await MainActor.run {
                    showMessage(error.localizedDescription, isError: true)
                }
            }
            await MainActor.run { savingProfile = false }
        }
    }

    private func changePassword() {
        if nextPassword != confirmPassword {
            showMessage("Пароли не совпадают", isError: true)
            return
        }
        if nextPassword.count < 6 {
            showMessage("Минимум 6 символов", isError: true)
            return
        }
        savingPassword = true
        Task {
            do {
                try await model.api.changePassword(current: currentPassword, next: nextPassword)
                await MainActor.run {
                    currentPassword = ""
                    nextPassword = ""
                    confirmPassword = ""
                    showMessage("Пароль изменён")
                }
            } catch {
                await MainActor.run {
                    showMessage(error.localizedDescription, isError: true)
                }
            }
            await MainActor.run { savingPassword = false }
        }
    }

    private func sendVerifyCode() {
        sendingVerifyCode = true
        Task {
            do {
                let result = try await model.api.sendProfileVerificationCode()
                await MainActor.run {
                    verifyCooldown = result.cooldown
                    verifyCodeSent = true
                    verifyCode = ""
                    showMessage("Код отправлен на почту")
                }
            } catch {
                await MainActor.run {
                    showMessage(error.localizedDescription, isError: true)
                }
            }
            await MainActor.run { sendingVerifyCode = false }
        }
    }

    private func verifyEmail() {
        verifyingEmail = true
        Task {
            do {
                try await model.api.verifyProfileEmail(code: verifyCode.trimmingCharacters(in: .whitespaces))
                await model.refreshUser()
                await MainActor.run {
                    verifyCodeSent = false
                    verifyCode = ""
                    reloadKey += 1
                    showMessage("Почта подтверждена")
                }
            } catch {
                await MainActor.run {
                    showMessage(error.localizedDescription, isError: true)
                }
            }
            await MainActor.run { verifyingEmail = false }
        }
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    var action: () -> Void = {}

    init(title: String, value: String, icon: String, action: @escaping () -> Void = {}) {
        self.title = title
        self.value = value
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title)
                        .font(rmFont(10, .semibold))
                        .foregroundColor(rmTextSub)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(rmOrange)
                }
                Text(value)
                    .font(rmFont(22, .heavy))
                    .foregroundColor(.white)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(rmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
