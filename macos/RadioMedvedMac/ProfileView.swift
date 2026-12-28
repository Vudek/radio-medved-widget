import SwiftUI
import PhotosUI
import AppKit

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (WidgetRoute) -> Void

    @State private var profile: ProfileData?
    @State private var ratings: [TestHistoryItem] = []
    @State private var myComments: [MyComment] = []
    @State private var username = ""
    @State private var bio = ""
    @State private var fieldsLoadedFor = -1
    @State private var savingProfile = false
    @State private var uploadingAvatar = false
    @State private var showDeleteAvatarAlert = false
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
            VStack(alignment: .leading, spacing: 12) {
                if let message = message {
                    if messageIsError {
                        ErrorBannerView(message: message)
                    } else {
                        SuccessBannerView(message: message)
                    }
                }

                if let user = user {
                    loggedInSections(user)
                } else if model.authLoading {
                    LoadingView(text: "Проверяем сессию…")
                } else {
                    loggedOutSections
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(model.user?.id ?? -1)-\(reloadKey)") {
            await loadAccount()
        }
        .task(id: verifyCooldown) {
            guard verifyCooldown > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled, verifyCooldown > 0 {
                verifyCooldown -= 1
            }
        }
        .onChange(of: pickedPhoto) { item in
            handlePickedPhoto(item)
        }
        .confirmationDialog(
            "Удалить фото профиля?",
            isPresented: $showDeleteAvatarAlert,
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                deleteAvatar()
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Фото можно будет загрузить снова.")
        }
    }

    // MARK: Logged out

    @ViewBuilder
    private var loggedOutSections: some View {
        EmptyStateView(
            title: "Войдите в аккаунт",
            subtitle: "Сохраняйте любимые треки, настраивайте профиль и пишите комментарии.",
            systemImage: "person.crop.circle"
        )
        .rmCard(padding: 8)

        PrimaryPillButton(title: "Войти", icon: "person.crop.circle") {
            model.requestAuth()
        }

        RmListCard {
            Button {
                navigate(.about)
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("О проекте и контакты")
                            .rmTypography(.body)
                            .foregroundColor(rmText)
                        Text("Правообладателям, контакты, поддержка")
                            .rmTypography(.footnote)
                            .foregroundColor(rmTextSub)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(rmTextMuted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Logged in

    @ViewBuilder
    private func loggedInSections(_ authUser: User) -> some View {
        let displayUser = profile?.user ?? authUser

        accountHeader(displayUser)
            .rmCard(padding: 14)

        RmListCard {
            Button {
                navigate(.favorites)
            } label: {
                statRow(
                    title: "Избранное",
                    systemImage: "heart.fill",
                    value: "\(profile?.stats.favorites ?? 0)"
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint("Открыть избранное")
            RmDivider(leading: 44)
            statRow(
                title: "Комментарии",
                systemImage: "bubble.left.fill",
                value: "\(profile?.stats.comments ?? 0)"
            )
            RmDivider(leading: 44)
            Button {
                navigate(.test)
            } label: {
                statRow(
                    title: "Оценки",
                    systemImage: "checkmark.seal.fill",
                    value: "\(ratings.count)"
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint("Открыть тест треков")
        }

        RmGroupHeader(title: "Профиль")
        RmListCard {
            VStack(alignment: .leading, spacing: 10) {
                TextField(
                    "Как к вам обращаться",
                    text: Binding(get: { username }, set: { username = String($0.prefix(50)) })
                )
                .textFieldStyle(.plain)
                .rmTypography(.body)
                .foregroundColor(rmText)
                .rmField()
                .accessibilityLabel("Имя или ник")

                TextField(
                    "Пара слов о себе",
                    text: Binding(get: { bio }, set: { bio = String($0.prefix(500)) }),
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .rmTypography(.body)
                .foregroundColor(rmText)
                .lineLimit(3...6)
                .rmField(minHeight: 76)
                .accessibilityLabel("Описание профиля")

                PrimaryPillButton(
                    title: "Сохранить изменения",
                    isLoading: savingProfile,
                    loadingTitle: "Сохраняем…",
                    isEnabled: !savingProfile
                ) {
                    saveProfile()
                }
            }
            .padding(12)
        }
        RmFootnote(text: "Имя и описание видны другим слушателям.")

        RmGroupHeader(title: "Безопасность")
        RmListCard {
            VStack(alignment: .leading, spacing: 10) {
                SecureField("Текущий пароль", text: $currentPassword)
                    .textFieldStyle(.plain)
                    .rmTypography(.body)
                    .foregroundColor(rmText)
                    .rmField()
                    .accessibilityLabel("Текущий пароль")
                SecureField("Новый пароль", text: $nextPassword)
                    .textFieldStyle(.plain)
                    .rmTypography(.body)
                    .foregroundColor(rmText)
                    .rmField()
                    .accessibilityLabel("Новый пароль")
                SecureField("Повторите новый пароль", text: $confirmPassword)
                    .textFieldStyle(.plain)
                    .rmTypography(.body)
                    .foregroundColor(rmText)
                    .rmField()
                    .accessibilityLabel("Повторите новый пароль")
                PrimaryPillButton(
                    title: "Сменить пароль",
                    isLoading: savingPassword,
                    loadingTitle: "Меняем…",
                    isEnabled: !savingPassword && !currentPassword.isEmpty && !nextPassword.isEmpty
                ) {
                    changePassword()
                }
            }
            .padding(12)
        }
        RmFootnote(text: "Минимум 6 символов. Смена пароля нужна только при входе по паролю.")

        RmGroupHeader(title: "Подтверждение почты")
        RmListCard {
            VStack(alignment: .leading, spacing: 10) {
                if displayUser.emailVerified {
                    Label("Почта подтверждена", systemImage: "checkmark.seal.fill")
                        .rmTypography(.body, weight: .medium)
                        .foregroundColor(rmGreen)
                } else {
                    Text("Подтвердите почту, чтобы завершить настройку аккаунта.")
                        .rmTypography(.subheadline)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                    if verifyCodeSent {
                        TextField(
                            "6-значный код из письма",
                            text: Binding(
                                get: { verifyCode },
                                set: { verifyCode = String($0.filter { $0.isNumber }.prefix(6)) }
                            )
                        )
                        .textFieldStyle(.plain)
                        .rmTypography(.title3, weight: .medium, monospacedDigits: true)
                        .foregroundColor(rmText)
                        .rmField()
                        .accessibilityLabel("Код подтверждения из письма")
                        PrimaryPillButton(
                            title: "Подтвердить",
                            isLoading: verifyingEmail,
                            loadingTitle: "Проверяем…",
                            isEnabled: verifyCode.count == 6 && !verifyingEmail
                        ) {
                            verifyEmail()
                        }
                        if verifyCooldown > 0 {
                            Text("Повторно отправить код можно через \(verifyCooldown) с")
                                .rmTypography(.footnote)
                                .foregroundColor(rmTextSub)
                        } else {
                            Button("Отправить код ещё раз") {
                                sendVerifyCode()
                            }
                            .rmTypography(.subheadline, weight: .semibold)
                            .foregroundColor(rmAccentText)
                            .frame(minHeight: 44)
                            .buttonStyle(.plain)
                        }
                    } else {
                        PrimaryPillButton(
                            title: "Получить код",
                            isLoading: sendingVerifyCode,
                            loadingTitle: "Отправляем…",
                            isEnabled: !sendingVerifyCode
                        ) {
                            sendVerifyCode()
                        }
                    }
                }
            }
            .padding(12)
        }

        if !ratings.isEmpty {
            RmGroupHeader(title: "Оценки")
            RmListCard {
                ForEach(Array(ratings.enumerated()), id: \.element.id) { index, rating in
                    Button {
                        navigate(.track(rating.trackId))
                    } label: {
                        RatingRow(rating: rating)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(rating.title.isEmpty ? "Трек #\(rating.trackId)" : rating.title)
                    .accessibilityValue("Оценка \(rating.score) из 5")
                    if index < ratings.count - 1 {
                        RmDivider(leading: 60)
                    }
                }
            }
        }

        if !myComments.isEmpty {
            RmGroupHeader(title: "Комментарии")
            RmListCard {
                ForEach(Array(myComments.enumerated()), id: \.element.id) { index, comment in
                    Button {
                        navigate(.track(comment.trackId))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(comment.title.isEmpty ? "Трек" : comment.title)
                                    .rmTypography(.subheadline, weight: .semibold)
                                    .foregroundColor(rmText)
                                    .lineLimit(2)
                                if comment.isHidden {
                                    Text("Скрыт")
                                        .rmTypography(.caption, weight: .semibold)
                                        .foregroundColor(rmLiveText)
                                }
                            }
                            Text(comment.body)
                                .rmTypography(.subheadline)
                                .foregroundColor(rmTextSub)
                                .lineLimit(3)
                            Text(formatDateTime(comment.createdAt))
                                .rmTypography(.caption)
                                .foregroundColor(rmTextSub)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(comment.title.isEmpty ? "Трек" : comment.title): \(comment.body)\(comment.isHidden ? ", скрыт" : "")")
                    if index < myComments.count - 1 {
                        RmDivider(leading: 12)
                    }
                }
            }
        }

        Button(role: .destructive) {
            logout()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                Text("Выйти из аккаунта")
                    .rmTypography(.body, weight: .medium)
                Spacer()
            }
            .foregroundColor(rmLiveText)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmBgElev))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(rmBorder, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func statRow(title: String, systemImage: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title)
                .rmTypography(.body)
                .foregroundColor(rmText)
            Spacer()
            Text(value)
                .rmTypography(.subheadline, weight: .semibold, monospacedDigits: true)
                .foregroundColor(rmTextSub)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(value)")
    }

    private func accountHeader(_ user: User) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    avatarView(user)
                    accountInfoView(user)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    avatarView(user)
                    accountInfoView(user)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func avatarView(_ user: User) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(rmFieldFill)
            if let avatar = user.avatarURL, !avatar.isEmpty {
                CoverArt(url: avatar, cornerRadius: 20)
            } else {
                Text(String(user.displayName.prefix(1)).uppercased())
                    .font(rmFont(26, .heavy))
                    .foregroundColor(rmAccentText)
            }
        }
        .frame(width: 68, height: 68)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(rmBorder, lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func accountInfoView(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(user.displayName)
                    .rmTypography(.title3)
                    .foregroundColor(rmText)
                    .lineLimit(2)
                if user.emailVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 12))
                        .foregroundColor(rmGreen)
                        .accessibilityLabel("Почта подтверждена")
                }
            }
            Text(user.email)
                .rmTypography(.subheadline)
                .foregroundColor(rmTextSub)
                .lineLimit(2)
            if let bio = user.bio, !bio.isEmpty {
                Text(bio)
                    .rmTypography(.footnote)
                    .foregroundColor(rmTextSub)
                    .lineLimit(2)
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    photoPickerButton
                    if hasAvatar(user) {
                        deleteAvatarButton
                    }
                }
                .padding(.top, 2)
            } else {
                HStack(spacing: 6) {
                    photoPickerButton
                    if hasAvatar(user) {
                        deleteAvatarButton
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var photoPickerButton: some View {
        PhotosPicker(selection: $pickedPhoto, matching: .images) {
            HStack(spacing: 5) {
                Image(systemName: "photo")
                    .font(.system(size: 12, weight: .semibold))
                Text(uploadingAvatar ? "Загрузка…" : "Изменить фото")
                    .rmTypography(.footnote, weight: .semibold)
                    .lineLimit(1)
            }
            .foregroundColor(rmText)
            .padding(.horizontal, 10)
            .frame(minHeight: RmMetrics.touch)
            .background(Capsule().fill(rmFieldFill))
            .overlay(Capsule().stroke(rmBorder, lineWidth: 1))
            .contentShape(Capsule())
        }
        .disabled(uploadingAvatar)
        .accessibilityLabel(uploadingAvatar ? "Загрузка фото" : "Изменить фото профиля")
    }

    private var deleteAvatarButton: some View {
        Button {
            showDeleteAvatarAlert = true
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(rmLiveText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(uploadingAvatar)
        .accessibilityLabel("Удалить фото профиля")
        .help("Удалить фото профиля")
    }

    private func hasAvatar(_ user: User) -> Bool {
        if let avatar = user.avatarURL, !avatar.isEmpty { return true }
        return false
    }

    // MARK: Actions

    private func showMessage(_ text: String, isError: Bool = false) {
        message = text
        messageIsError = isError
    }

    private func loadAccount() async {
        guard let current = model.user else {
            profile = nil
            ratings = []
            myComments = []
            fieldsLoadedFor = -1
            return
        }
        if let loaded = try? await model.api.profile(), !Task.isCancelled {
            profile = loaded
            if fieldsLoadedFor != current.id {
                username = loaded.user.username ?? ""
                bio = loaded.user.bio ?? ""
                fieldsLoadedFor = current.id
            }
        }
        if let loadedRatings = try? await model.api.testHistory(), !Task.isCancelled {
            ratings = loadedRatings
        }
        if let loadedComments = try? await model.api.myComments(), !Task.isCancelled {
            myComments = loadedComments
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        uploadingAvatar = true
        message = nil
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                showMessage("Не удалось прочитать изображение. Выберите другое фото.", isError: true)
                RmHaptics.error()
                uploadingAvatar = false
                pickedPhoto = nil
                return
            }
            let uploadData: Data
            if let image = NSImage(data: data), let jpeg = rmJPEGData(from: image, compression: 0.86) {
                uploadData = jpeg
            } else {
                uploadData = data
            }
            do {
                _ = try await model.api.uploadAvatar(data: uploadData, filename: "avatar.jpg", mimeType: "image/jpeg")
                await model.refreshUser()
                reloadKey += 1
                showMessage("Фото профиля обновлено")
                RmHaptics.success()
            } catch {
                showMessage(error.localizedDescription, isError: true)
                RmHaptics.error()
            }
            uploadingAvatar = false
            pickedPhoto = nil
        }
    }

    private func deleteAvatar() {
        uploadingAvatar = true
        message = nil
        Task {
            do {
                try await model.api.deleteAvatar()
                await model.refreshUser()
                reloadKey += 1
                showMessage("Фото профиля удалено")
                RmHaptics.success()
            } catch {
                showMessage(error.localizedDescription, isError: true)
                RmHaptics.error()
            }
            uploadingAvatar = false
        }
    }

    private func saveProfile() {
        savingProfile = true
        message = nil
        Task {
            do {
                try await model.api.updateProfile(username: username, bio: bio)
                await model.refreshUser()
                reloadKey += 1
                showMessage("Профиль сохранён")
                RmHaptics.success()
            } catch {
                showMessage(error.localizedDescription, isError: true)
                RmHaptics.error()
            }
            savingProfile = false
        }
    }

    private func changePassword() {
        if nextPassword != confirmPassword {
            showMessage("Пароли не совпадают. Введите одинаковые пароли.", isError: true)
            return
        }
        if nextPassword.count < 6 {
            showMessage("Новый пароль должен содержать минимум 6 символов.", isError: true)
            return
        }
        savingPassword = true
        message = nil
        Task {
            do {
                try await model.api.changePassword(current: currentPassword, next: nextPassword)
                currentPassword = ""
                nextPassword = ""
                confirmPassword = ""
                showMessage("Пароль изменён")
                RmHaptics.success()
            } catch {
                showMessage(error.localizedDescription, isError: true)
                RmHaptics.error()
            }
            savingPassword = false
        }
    }

    private func sendVerifyCode() {
        sendingVerifyCode = true
        message = nil
        Task {
            do {
                let result = try await model.api.sendProfileVerificationCode()
                verifyCooldown = max(0, result.cooldown)
                verifyCodeSent = true
                verifyCode = ""
                let destination = result.email.isEmpty ? "почту" : result.email
                showMessage("Код отправлен на \(destination)")
                RmHaptics.success()
            } catch {
                showMessage(error.localizedDescription, isError: true)
                RmHaptics.error()
            }
            sendingVerifyCode = false
        }
    }

    private func verifyEmail() {
        verifyingEmail = true
        message = nil
        Task {
            do {
                try await model.api.verifyProfileEmail(code: verifyCode.trimmingCharacters(in: .whitespaces))
                await model.refreshUser()
                verifyCodeSent = false
                verifyCode = ""
                reloadKey += 1
                showMessage("Почта подтверждена")
                RmHaptics.success()
            } catch {
                showMessage(error.localizedDescription, isError: true)
                RmHaptics.error()
            }
            verifyingEmail = false
        }
    }

    private func logout() {
        profile = nil
        ratings = []
        myComments = []
        fieldsLoadedFor = -1
        username = ""
        bio = ""
        message = nil
        verifyCodeSent = false
        verifyCode = ""
        Task {
            await model.logout()
        }
    }
}

private struct RatingRow: View {
    let rating: TestHistoryItem

    var body: some View {
        HStack(spacing: 10) {
            CoverArt(url: rating.coverURL, cornerRadius: 8)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(rating.title.isEmpty ? "Трек #\(rating.trackId)" : rating.title)
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmText)
                    .lineLimit(1)
                Text(rating.artist)
                    .rmTypography(.footnote)
                    .foregroundColor(rmTextSub)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { index in
                    Circle()
                        .fill(index < rating.score ? rmAccentText : rmBorder)
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
