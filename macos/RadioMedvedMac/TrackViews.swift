import SwiftUI

// MARK: - Search

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (WidgetRoute) -> Void

    @State private var query = ""
    @State private var results: [TrackItem] = []
    @State private var loading = false
    @State private var error: String?
    @State private var searched = false
    @State private var actionError: String?
    @State private var reloadToken = 0

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RmSearchField(placeholder: "Треки и исполнители", text: $query)

                if let actionError = actionError {
                    ErrorBannerView(message: actionError)
                }

                if trimmedQuery.count < 2 {
                    EmptyStateView(
                        title: "Поиск по эфиру",
                        subtitle: "Введите название трека или исполнителя — покажем, что звучало на Radio Medved.",
                        systemImage: "magnifyingglass"
                    )
                    .rmCard(padding: 8)
                } else if loading {
                    LoadingView(text: "Ищем треки…")
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                            reloadToken += 1
                            RmHaptics.selection()
                        }
                    }
                } else if searched && results.isEmpty {
                    EmptyStateView(
                        title: "Ничего не найдено",
                        subtitle: "Проверьте написание или попробуйте другой запрос.",
                        systemImage: "magnifyingglass"
                    )
                    .rmCard(padding: 8)
                } else if !results.isEmpty {
                    RmListCard {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, track in
                            MediaRow(
                                title: track.title,
                                subtitle: track.artist,
                                coverURL: track.coverURL,
                                onTap: { navigate(.track(track.id)) },
                                trailing: AnyView(
                                    RmIconButton(
                                        systemName: "play.fill",
                                        accessibilityLabel: "Слушать \(track.title)",
                                        tint: rmAccentText
                                    ) {
                                        playTrack(track)
                                    }
                                ),
                                showsDisclosure: true
                            )
                            .padding(.horizontal, 8)
                            if index < results.count - 1 {
                                RmDivider(leading: 56)
                            }
                        }
                    }
                    RmFootnote(text: "Найдено: \(results.count)")
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(query)-\(reloadToken)") {
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            actionError = nil
            if text.count < 2 {
                results = []
                searched = false
                loading = false
                error = nil
                return
            }
            loading = true
            error = nil
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            do {
                let loaded = try await model.api.searchTracks(text)
                if !Task.isCancelled {
                    results = loaded
                    searched = true
                    loading = false
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    self.searched = true
                    self.results = []
                    self.loading = false
                }
            }
        }
    }

    private func playTrack(_ track: TrackItem) {
        actionError = nil
        player.playTrack(track)
        RmHaptics.impact(.light)
    }
}

// MARK: - Track detail

struct TrackDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let trackId: Int
    let navigate: (WidgetRoute) -> Void

    @State private var details: TrackDetails?
    @State private var comments: [CommentItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reloadToken = 0
    @State private var actionError: String?
    @State private var commentText = ""
    @State private var posting = false
    @State private var commentError: String?
    @State private var commentSuccess: String?
    @State private var commentToDelete: CommentItem?

    private var track: TrackItem? { details?.track }
    private var isFavorite: Bool { model.favorites.contains(trackId) }
    private var isThisPreview: Bool {
        player.current?.kind == .preview && player.current?.mediaId == "preview:track:\(trackId)"
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if loading {
                    LoadingView(text: "Загружаем трек…")
                }
                if let error = error, !loading {
                    VStack(spacing: 10) {
                        EmptyStateView(
                            title: "Трек не найден",
                            subtitle: "Возможно, он был удалён или скрыт.",
                            systemImage: "music.note"
                        )
                        ErrorBannerView(message: error)
                        PrimaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                            reloadToken += 1
                        }
                        .frame(maxWidth: 280)
                    }
                    .frame(maxWidth: .infinity)
                    .rmCard(padding: 10)
                }
                if let track = track {
                    trackContent(track)
                    commentsContent
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(trackId)-\(reloadToken)") {
            await loadTrack()
        }
        .alert(
            "Удалить комментарий?",
            isPresented: Binding(
                get: { commentToDelete != nil },
                set: { if !$0 { commentToDelete = nil } }
            )
        ) {
            Button("Удалить", role: .destructive) {
                if let target = commentToDelete {
                    commentToDelete = nil
                    deleteComment(target)
                }
            }
            Button("Отмена", role: .cancel) { commentToDelete = nil }
        } message: {
            Text("Комментарий исчезнет без возможности восстановления.")
        }
    }

    private func trackContent(_ track: TrackItem) -> some View {
        VStack(spacing: 10) {
            CoverArt(url: track.coverURL, cornerRadius: 24)
                .frame(width: 188, height: 188)
            Text(track.title)
                .font(rmFont(24, .heavy))
                .foregroundColor(rmText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(track.artist)
                .rmTypography(.subheadline, weight: .semibold)
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Label("\(track.likeCount)", systemImage: "heart")
                Label(formatCount(track.playCount), systemImage: "play.fill")
            }
            .rmTypography(.footnote)
            .foregroundColor(rmTextSub)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(track.likeCount) отметок «Нравится», \(track.playCount) прослушиваний")
            if let actionError = actionError {
                ErrorBannerView(message: actionError)
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    previewButton(track)
                    favoriteButton(track)
                }
            } else {
                HStack(spacing: 10) {
                    previewButton(track)
                    favoriteButton(track)
                }
            }
            if let url = URL(string: "https://www.radiomedved.ru/track/\(track.id)") {
                ShareLink(
                    item: url,
                    subject: Text(track.title),
                    message: Text("\(track.artist) — \(track.title) | Radio Medved")
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Поделиться треком")
                            .rmTypography(.subheadline, weight: .semibold)
                    }
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поделиться треком")
            }
            if let links = details?.links, !links.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(links) { link in
                            ExternalLinkChip(link: link)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    private func previewButton(_ track: TrackItem) -> some View {
        PrimaryPillButton(
            title: isThisPreview && player.isPlaying ? "Пауза" : "Слушать превью",
            icon: isThisPreview && player.isPlaying ? "pause.fill" : "play.fill",
            isLoading: isThisPreview && player.isBuffering
        ) {
            actionError = nil
            if isThisPreview {
                player.togglePlayPause()
            } else {
                player.playTrack(track)
                RmHaptics.impact(.light)
            }
        }
    }

    private func favoriteButton(_ track: TrackItem) -> some View {
        SecondaryPillButton(
            title: isFavorite ? "В избранном" : "В избранное",
            icon: isFavorite ? "heart.fill" : "heart"
        ) {
            toggleFavorite(track.id)
        }
        .accessibilityLabel(isFavorite ? "Убрать трек из избранного" : "Добавить трек в избранное")
    }

    private var commentsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.settings.commentsEnabled {
                SectionTitle(title: "Комментарии (\(comments.count))")
                if comments.isEmpty {
                    Text("Пока нет комментариев. Напишите первым.")
                        .rmTypography(.subheadline)
                        .foregroundColor(rmTextSub)
                        .padding(.vertical, 4)
                }
                ForEach(comments) { comment in
                    CommentCardView(
                        comment: comment,
                        canDelete: model.user != nil && (model.user?.id == comment.userId || model.user?.role == "admin"),
                        onLike: { likeComment(comment) },
                        onDelete: { commentToDelete = comment }
                    )
                }
                ErrorBannerView(message: commentError)
                SuccessBannerView(message: commentSuccess)
                if model.user == nil {
                    SecondaryPillButton(title: "Войти, чтобы оставить комментарий", icon: "person.crop.circle") {
                        model.requestAuth()
                    }
                } else {
                    VStack(alignment: .trailing, spacing: 8) {
                        TextField("Поделитесь впечатлением о треке…", text: $commentText, axis: .vertical)
                            .textFieldStyle(.plain)
                            .rmTypography(.body)
                            .foregroundColor(rmText)
                            .lineLimit(3...6)
                            .rmField(minHeight: 72)
                            .accessibilityLabel("Комментарий к треку")
                        PrimaryPillButton(
                            title: "Отправить",
                            icon: "paperplane.fill",
                            isLoading: posting,
                            loadingTitle: "Отправляем…",
                            isEnabled: !commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            postComment()
                        }
                    }
                }
            } else {
                Text("Комментарии отключены")
                    .rmTypography(.subheadline)
                    .foregroundColor(rmTextSub)
            }
        }
    }

    private func loadTrack() async {
        loading = true
        error = nil
        actionError = nil
        do {
            let loaded = try await model.api.trackDetails(id: trackId)
            if !Task.isCancelled {
                details = loaded
                comments = loaded?.comments ?? []
                if loaded == nil { error = "Трек не найден" }
                loading = false
            }
        } catch {
            if !Task.isCancelled {
                self.error = error.localizedDescription
                loading = false
            }
        }
    }

    private func toggleFavorite(_ trackId: Int) {
        if model.user == nil {
            model.requestAuth()
            return
        }
        actionError = nil
        Task {
            do {
                let favorited = try await model.toggleFavorite(trackId: trackId)
                if favorited {
                    RmHaptics.success()
                } else {
                    RmHaptics.selection()
                }
            } catch {
                actionError = error.localizedDescription
                RmHaptics.error()
            }
        }
    }

    private func postComment() {
        let body = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { return }
        posting = true
        commentError = nil
        commentSuccess = nil
        Task {
            do {
                let result = try await model.api.postComment(trackId: trackId, body: body)
                if result.autoHidden {
                    commentSuccess = "Комментарий отправлен на проверку модератором"
                } else if let comment = result.comment {
                    comments.insert(comment, at: 0)
                    commentText = ""
                    commentSuccess = "Комментарий опубликован"
                }
                RmHaptics.success()
            } catch {
                commentError = error.localizedDescription
                RmHaptics.error()
            }
            posting = false
        }
    }

    private func likeComment(_ comment: CommentItem) {
        if model.user == nil {
            model.requestAuth()
            return
        }
        commentError = nil
        Task {
            do {
                let result = try await model.api.likeComment(trackId: trackId, commentId: comment.id)
                if let index = comments.firstIndex(where: { $0.id == comment.id }) {
                    let old = comments[index]
                    comments[index] = CommentItem(
                        id: old.id,
                        userId: old.userId,
                        username: old.username,
                        body: old.body,
                        createdAt: old.createdAt,
                        likesCount: result.likesCount,
                        isLiked: result.liked,
                        avatarURL: old.avatarURL
                    )
                }
                RmHaptics.selection()
            } catch {
                commentError = error.localizedDescription
                RmHaptics.error()
            }
        }
    }

    private func deleteComment(_ comment: CommentItem) {
        commentError = nil
        commentSuccess = nil
        Task {
            do {
                try await model.api.deleteComment(trackId: trackId, commentId: comment.id)
                comments.removeAll(where: { $0.id == comment.id })
                commentSuccess = "Комментарий удалён"
                RmHaptics.success()
            } catch {
                commentError = error.localizedDescription
                RmHaptics.error()
            }
        }
    }
}

private struct ExternalLinkChip: View {
    let link: ExternalLink

    var body: some View {
        Button {
            openExternalURL(link.url)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hex: link.color))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(link.name)
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: RmMetrics.touch)
            .background(Capsule().fill(rmFieldFill))
            .overlay(Capsule().stroke(rmBorder, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel("Открыть \(link.name)")
    }
}

private struct CommentCardView: View {
    let comment: CommentItem
    let canDelete: Bool
    let onLike: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text(String(comment.username.prefix(1)).uppercased())
                    .rmTypography(.subheadline, weight: .bold)
                    .foregroundColor(rmAccentText)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(rmFieldFill))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(comment.username)
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmText)
                    Text(formatDateTime(comment.createdAt))
                        .rmTypography(.caption)
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                if canDelete {
                    RmIconButton(
                        systemName: "trash",
                        accessibilityLabel: "Удалить комментарий",
                        size: 14,
                        tint: rmLiveText
                    ) {
                        onDelete()
                    }
                }
            }
            Text(comment.body)
                .rmTypography(.body)
                .foregroundColor(rmText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(action: onLike) {
                    HStack(spacing: 5) {
                        Image(systemName: comment.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(comment.likesCount)")
                            .rmTypography(.footnote, weight: .semibold, monospacedDigits: true)
                    }
                    .foregroundColor(comment.isLiked ? rmLiveText : rmTextSub)
                    .padding(.horizontal, 10)
                    .frame(minHeight: RmMetrics.touch)
                    .background(Capsule().fill(comment.isLiked ? rmLive.opacity(0.12) : rmFieldFill))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(comment.isLiked ? "Убрать отметку «Нравится»" : "Отметить «Нравится»")
                .accessibilityValue("\(comment.likesCount)")
                .accessibilityAddTraits(comment.isLiked ? .isSelected : [])
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(rmBorder, lineWidth: 1))
    }
}

// MARK: - Favorites

struct FavoritesView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (WidgetRoute) -> Void

    @State private var items: [TrackItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var actionError: String?
    @State private var reloadToken = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if model.user == nil {
                    VStack(spacing: 12) {
                        EmptyStateView(
                            title: "Избранное",
                            subtitle: "Войдите, чтобы сохранять треки и слушать их с одной кнопки.",
                            systemImage: "heart.fill"
                        )
                        PrimaryPillButton(title: "Войти", icon: "person.crop.circle") {
                            model.requestAuth()
                        }
                    }
                    .rmCard(padding: 12)
                } else {
                    if let actionError = actionError {
                        ErrorBannerView(message: actionError)
                    }
                    if loading {
                        LoadingView(text: "Загружаем избранное…")
                    } else if let error = error {
                        VStack(alignment: .leading, spacing: 10) {
                            ErrorBannerView(message: error)
                            SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                                reloadToken += 1
                                RmHaptics.selection()
                            }
                        }
                    } else if items.isEmpty {
                        EmptyStateView(
                            title: "В избранном пока пусто",
                            subtitle: "Отмечайте треки сердечком на странице трека — они появятся здесь.",
                            systemImage: "heart.fill"
                        )
                        .rmCard(padding: 8)
                    } else {
                        RmListCard {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                                MediaRow(
                                    title: track.title,
                                    subtitle: track.artist,
                                    coverURL: track.coverURL,
                                    onTap: { navigate(.track(track.id)) },
                                    trailing: AnyView(
                                        HStack(spacing: 0) {
                                            RmIconButton(
                                                systemName: "play.fill",
                                                accessibilityLabel: "Слушать \(track.title)",
                                                tint: rmAccentText
                                            ) {
                                                player.playTrack(track)
                                                RmHaptics.impact(.light)
                                            }
                                            RmIconButton(
                                                systemName: "heart.fill",
                                                accessibilityLabel: "Убрать \(track.title) из избранного",
                                                tint: rmLiveText
                                            ) {
                                                removeFavorite(track)
                                            }
                                        }
                                    )
                                )
                                .padding(.horizontal, 8)
                                if index < items.count - 1 {
                                    RmDivider(leading: 56)
                                }
                            }
                        }
                        RmFootnote(text: rmCount(items.count, "трек", "трека", "треков"))
                    }
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(model.user?.id ?? -1)-\(model.favorites.count)-\(reloadToken)") {
            await load()
        }
    }

    private func load() async {
        guard model.user != nil else {
            items = []
            loading = false
            error = nil
            actionError = nil
            return
        }
        loading = true
        error = nil
        actionError = nil
        do {
            let loaded = try await model.api.favorites()
            if !Task.isCancelled {
                items = loaded
                loading = false
            }
        } catch {
            if !Task.isCancelled {
                self.error = error.localizedDescription
                loading = false
            }
        }
    }

    private func removeFavorite(_ track: TrackItem) {
        actionError = nil
        Task {
            do {
                let favorited = try await model.toggleFavorite(trackId: track.id)
                if !favorited {
                    items.removeAll(where: { $0.id == track.id })
                    RmHaptics.selection()
                }
            } catch {
                actionError = error.localizedDescription
                RmHaptics.error()
            }
        }
    }
}
