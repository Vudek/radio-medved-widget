import SwiftUI

private struct VerdictOption: Identifiable {
    let id: String
    let label: String
    let color: Color
}

private let verdicts: [VerdictOption] = [
    VerdictOption(id: "love", label: "Люблю", color: rmLive),
    VerdictOption(id: "like", label: "Нравится", color: rmOrange),
    VerdictOption(id: "neutral", label: "Норм", color: .white),
    VerdictOption(id: "tired", label: "Надоел", color: Color(hex: "#999999")),
    VerdictOption(id: "unknown", label: "Не знаю", color: Color(hex: "#777777")),
]

struct TestView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void
    let selectTab: (AppTab) -> Void

    @State private var eligibility: TestEligibility?
    @State private var loadingEligibility = false
    @State private var eligibilityError: String?
    @State private var session: TestSession?
    @State private var currentIndex = 0
    @State private var score = 0
    @State private var verdict: String?
    @State private var submitting = false
    @State private var starting = false
    @State private var finished = false
    @State private var error: String?

    private var currentTrack: TestTrack? {
        guard let session = session, session.tracks.indices.contains(currentIndex) else { return nil }
        return session.tracks[currentIndex]
    }

    private var previewMediaId: String? {
        guard let track = currentTrack, let session = session else { return nil }
        return "preview:test:\(session.sessionId):\(track.id)"
    }

    private var isPreviewPlaying: Bool {
        guard let mediaId = previewMediaId else { return false }
        return player.current?.mediaId == mediaId
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Тест треков", subtitle: "Оцени треки", onBack: onBack)
                if model.user == nil {
                    EmptyStateView(
                        title: "Тест треков",
                        subtitle: "Помоги составить лучший плейлист — оцени короткие фрагменты треков. Доступно после входа.",
                        systemImage: "music.note.list"
                    )
                    PrimaryPillButton(title: "Войти и начать") {
                        model.requestAuth()
                    }
                    .padding(.horizontal, 40)
                } else if !model.settings.testActive {
                    EmptyStateView(
                        title: "Тест треков сейчас отключён",
                        subtitle: "Раздел появится, когда редакция включит тест. Следите за анонсами в Telegram.",
                        systemImage: "music.note.list"
                    )
                } else if finished {
                    finishedCard
                } else if let session = session {
                    if let track = currentTrack {
                        questionCard(session: session, track: track)
                    } else {
                        EmptyStateView(title: "Нет треков для оценки", subtitle: "Попробуйте начать тест позже.")
                    }
                } else {
                    introSection
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(model.user?.id ?? -1)-\(model.settings.testActive)") {
            guard model.user != nil else {
                eligibility = nil
                return
            }
            loadingEligibility = true
            eligibilityError = nil
            do {
                eligibility = try await model.api.testEligibility()
            } catch {
                if !Task.isCancelled { eligibilityError = error.localizedDescription }
            }
            loadingEligibility = false
        }
        .task(id: currentTrack?.id) {
            guard let track = currentTrack, let mediaId = previewMediaId, let url = track.clipURL else { return }
            player.playPreview(
                url: url,
                title: track.title,
                artist: track.artist,
                artworkURL: track.coverURL,
                mediaId: mediaId
            )
        }
        .onDisappear {
            if player.current?.mediaId?.hasPrefix("preview:test:") == true {
                player.stop()
            }
        }
    }

    private var introSection: some View {
        VStack(spacing: 12) {
            if loadingEligibility {
                LoadingView(text: "Проверяем доступ...")
            } else if let eligibility = eligibility, !eligibility.allowed {
                EmptyStateView(
                    title: "Тест уже пройден",
                    subtitle: "Спасибо за оценки — они помогают редактору эфира. Посмотреть их можно в профиле.",
                    systemImage: "checkmark.seal.fill"
                )
                PrimaryPillButton(title: "Мои оценки") {
                    selectTab(.profile)
                }
            } else {
                ErrorBannerView(message: eligibilityError)
                    .padding(.horizontal, 16)
                VStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(rmOrange)
                    Text("Послушай несколько коротких фрагментов")
                        .font(rmFont(16, .bold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Text("Для каждого трека поставь оценку от 1 до 5 и выбери реакцию. Результаты помогут редактору эфира.")
                        .font(rmFont(13, .regular))
                        .foregroundColor(rmTextSub)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                    ErrorBannerView(message: error)
                    PrimaryPillButton(title: starting ? "Загрузка..." : "Начать", isLoading: starting) {
                        startTest()
                    }
                }
                .glassCard(padding: 20)
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }
        }
    }

    private var finishedCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(rmOrange)
                .frame(width: 64, height: 64)
                .background(Circle().fill(rmOrange.opacity(0.15)))
            Text("Спасибо!")
                .font(rmFont(24, .heavy))
                .foregroundColor(rmOrange)
            Text("Твои оценки сохранены")
                .font(rmFont(13, .regular))
                .foregroundColor(rmTextSub)
            HStack(spacing: 10) {
                SecondaryPillButton(title: "Мои оценки") { selectTab(.profile) }
                PrimaryPillButton(title: "На главную") { onBack() }
            }
        }
        .frame(maxWidth: .infinity)
        .glassCard(padding: 22)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func questionCard(session: TestSession, track: TestTrack) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Трек \(currentIndex + 1) из \(session.tracks.count)")
                    .font(rmFont(12, .semibold))
                    .foregroundColor(rmTextSub)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1))
                        Capsule()
                            .fill(rmOrange)
                            .frame(width: proxy.size.width * CGFloat(currentIndex + 1) / CGFloat(max(session.tracks.count, 1)))
                    }
                }
                .frame(height: 4)
            }
            ErrorBannerView(message: error)
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    CoverArt(url: track.coverURL, cornerRadius: 18)
                    Color.black.opacity(0.35)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    if isPreviewPlaying && player.isBuffering {
                        ProgressView().tint(rmOrange).scaleEffect(1.1)
                    } else {
                        Image(systemName: isPreviewPlaying && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundColor(.white)
                    }
                    if isPreviewPlaying && player.duration > 0 {
                        VStack {
                            Spacer()
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Color.white.opacity(0.2)
                                    rmOrange.frame(width: proxy.size.width * min(max(player.position / player.duration, 0), 1))
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                }
                .frame(width: 148, height: 148)
                .contentShape(Rectangle())
                .onTapGesture { player.togglePlayPause() }

                VStack(alignment: .leading, spacing: 6) {
                    Text(track.title)
                        .font(rmFont(20, .heavy))
                        .foregroundColor(.white)
                        .lineLimit(3)
                    Text(track.artist)
                        .font(rmFont(13, .semibold))
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    Text("Оценка *")
                        .font(rmFont(11, .semibold))
                        .foregroundColor(rmTextSub)
                    HStack(spacing: 4) {
                        ForEach(1..<6, id: \.self) { value in
                            Button {
                                score = value
                            } label: {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(value <= score ? .black : Color.white.opacity(0.4))
                                    .frame(width: 32, height: 32)
                                    .background(Circle().fill(value <= score ? rmOrange : Color.white.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Реакция *")
                    .font(rmFont(12, .semibold))
                    .foregroundColor(rmTextSub)
                HStack(spacing: 6) {
                    ForEach(verdicts) { option in
                        let selected = verdict == option.id
                        Button {
                            verdict = option.id
                        } label: {
                            VStack(spacing: 5) {
                                Circle()
                                    .fill(option.color)
                                    .frame(width: 8, height: 8)
                                Text(option.label)
                                    .font(rmFont(9, .bold))
                                    .foregroundColor(selected ? option.color : rmTextSub)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 13).fill(selected ? rmOrange.opacity(0.12) : Color.white.opacity(0.05)))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(selected ? rmOrange : Color.white.opacity(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            PrimaryPillButton(
                title: buttonTitle(session: session),
                isLoading: submitting,
                isEnabled: score > 0 && verdict != nil
            ) {
                submitAnswer(session: session, track: track)
            }
        }
        .glassCard(padding: 16)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func buttonTitle(session: TestSession) -> String {
        if submitting { return "Сохранение..." }
        if score == 0 { return "Поставь оценку" }
        if verdict == nil { return "Выбери реакцию" }
        return currentIndex + 1 >= session.tracks.count ? "Завершить тест" : "Следующий трек"
    }

    private func startTest() {
        starting = true
        error = nil
        player.stop()
        Task {
            do {
                let started = try await model.api.testStart(limit: model.settings.testTracksPerSession)
                await MainActor.run {
                    session = started
                    currentIndex = min(max(started.answered, 0), max(started.tracks.count - 1, 0))
                    score = 0
                    verdict = nil
                }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
            await MainActor.run { starting = false }
        }
    }

    private func submitAnswer(session: TestSession, track: TestTrack) {
        guard let chosenVerdict = verdict, score > 0 else { return }
        submitting = true
        error = nil
        Task {
            do {
                try await model.api.testAnswer(
                    sessionId: session.sessionId,
                    trackId: track.id,
                    score: score,
                    verdict: chosenVerdict
                )
                if currentIndex + 1 >= session.tracks.count {
                    _ = try? await model.api.testFinish(sessionId: session.sessionId)
                    await MainActor.run {
                        player.stop()
                        finished = true
                    }
                } else {
                    await MainActor.run {
                        currentIndex += 1
                        score = 0
                        verdict = nil
                    }
                }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
            await MainActor.run { submitting = false }
        }
    }
}
