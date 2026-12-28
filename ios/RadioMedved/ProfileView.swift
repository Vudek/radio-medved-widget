import SwiftUI
import PhotosUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void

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
        List {
            if let message = message {
                Section {
                    Group {
                        if messageIsError {
                            ErrorBannerView(message: message)
                        } else {
                            SuccessBannerView(message: message)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            if let user = user {
                loggedInSections(user)
            } else if model.authLoading {
                Section {
                    LoadingView(text: "Проверяем сессию…")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                loggedOutSections
            }
        }
        .listStyle(.insetGrouped)
        .rmReadableListWidth(820)
        .navigationTitle("Профиль")
        .navigationBarTitleDisplayMode(.large)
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

    @ViewBuilder
    private var loggedOutSections: some View {
        Section {
            EmptyStateView(
                title: "Войдите в аккаунт",
                subtitle: "Сохраняйте любимые треки, настраивайте профиль и пишите комментарии.",
                systemImage: "person.crop.circle"
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        Section {
            PrimaryPillButton(title: "Войти", icon: "person.crop.circle") {
                model.requestAuth()
            }
            .listRowBackground(Color.clear)
        }
        Section {
            Button {
                navigate(.about)
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("О проекте и контакты")
                            .font(.body)
                            .foregroundColor(rmText)
                        Text("Правообладателям, контакты, поддержка")
                            .font(.footnote)
                            .foregroundColor(rmTextSub)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmTextMuted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func loggedInSections(_ authUser: User) -> some View {
        let displayUser = profile?.user ?? authUser
        Section {
            accountHeader(displayUser)
        }

        Section {
            NavigationLink(value: AppRoute.favorites) {
                statRow(
                    title: "Избранное",
                    systemImage: "heart.fill",
                    value: "\(profile?.stats.favorites ?? 0)"
                )
            }
            statRow(
                title: "Комментарии",
                systemImage: "bubble.left.fill",
                value: "\(profile?.stats.comments ?? 0)"
            )
            NavigationLink(value: AppRoute.test) {
                statRow(
                    title: "Оценки",
                    systemImage: "checkmark.seal.fill",
                    value: "\(ratings.count)"
                )
            }
        }

        Section {
            TextField(
                "Как к вам обращаться",
                text: Binding(get: { username }, set: { username = String($0.prefix(50)) })
            )
            .textInputAutocapitalization(.words)
            .textContentType(.nickname)
            TextField(
                "Пара слов о себе",
                text: Binding(get: { bio }, set: { bio = String($0.prefix(500)) }),
                axis: .vertical
            )
            .lineLimit(3...6)
            .textInputAutocapitalization(.sentences)
            PrimaryPillButton(
                title: "Сохранить изменения",
                isLoading: savingProfile,
                loadingTitle: "Сохраняем…",
                isEnabled: !savingProfile
            ) {
                saveProfile()
            }
            .listRowBackground(Color.clear)
        } header: {
            Text("Профиль")
        } footer: {
            Text("Имя и описание видны другим слушателям.")
        }

        Section {
            SecureField("Текущий пароль", text: $currentPassword)
                .textContentType(.password)
            SecureField("Новый пароль", text: $nextPassword)
                .textContentType(.newPassword)
            SecureField("Повторите новый пароль", text: $confirmPassword)
                .textContentType(.newPassword)
            PrimaryPillButton(
                title: "Сменить пароль",
                isLoading: savingPassword,
                loadingTitle: "Меняем…",
                isEnabled: !savingPassword && !currentPassword.isEmpty && !nextPassword.isEmpty
            ) {
                changePassword()
            }
            .listRowBackground(Color.clear)
        } header: {
            Text("Безопасность")
        } footer: {
            Text("Минимум 6 символов. Смена пароля нужна только при входе по паролю.")
        }

        Section("Подтверждение почты") {
            if displayUser.emailVerified {
                Label("Почта подтверждена", systemImage: "checkmark.seal.fill")
                    .font(.body.weight(.medium))
                    .foregroundColor(rmGreen)
            } else {
                Text("Подтвердите почту, чтобы завершить настройку аккаунта.")
                    .font(.subheadline)
                    .foregroundColor(rmTextSub)
                if verifyCodeSent {
                    TextField(
                        "6-значный код из письма",
                        text: Binding(
                            get: { verifyCode },
                            set: { verifyCode = String($0.filter { $0.isNumber }.prefix(6)) }
                        )
                    )
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .font(.title3.monospacedDigit())
                    PrimaryPillButton(
                        title: "Подтвердить",
                        isLoading: verifyingEmail,
                        loadingTitle: "Проверяем…",
                        isEnabled: verifyCode.count == 6 && !verifyingEmail
                    ) {
                        verifyEmail()
                    }
                    .listRowBackground(Color.clear)
                    if verifyCooldown > 0 {
                        Text("Повторно отправить код можно через \(verifyCooldown) с")
                            .font(.footnote)
                            .foregroundColor(rmTextSub)
                    } else {
                        Button("Отправить код ещё раз") {
                            sendVerifyCode()
                        }
                        .font(.subheadline.weight(.semibold))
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
                    .listRowBackground(Color.clear)
                }
            }
        }

        if !ratings.isEmpty {
            Section("Оценки") {
                ForEach(ratings) { rating in
                    NavigationLink(value: AppRoute.track(rating.trackId)) {
                        RatingRow(rating: rating)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(rating.title.isEmpty ? "Трек #\(rating.trackId)" : rating.title)
                    .accessibilityValue("Оценка \(rating.score) из 5")
                }
            }
        }

        if !myComments.isEmpty {
            Section("Комментарии") {
                ForEach(myComments) { comment in
                    NavigationLink(value: AppRoute.track(comment.trackId)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(comment.title.isEmpty ? "Трек" : comment.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(rmText)
                                    .lineLimit(2)
                                if comment.isHidden {
                                    Text("Скрыт")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(rmLiveText)
                                }
                            }
                            Text(comment.body)
                                .font(.subheadline)
                                .foregroundColor(rmTextSub)
                                .lineLimit(3)
                            Text(formatDateTime(comment.createdAt))
                                .font(.caption)
                                .foregroundColor(rmTextSub)
                        }
                        .padding(.vertical, 2)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(comment.title.isEmpty ? "Трек" : comment.title): \(comment.body)\(comment.isHidden ? ", скрыт" : "")")
                }
            }
        }

        Section {
            Button(role: .destructive) {
                logout()
            } label: {
                Label("Выйти из аккаунта", systemImage: "rectangle.portrait.and.arrow.right")
                    .font(.body.weight(.medium))
                    .frame(minHeight: 44)
            }
        }
    }

    private func statRow(title: String, systemImage: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title)
                .font(.body)
                .foregroundColor(rmText)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(rmTextSub)
        }
        .frame(minHeight: 44)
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
                HStack(alignment: .center, spacing: 14) {
                    avatarView(user)
                    accountInfoView(user)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func avatarView(_ user: User) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(rmFieldFill)
            if let avatar = user.avatarURL, !avatar.isEmpty {
                CoverArt(url: avatar, cornerRadius: 20)
            } else {
                Text(String(user.displayName.prefix(1)).uppercased())
                    .font(rmFont(28, .heavy))
                    .foregroundColor(rmAccentText)
            }
        }
        .frame(width: 72, height: 72)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(rmBorder, lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func accountInfoView(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(user.displayName)
                    .font(.title3.weight(.semibold))
                    .foregroundColor(rmText)
                    .lineLimit(2)
                if user.emailVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.subheadline)
                        .foregroundColor(rmGreen)
                        .accessibilityLabel("Почта подтверждена")
                }
            }
            Text(user.email)
                .font(.subheadline)
                .foregroundColor(rmTextSub)
                .lineLimit(2)
            if let bio = user.bio, !bio.isEmpty {
                Text(bio)
                    .font(.footnote)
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
                HStack(spacing: 8) {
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
            Label(uploadingAvatar ? "Загрузка…" : "Изменить фото", systemImage: "photo")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmText)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Capsule().fill(rmFieldFill))
        }
        .disabled(uploadingAvatar)
    }

    private var deleteAvatarButton: some View {
        Button {
            showDeleteAvatarAlert = true
        } label: {
            Label("Удалить", systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmLiveText)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(uploadingAvatar)
        .accessibilityLabel("Удалить фото профиля")
    }

    private func hasAvatar(_ user: User) -> Bool {
        if let avatar = user.avatarURL, !avatar.isEmpty { return true }
        return false
    }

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
            if let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.86) {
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
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmText)
                    .lineLimit(1)
                Text(rating.artist)
                    .font(.footnote)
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
        .padding(.vertical, 2)
    }
}
