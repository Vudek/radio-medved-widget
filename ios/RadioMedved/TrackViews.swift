import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (AppRoute) -> Void

    @State private var query = ""
    @State private var results: [TrackItem] = []
    @State private var loading = false
    @State private var error: String?
    @State private var searched = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Поиск", subtitle: "Найди любой трек")
                RmTextField(
                    placeholder: "Название трека или исполнитель...",
                    text: $query,
                    leadingSystemImage: "magnifyingglass",
                    trailing: query.isEmpty ? nil : AnyView(
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(rmTextSub)
                        }
                        .buttonStyle(.plain)
                    )
                )
                .padding(.horizontal, 16)
                VStack(spacing: 8) {
                    if let error = error {
                        ErrorBannerView(message: error)
                    }
                    if loading {
                        LoadingView(text: "Ищем треки...")
                    } else if !searched && query.trimmingCharacters(in: .whitespaces).count < 2 {
                        EmptyStateView(
                            title: "Найди любой трек, звучавший на Радио Medved",
                            subtitle: "Введи хотя бы 2 символа названия или исполнителя.",
                            systemImage: "magnifyingglass"
                        )
                    } else if searched && results.isEmpty && error == nil {
                        EmptyStateView(
                            title: "Ничего не найдено",
                            subtitle: "Попробуйте изменить запрос.",
                            systemImage: "magnifyingglass"
                        )
                    }
                    if !loading && !results.isEmpty {
                        Text("Найдено: \(results.count)")
                            .font(rmFont(11, .semibold))
                            .foregroundColor(rmTextSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                    ForEach(results) { track in
                        MediaRow(
                            title: track.title,
                            subtitle: track.artist,
                            coverURL: track.coverURL,
                            onTap: { navigate(.track(track.id)) },
                            trailing: AnyView(
                                Button {
                                    player.playTrack(track)
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(rmOrange)
                                        .frame(width: 34, height: 34)
                                }
                                .buttonStyle(.plain)
                            )
                        )
                        .padding(.horizontal, 10)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            if text.count < 2 {
                results = []
                searched = false
                loading = false
                error = nil
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            loading = true
            error = nil
            do {
                let loaded = try await model.api.searchTracks(text)
                if !Task.isCancelled {
                    results = loaded
                    searched = true
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    self.searched = true
                    self.results = []
                }
            }
            loading = false
        }
    }
}

struct TrackDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let trackId: Int
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void

    @State private var details: TrackDetails?
    @State private var comments: [CommentItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var commentText = ""
    @State private var posting = false
    @State private var commentError: String?
    @State private var commentSuccess: String?
    @State private var commentToDelete: CommentItem?

    private var track: TrackItem? { details?.track }
    private var isFavorite: Bool { model.favorites.contains(trackId) }
    private var isThisPreview: Bool {
        guard let track = track else { return false }
        return player.current?.kind == .preview &&
            player.current?.title == track.title &&
            player.current?.artist == track.artist
    }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [rmOrange.opacity(0.32), rmOrange.opacity(0.05), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 340)
            .ignoresSafeArea(edges: .top)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ScreenHeader(title: "", onBack: onBack) {
                        if let track = track {
                            ShareLink(item: "\(track.artist) — \(track.title) | Radio Medved\nhttps://www.radiomedved.ru/track/\(track.id)") {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 38, height: 38)
                            }
                        }
                    }
                    if loading {
                        LoadingView(text: "Загружаем трек...")
                    }
                    if let error = error, !loading {
                        VStack(spacing: 10) {
                            EmptyStateView(
                                title: "Трек не найден",
                                subtitle: "Возможно, он был удалён или скрыт.",
                                systemImage: "music.note"
                            )
                            ErrorBannerView(message: error)
                                .padding(.horizontal, 16)
                            PrimaryPillButton(title: "На главную", action: onBack)
                                .padding(.horizontal, 40)
                        }
                    }
                    if let track = track {
                        trackContent(track)
                        commentsContent
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .task(id: trackId) {
            loading = true
            error = nil
            do {
                let loaded = try await model.api.trackDetails(id: trackId)
                details = loaded
                comments = loaded?.comments ?? []
                if loaded == nil { error = "Трек не найден" }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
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
            Text("Это действие нельзя отменить.")
        }
    }

    private func trackContent(_ track: TrackItem) -> some View {
        VStack(spacing: 0) {
            CoverArt(url: track.coverURL, cornerRadius: 24)
                .frame(width: 200, height: 200)
            Spacer().frame(height: 16)
            Text(track.title)
                .font(rmFont(26, .heavy))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            Spacer().frame(height: 5)
            Text(track.artist)
                .font(rmFont(15, .semibold))
                .foregroundColor(rmTextSub)
            Spacer().frame(height: 8)
            Text("♥ \(track.likeCount) · ▶ \(formatCount(track.playCount))")
                .font(rmFont(11, .regular))
                .foregroundColor(rmTextSub)
            Spacer().frame(height: 16)
            HStack(spacing: 10) {
                PrimaryPillButton(
                    title: isThisPreview && player.isPlaying ? "Пауза" : "Слушать превью",
                    icon: isThisPreview && player.isPlaying ? "pause.fill" : "play.fill",
                    isLoading: isThisPreview && player.isBuffering
                ) {
                    if isThisPreview {
                        player.togglePlayPause()
                    } else {
                        player.playTrack(track)
                    }
                }
                SecondaryPillButton(
                    title: isFavorite ? "В избранном" : "В избранное",
                    icon: isFavorite ? "heart.fill" : "heart"
                ) {
                    if model.user == nil {
                        model.requestAuth()
                    } else {
                        Task { _ = try? await model.toggleFavorite(trackId: trackId) }
                    }
                }
            }
            .padding(.horizontal, 18)
            if let links = details?.links, !links.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(links) { link in
                            ExternalLinkChip(link: link)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .padding(.top, 16)
            }
        }
        .padding(.top, 2)
    }

    private var commentsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.settings.commentsEnabled {
                SectionTitle(title: "Комментарии (\(comments.count))")
                if comments.isEmpty {
                    Text("Пока нет комментариев — будь первым")
                        .font(rmFont(12, .regular))
                        .foregroundColor(rmTextSub)
                        .padding(.vertical, 8)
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
                    SecondaryPillButton(title: "Войти, чтобы оставить комментарий") {
                        model.requestAuth()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    TextField("Напиши, что думаешь о треке...", text: $commentText, axis: .vertical)
                        .font(rmFont(14, .regular))
                        .foregroundColor(.white)
                        .lineLimit(2...4)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.32)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.10), lineWidth: 1))
                    PrimaryPillButton(
                        title: "Отправить",
                        icon: "paperplane.fill",
                        isLoading: posting,
                        isEnabled: !commentText.trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        postComment()
                    }
                }
            } else {
                Text("Комментарии отключены")
                    .font(rmFont(12, .regular))
                    .foregroundColor(rmTextSub)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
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
                }
            } catch {
                commentError = error.localizedDescription
            }
            posting = false
        }
    }

    private func likeComment(_ comment: CommentItem) {
        if model.user == nil {
            model.requestAuth()
            return
        }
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
            } catch {
                commentError = error.localizedDescription
            }
        }
    }

    private func deleteComment(_ comment: CommentItem) {
        Task {
            do {
                try await model.api.deleteComment(trackId: trackId, commentId: comment.id)
                comments.removeAll(where: { $0.id == comment.id })
            } catch {
                commentError = error.localizedDescription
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
                    .frame(width: 7, height: 7)
                Text(link.name)
                    .font(rmFont(11, .semibold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(rmBgElev))
            .overlay(Capsule().stroke(rmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct CommentCardView: View {
    let comment: CommentItem
    let canDelete: Bool
    let onLike: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Text(String(comment.username.prefix(1)).uppercased())
                    .font(rmFont(14, .heavy))
                    .foregroundColor(rmOrange)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(rmOrange.opacity(0.18)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(comment.username)
                        .font(rmFont(12, .bold))
                        .foregroundColor(.white)
                    Text(formatDateTime(comment.createdAt))
                        .font(rmFont(10, .regular))
                        .foregroundColor(rmTextSub.opacity(0.7))
                }
                Spacer()
                if canDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(rmLive)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(comment.body)
                .font(rmFont(13, .regular))
                .foregroundColor(.white.opacity(0.88))
                .lineSpacing(2)
            HStack {
                Spacer()
                Button(action: onLike) {
                    HStack(spacing: 4) {
                        Image(systemName: comment.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 11, weight: .semibold))
                        Text("\(comment.likesCount)")
                            .font(rmFont(11, .bold))
                    }
                    .foregroundColor(comment.isLiked ? rmLive : rmTextSub)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(comment.isLiked ? rmLive.opacity(0.15) : Color.white.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(rmBorder, lineWidth: 1))
    }
}

struct FavoritesView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void

    @State private var items: [TrackItem] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Избранное", subtitle: "Плейлист", onBack: onBack)
                if model.user == nil {
                    EmptyStateView(
                        title: "Избранное",
                        subtitle: "Войдите, чтобы видеть избранные треки и слушать их одной кнопкой.",
                        systemImage: "heart.fill"
                    )
                    PrimaryPillButton(title: "Войти") {
                        model.requestAuth()
                    }
                    .padding(.horizontal, 40)
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 78, height: 78)
                            .background(RoundedRectangle(cornerRadius: 18).fill(rmOrange))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Плейлист")
                                .font(rmFont(11, .bold))
                                .foregroundColor(rmTextSub)
                            Text("Избранное")
                                .font(rmFont(26, .heavy))
                                .foregroundColor(.white)
                            Text("\(items.count) треков")
                                .font(rmFont(12, .regular))
                                .foregroundColor(rmTextSub)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    if let error = error {
                        ErrorBannerView(message: error)
                            .padding(.horizontal, 16)
                    }
                    if loading {
                        LoadingView(text: "Загружаем избранное...")
                    } else if items.isEmpty && error == nil {
                        EmptyStateView(
                            title: "Пока пусто",
                            subtitle: "Добавляйте треки в избранное со страницы трека.",
                            systemImage: "heart.fill"
                        )
                    }
                    ForEach(items) { track in
                        MediaRow(
                            title: track.title,
                            subtitle: track.artist,
                            coverURL: track.coverURL,
                            onTap: { navigate(.track(track.id)) },
                            trailing: AnyView(
                                HStack(spacing: 4) {
                                    Button {
                                        player.playTrack(track)
                                    } label: {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(rmOrange)
                                            .frame(width: 32, height: 32)
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        Task {
                                            if (try? await model.toggleFavorite(trackId: track.id)) != nil {
                                                items.removeAll(where: { $0.id == track.id })
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(rmLive)
                                            .frame(width: 32, height: 32)
                                    }
                                    .buttonStyle(.plain)
                                }
                            )
                        )
                        .padding(.horizontal, 10)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(model.user?.id ?? -1)-\(model.favorites.count)") {
            guard model.user != nil else {
                items = []
                return
            }
            loading = true
            error = nil
            do {
                items = try await model.api.favorites()
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
        }
    }
}
