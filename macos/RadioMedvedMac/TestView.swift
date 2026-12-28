import SwiftUI

private struct VerdictOption: Identifiable {
    let id: String
    let label: String
    let color: Color
}

private struct EligibilityMessage {
    let title: String
    let subtitle: String
    let systemImage: String
}

private let verdicts: [VerdictOption] = [
    VerdictOption(id: "love", label: "Люблю", color: rmLiveText),
    VerdictOption(id: "like", label: "Нравится", color: rmAccentText),
    VerdictOption(id: "neutral", label: "Нормально", color: rmTextSub),
    VerdictOption(id: "tired", label: "Надоел", color: rmTextMuted),
    VerdictOption(id: "unknown", label: "Не знаю", color: rmTextMuted),
]

struct TestView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
            LazyVStack(alignment: .leading, spacing: 12) {
                if model.user == nil {
                    EmptyStateView(
                        title: "Тест треков",
                        subtitle: "Оценивайте короткие фрагменты треков — ответы помогают редакции составить эфир. Раздел доступен после входа.",
                        systemImage: "music.note.list"
                    )
                    .rmCard(padding: 8)
                    PrimaryPillButton(title: "Войти и начать", icon: "person.crop.circle") {
                        model.requestAuth()
                    }
                } else if !model.settings.testActive {
                    EmptyStateView(
                        title: "Тест треков сейчас недоступен",
                        subtitle: "Раздел появится, когда редакция включит тест. Следите за анонсами в Telegram.",
                        systemImage: "music.note.list"
                    )
                    .rmCard(padding: 8)
                    if !model.settings.infoTg.isEmpty {
                        SecondaryPillButton(title: "Открыть Telegram", icon: "paperplane.fill") {
                            openExternalURL(model.settings.infoTg)
                        }
                    }
                } else if finished {
                    finishedCard
                } else if let session = session {
                    if let track = currentTrack {
                        questionCard(session: session, track: track)
                    } else {
                        emptySessionCard
                    }
                } else {
                    introSection
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(model.user?.id ?? -1)-\(model.settings.testActive)") {
            guard model.user != nil else {
                eligibility = nil
                eligibilityError = nil
                loadingEligibility = false
                return
            }
            loadingEligibility = true
            eligibilityError = nil
            do {
                let loaded = try await model.api.testEligibility()
                if !Task.isCancelled {
                    eligibility = loaded
                    loadingEligibility = false
                }
            } catch {
                if !Task.isCancelled {
                    eligibilityError = error.localizedDescription
                    loadingEligibility = false
                }
            }
        }
        .onDisappear {
            if player.current?.mediaId.hasPrefix("preview:test:") == true {
                player.stop()
            }
        }
    }

    @ViewBuilder
    private var introSection: some View {
        if loadingEligibility {
            LoadingView(text: "Проверяем доступ…")
        } else if let eligibility = eligibility, !eligibility.allowed {
            let info = eligibilityInfo(eligibility)
            EmptyStateView(
                title: info.title,
                subtitle: info.subtitle,
                systemImage: info.systemImage
            )
            .rmCard(padding: 8)
            PrimaryPillButton(title: "Открыть профиль", icon: "person.crop.circle") {
                selectTab(.profile)
            }
            if !model.settings.infoTg.isEmpty {
                SecondaryPillButton(title: "Новости в Telegram", icon: "paperplane.fill") {
                    openExternalURL(model.settings.infoTg)
                }
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 62, height: 62)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmFieldFill))
                    .accessibilityHidden(true)
                Text("Оцените треки в эфире")
                    .font(rmFont(22, .heavy))
                    .foregroundColor(rmText)
                    .multilineTextAlignment(.center)
                Text("Прослушайте короткие фрагменты, поставьте оценку от 1 до 5 и выберите реакцию. Ответы помогут редакции составить эфир.")
                    .rmTypography(.subheadline)
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                ErrorBannerView(message: eligibilityError)
                PrimaryPillButton(
                    title: "Начать тест",
                    isLoading: starting,
                    loadingTitle: "Запускаем…",
                    isEnabled: !starting
                ) {
                    startTest()
                }
            }
            .frame(maxWidth: .infinity)
            .rmCard(padding: 16)
        }
    }

    private var emptySessionCard: some View {
        VStack(spacing: 12) {
            EmptyStateView(
                title: "Нет треков для оценки",
                subtitle: "Не удалось получить треки для этого теста. Попробуйте начать заново.",
                systemImage: "music.note.list"
            )
            PrimaryPillButton(
                title: "Начать заново",
                icon: "arrow.clockwise",
                isLoading: starting,
                loadingTitle: "Запускаем…",
                isEnabled: !starting
            ) {
                restartTest()
            }
            SecondaryPillButton(title: "На главную", icon: "house.fill") {
                selectTab(.home)
            }
        }
        .rmCard(padding: 10)
    }

    private func eligibilityInfo(_ eligibility: TestEligibility) -> EligibilityMessage {
        if eligibility.waitSec > 0 {
            return EligibilityMessage(
                title: "Тест пока недоступен",
                subtitle: "Следующая попытка будет доступна через \(formatWaitTime(eligibility.waitSec)).",
                systemImage: "hourglass"
            )
        }
        if eligibility.cooldownHours > 0 {
            return EligibilityMessage(
                title: "Тест пока недоступен",
                subtitle: "Следующая попытка будет доступна через \(rmCount(eligibility.cooldownHours, "час", "часа", "часов")).",
                systemImage: "hourglass"
            )
        }
        if eligibility.pendingSessionId != nil {
            return EligibilityMessage(
                title: "Тест не завершён",
                subtitle: "У вас есть незавершённая попытка. Попробуйте открыть тест ещё раз позже.",
                systemImage: "hourglass"
            )
        }
        return EligibilityMessage(
            title: "Тест уже пройден",
            subtitle: "Оценки сохранены. Посмотреть их можно в профиле.",
            systemImage: "checkmark.seal.fill"
        )
    }

    private func formatWaitTime(_ seconds: Int) -> String {
        if seconds < 60 {
            return "\(seconds) с"
        }
        if seconds < 3600 {
            let minutes = (seconds + 59) / 60
            return rmCount(minutes, "минуту", "минуты", "минут")
        }
        let hours = (seconds + 3599) / 3600
        return rmCount(hours, "час", "часа", "часов")
    }

    private var finishedCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundColor(rmGreen)
                .frame(width: 62, height: 62)
                .background(Circle().fill(rmFieldFill))
                .accessibilityHidden(true)
            Text("Спасибо за оценки")
                .font(rmFont(23, .heavy))
                .foregroundColor(rmText)
                .multilineTextAlignment(.center)
            Text("Ответы сохранены. Они помогают редакции эфира.")
                .rmTypography(.subheadline)
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                PrimaryPillButton(title: "На главную", icon: "house.fill") {
                    selectTab(.home)
                }
                SecondaryPillButton(title: "Оценки в профиле", icon: "person.crop.circle") {
                    selectTab(.profile)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .rmCard(padding: 18)
    }

    private func questionCard(session: TestSession, track: TestTrack) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Трек \(currentIndex + 1) из \(session.tracks.count)")
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmTextSub)
                ProgressView(value: Double(currentIndex + 1), total: Double(max(session.tracks.count, 1)))
                    .tint(rmAccentText)
                    .accessibilityLabel("Пройдено \(currentIndex + 1) из \(session.tracks.count)")
            }

            ErrorBannerView(message: error)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .center, spacing: 12) {
                    testArtwork(track)
                    trackInfo(track)
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(alignment: .center, spacing: 14) {
                    testArtwork(track)
                    trackInfo(track)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Оценка")
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmText)
                HStack(spacing: 2) {
                    ForEach(1..<6, id: \.self) { value in
                        Button {
                            score = value
                            RmHaptics.selection()
                        } label: {
                            Image(systemName: value <= score ? "star.fill" : "star")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(value <= score ? rmAccentText : rmTextSub)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Оценка \(value) из 5")
                        .accessibilityAddTraits(value == score ? .isSelected : [])
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Реакция")
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmText)
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(verdicts) { option in
                        let selected = verdict == option.id
                        Button {
                            verdict = option.id
                            RmHaptics.selection()
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(option.color)
                                    .frame(width: 8, height: 8)
                                    .accessibilityHidden(true)
                                Text(option.label)
                                    .rmTypography(.footnote, weight: .semibold)
                                    .foregroundColor(rmText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(rmAccentText)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 9)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected ? rmAccentFill.opacity(0.14) : rmFieldFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(selected ? rmAccentText : rmBorder, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .accessibilityLabel("Реакция: \(option.label)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            PrimaryPillButton(
                title: buttonTitle(session: session),
                isLoading: submitting,
                loadingTitle: "Сохраняем…",
                isEnabled: score > 0 && verdict != nil && !submitting
            ) {
                submitAnswer(session: session, track: track)
            }
        }
        .rmCard(padding: 14)
    }

    private func testArtwork(_ track: TestTrack) -> some View {
        Button {
            togglePreview(track)
        } label: {
            ZStack(alignment: .bottom) {
                ZStack {
                    CoverArt(url: track.coverURL, cornerRadius: 20)
                    Color.black.opacity(0.25)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    if isPreviewPlaying && player.isBuffering {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.1)
                    } else {
                        Circle()
                            .fill(Color.black.opacity(0.55))
                            .frame(width: 52, height: 52)
                        Image(systemName: isPreviewPlaying && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 136, height: 136)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                if isPreviewPlaying && player.duration > 0 {
                    ProgressView(value: min(max(player.position, 0), player.duration), total: player.duration)
                        .progressViewStyle(.linear)
                        .tint(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(.horizontal, 10)
                        .padding(.bottom, 9)
                }
            }
            .frame(width: 136, height: 136)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(isPreviewPlaying && player.isPlaying ? "Пауза" : "Слушать фрагмент трека")
        .accessibilityHint("Фрагмент можно включать и ставить на паузу")
    }

    private func trackInfo(_ track: TestTrack) -> some View {
        let centered = dynamicTypeSize.isAccessibilitySize
        return VStack(alignment: centered ? .center : .leading, spacing: 5) {
            Text(track.title)
                .rmTypography(.title3)
                .foregroundColor(rmText)
                .lineLimit(3)
                .multilineTextAlignment(centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(track.artist)
                .rmTypography(.subheadline)
                .foregroundColor(rmTextSub)
                .lineLimit(2)
            Text(isPreviewPlaying && player.isPlaying
                 ? "Фрагмент воспроизводится"
                 : "Нажмите на обложку, чтобы прослушать фрагмент")
                .rmTypography(.footnote)
                .foregroundColor(isPreviewPlaying && player.isPlaying ? rmAccentText : rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    private func buttonTitle(session: TestSession) -> String {
        if score == 0 { return "Поставьте оценку" }
        if verdict == nil { return "Выберите реакцию" }
        return currentIndex + 1 >= session.tracks.count ? "Завершить тест" : "Следующий трек"
    }

    private func togglePreview(_ track: TestTrack) {
        guard let url = track.clipURL else {
            error = "Для этого трека нет фрагмента."
            RmHaptics.error()
            return
        }
        error = nil
        if isPreviewPlaying {
            player.togglePlayPause()
        } else {
            player.playPreview(
                url: url,
                title: track.title,
                artist: track.artist,
                artworkURL: track.coverURL,
                mediaId: previewMediaId
            )
        }
        RmHaptics.impact(.light)
    }

    private func restartTest() {
        error = nil
        session = nil
        currentIndex = 0
        score = 0
        verdict = nil
        finished = false
        startTest()
    }

    private func startTest() {
        starting = true
        error = nil
        Task {
            do {
                let started = try await model.api.testStart(limit: model.settings.testTracksPerSession)
                session = started
                currentIndex = min(max(started.answered, 0), max(started.tracks.count - 1, 0))
                score = 0
                verdict = nil
                finished = false
                RmHaptics.impact(.light)
            } catch {
                self.error = error.localizedDescription
                RmHaptics.error()
            }
            starting = false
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
                    if player.current?.mediaId.hasPrefix("preview:test:") == true {
                        player.stop()
                    }
                    finished = true
                    RmHaptics.success()
                } else {
                    if player.current?.mediaId.hasPrefix("preview:test:") == true {
                        player.stop()
                    }
                    currentIndex += 1
                    score = 0
                    verdict = nil
                    RmHaptics.selection()
                }
            } catch {
                self.error = error.localizedDescription
                RmHaptics.error()
            }
            submitting = false
        }
    }
}
