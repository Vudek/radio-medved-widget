import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (WidgetRoute) -> Void
    let selectTab: (AppTab) -> Void

    @State private var selectedChannelId = "medved"
    @State private var selectedQuality = "320"
    @State private var nowPlaying: NowPlaying?
    @State private var nowError: String?
    @State private var actionError: String?
    @State private var newSlots: [NewSlotItem] = []
    @State private var chart: [ChartItem] = []
    @State private var history: [HistoryItem] = []
    @State private var podcasts: [Podcast] = []

    private var channel: Channel {
        model.channels.first(where: { $0.id == selectedChannelId })
            ?? model.channels.first
            ?? Channel.fallback[0]
    }

    private var quality: String {
        channel.id == "zoomer" ? "320" : selectedQuality
    }

    private var liveMatchesSelection: Bool {
        player.current?.kind == .live && player.current?.channelId == channel.id
    }

    private var liveStatusText: String {
        if liveMatchesSelection {
            if player.isBuffering { return "Буферизация…" }
            if player.isPlaying { return "Играет" }
            return "Пауза"
        }
        return "Слушать эфир"
    }

    private var qualityOptions: [RmMenuOption] {
        [
            RmMenuOption(id: "320", title: "AAC 320"),
            RmMenuOption(id: "128", title: "AAC 128"),
        ]
    }

    private var sectionsTaskId: String {
        "\(channel.id)-\(model.settings.showNew)-\(model.settings.showChart)-\(model.settings.showHistory)"
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if model.settings.showGuestBanner && !model.settings.guestBannerText.isEmpty {
                    guestBanner
                }
                liveCard
                if model.settings.showDonation {
                    donationButton
                }
                sectionsGrid
                if model.settings.showNew && !newSlots.isEmpty {
                    newSlotsSection
                }
                if model.settings.showChart && !chart.isEmpty {
                    chartSection
                }
                if model.settings.showHistory && !history.isEmpty {
                    historySection
                }
                if !podcasts.isEmpty {
                    podcastsSection
                }
                siteButton
                LanSyncCard()
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: channel.id) {
            await pollNowPlaying()
        }
        .task(id: sectionsTaskId) {
            await loadChannelSections()
        }
        .task {
            if let loaded = try? await model.api.podcasts() {
                podcasts = loaded.filter { !$0.isHidden }
            }
        }
        .onChange(of: selectedChannelId) { newValue in
            actionError = nil
            if player.current?.kind == .live, player.current?.channelId != newValue, player.isPlaying,
               let item = model.channels.first(where: { $0.id == newValue }) {
                let nextQuality = item.id == "zoomer" ? "320" : selectedQuality
                player.playLive(channel: item, quality: nextQuality)
                RmHaptics.impact(.light)
            }
        }
        .onChange(of: player.current) { current in
            if let current = current, current.kind == .live, let id = current.channelId {
                selectedChannelId = id
                if id == "medved", let quality = current.quality, quality == "128" || quality == "320" {
                    selectedQuality = quality
                }
            }
        }
    }

    // MARK: Live card

    private var guestBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(rmLiveText)
                .accessibilityHidden(true)
            Text(model.settings.guestBannerText)
                .rmTypography(.subheadline, weight: .medium)
                .foregroundColor(rmLiveText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(rmLive.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(rmLive.opacity(0.28), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChannelSegmentedPicker(channelId: $selectedChannelId)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    liveCover
                    liveInfo
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    liveCover
                    liveInfo
                }
            }

            if let actionError = actionError {
                ErrorBannerView(message: actionError)
            }
            if let playbackError = player.errorMessage, liveMatchesSelection {
                ErrorBannerView(message: playbackError)
            }

            qualityRow
        }
        .rmCard(padding: 16)
    }

    @ViewBuilder
    private var qualityRow: some View {
        if channel.id == "zoomer" {
            HStack(spacing: 8) {
                Text("Качество:")
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmAccentText)
                Text("AAC 320")
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmAccentText)
                Spacer(minLength: 4)
            }
            .frame(minHeight: RmMetrics.touch)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Качество: AAC 320")
        } else {
            HStack {
                RmMenuPicker(
                    title: "Качество",
                    value: quality,
                    options: qualityOptions,
                    onSelect: selectQuality
                )
                Spacer(minLength: 4)
            }
        }
    }

    private var liveCover: some View {
        let cover = ZStack(alignment: .topLeading) {
            CoverArt(url: nowPlaying?.coverURL, cornerRadius: 18)
                .frame(width: 96, height: 96)
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 5, height: 5)
                Text("В ЭФИРЕ")
                    .rmTypography(.caption2, weight: .bold)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(rmLive))
            .padding(6)
            .accessibilityHidden(true)
        }
        return Group {
            if let trackId = nowPlaying?.trackId {
                Button {
                    navigate(.track(trackId))
                } label: {
                    cover
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Сейчас в эфире: \(nowPlaying?.title ?? channel.displayName)")
                .accessibilityHint("Открыть страницу трека")
            } else {
                cover.accessibilityHidden(true)
            }
        }
    }

    private var liveInfo: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(nowPlaying?.title ?? (nowError != nil ? "Нет данных эфира" : "Подключаемся…"))
                .font(rmFont(20, .heavy))
                .foregroundColor(rmText)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(nowPlaying?.artist ?? channel.displayName)
                .rmTypography(.subheadline)
                .foregroundColor(rmTextSub)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let nowError = nowError, nowPlaying == nil {
                Text(nowError)
                    .rmTypography(.caption)
                    .foregroundColor(rmLiveText)
                    .lineLimit(2)
            }
            HStack(spacing: 10) {
                Button {
                    playLiveOrToggle()
                } label: {
                    ZStack {
                        Circle()
                            .fill(rmAccentFill)
                            .frame(width: 52, height: 52)
                        if liveMatchesSelection && player.isBuffering {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: rmOnAccent))
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: liveMatchesSelection && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(rmOnAccent)
                                .offset(x: liveMatchesSelection && player.isPlaying ? 0 : 1)
                        }
                    }
                    .frame(width: 52, height: 52)
                    .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(liveMatchesSelection && player.isPlaying ? "Пауза" : "Слушать эфир")
                Text(liveStatusText)
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(liveMatchesSelection && player.isPlaying ? rmAccentText : rmTextSub)
                    .lineLimit(2)
            }
            if let trackId = nowPlaying?.trackId {
                let isFavorite = model.favorites.contains(trackId)
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            favoriteButton(trackId: trackId, isFavorite: isFavorite)
                            previewButton(trackId: trackId, compact: false)
                        }
                    } else {
                        HStack(spacing: 8) {
                            favoriteButton(trackId: trackId, isFavorite: isFavorite)
                            previewButton(trackId: trackId, compact: true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func favoriteButton(trackId: Int, isFavorite: Bool) -> some View {
        SecondaryPillButton(
            title: isFavorite ? "В избранном" : "В избранное",
            icon: isFavorite ? "heart.fill" : "heart",
            expands: true
        ) {
            toggleFavorite(trackId)
        }
        .accessibilityLabel(isFavorite ? "Убрать трек из избранного" : "Добавить трек в избранное")
    }

    private func previewButton(trackId: Int, compact: Bool) -> some View {
        SecondaryPillButton(
            title: compact ? "Превью" : "Слушать превью",
            icon: "headphones",
            expands: !compact
        ) {
            openTrackPreview(trackId)
        }
        .accessibilityLabel("Слушать превью трека")
    }

    // MARK: Sections

    private var donationButton: some View {
        Button {
            openExternalURL(model.settings.donationURL)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmFieldFill))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Поддержать радио")
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                    Text("dalink.to/radiomedved")
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(rmTextSub)
                    .accessibilityHidden(true)
            }
            .rmCard(padding: 12, cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Поддержать радио")
        .accessibilityHint("Открывает сайт dalink.to")
    }

    private var sectionsGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Разделы")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 240 : 148), spacing: 8)],
                spacing: 8
            ) {
                if model.settings.showHistory {
                    Button {
                        selectTab(.history)
                    } label: {
                        HomeTileLabel(title: "История", systemImage: "clock.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("История")
                }

                if model.settings.showChart {
                    Button {
                        navigate(.chart)
                    } label: {
                        HomeTileLabel(title: "Чарт", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Чарт")
                }

                if model.settings.showNew {
                    Button {
                        navigate(.new)
                    } label: {
                        HomeTileLabel(title: "Новинки", systemImage: "sparkles")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Новинки")
                }

                Button {
                    selectTab(.podcasts)
                } label: {
                    HomeTileLabel(title: "Подкасты", systemImage: "mic.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Подкасты")

                Button {
                    navigate(.favorites)
                } label: {
                    HomeTileLabel(title: "Избранное", systemImage: "heart.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Избранное")

                if model.settings.showTest {
                    Button {
                        navigate(.test)
                    } label: {
                        HomeTileLabel(title: "Тест треков", systemImage: "music.note.list")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Тест треков")
                }

                Button {
                    navigate(.equalizer)
                } label: {
                    HomeTileLabel(title: "Эквалайзер", systemImage: "waveform")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Эквалайзер")

                Button {
                    navigate(.about)
                } label: {
                    HomeTileLabel(title: "О проекте", systemImage: "info.circle")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("О проекте")
            }
        }
    }

    private var newSlotsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Новинки", actionTitle: "Все") { navigate(.new) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(newSlots) { slot in
                        TrackCard(track: slot.track, navigate: navigate)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var chartSection: some View {
        let items = Array(chart.prefix(5))
        return VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Чарт", actionTitle: "Весь чарт") { navigate(.chart) }
            RmListCard {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    MediaRow(
                        title: item.title,
                        subtitle: item.artist,
                        coverURL: item.coverURL,
                        onTap: { navigate(.track(item.trackId)) },
                        leading: AnyView(
                            Text("\(item.position)")
                                .rmTypography(.headline, weight: .bold, monospacedDigits: true)
                                .foregroundColor(item.position <= 3 ? rmAccentText : rmTextSub)
                                .frame(minWidth: 24, alignment: .leading)
                        )
                    )
                    .padding(.horizontal, 10)
                    if index < items.count - 1 {
                        RmDivider(leading: 58)
                    }
                }
            }
        }
    }

    private var historySection: some View {
        let items = Array(history.prefix(5))
        return VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Недавно в эфире", actionTitle: "Вся история") {
                selectTab(.history)
            }
            RmListCard {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    MediaRow(
                        title: item.title,
                        subtitle: "\(item.artist) · \(formatTime(item.playedAt))",
                        coverURL: item.coverURL,
                        onTap: { navigate(.track(item.id)) }
                    )
                    .padding(.horizontal, 10)
                    if index < items.count - 1 {
                        RmDivider(leading: 56)
                    }
                }
            }
        }
    }

    private var podcastsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Подкасты", actionTitle: "Все") {
                selectTab(.podcasts)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(podcasts) { podcast in
                        Button {
                            navigate(.podcast(podcast.id))
                        } label: {
                            PodcastCardView(podcast: podcast)
                        }
                        .buttonStyle(.plain)
                        .frame(width: 164)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(podcast.title)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var siteButton: some View {
        Button {
            openExternalURL("https://www.radiomedved.ru")
        } label: {
            HStack(spacing: 12) {
                ChannelLogo(channelId: "medved", url: nil, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("radiomedved.ru")
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                    Text("Официальный сайт радио")
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(rmAccentText)
                    .accessibilityHidden(true)
            }
            .rmCard(padding: 12, cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Официальный сайт radiomedved.ru")
    }

    // MARK: Actions

    private func playLiveOrToggle() {
        actionError = nil
        if liveMatchesSelection {
            player.togglePlayPause()
        } else {
            player.playLive(channel: channel, quality: quality)
        }
        RmHaptics.impact(.light)
    }

    private func selectQuality(_ newValue: String) {
        if channel.id == "medved" { selectedQuality = newValue }
        guard player.current?.kind == .live, player.current?.channelId == channel.id else { return }
        if player.isPlaying {
            player.playLive(channel: channel, quality: newValue)
            RmHaptics.impact(.light)
        } else {
            player.updatePausedLiveQuality(channel: channel, quality: newValue)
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

    private func openTrackPreview(_ trackId: Int) {
        actionError = nil
        Task {
            do {
                guard let full = try await model.api.trackById(id: trackId),
                      let url = full.customClipURL ?? full.previewURL else {
                    actionError = "Для этого трека пока нет превью."
                    RmHaptics.error()
                    return
                }
                player.playPreview(
                    url: url,
                    title: nowPlaying?.title ?? full.title,
                    artist: nowPlaying?.artist ?? full.artist,
                    artworkURL: nowPlaying?.coverURL ?? full.coverURL,
                    mediaId: "preview:track:\(trackId)"
                )
                RmHaptics.impact(.light)
            } catch {
                actionError = error.localizedDescription
                RmHaptics.error()
            }
        }
    }

    private func pollNowPlaying() async {
        nowPlaying = nil
        nowError = nil
        while !Task.isCancelled {
            do {
                let loaded = try await model.api.nowPlaying(channel: channel.id)
                if !Task.isCancelled {
                    nowPlaying = loaded
                    nowError = nil
                }
            } catch {
                if nowPlaying == nil, !Task.isCancelled {
                    nowError = error.localizedDescription
                }
            }
            try? await Task.sleep(nanoseconds: 7_000_000_000)
        }
    }

    private func loadChannelSections() async {
        let settings = model.settings
        newSlots = []
        chart = []
        history = []
        if settings.showNew, !Task.isCancelled,
           let slots = try? await model.api.newSlots(channel: channel.id), !Task.isCancelled {
            newSlots = slots
        }
        if settings.showChart, !Task.isCancelled,
           let loadedChart = try? await model.api.chart(channel: channel.id), !Task.isCancelled {
            chart = loadedChart.items
        }
        if settings.showHistory, !Task.isCancelled,
           let loadedHistory = try? await model.api.history(channel: channel.id, limit: 5), !Task.isCancelled {
            history = loadedHistory
        }
    }
}

private struct HomeTileLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            Text(title)
                .rmTypography(.subheadline, weight: .semibold)
                .foregroundColor(rmText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(rmBorder, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct TrackCard: View {
    let track: TrackItem
    let navigate: (WidgetRoute) -> Void
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var cardWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 180 : 136
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                navigate(.track(track.id))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    CoverArt(url: track.coverURL, cornerRadius: 16)
                        .frame(width: cardWidth, height: cardWidth)
                    Text(track.title)
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(track.artist)
                        .rmTypography(.caption)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(width: cardWidth, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(track.title), \(track.artist)")

            Button {
                player.playTrack(track)
                RmHaptics.impact(.light)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(rmOnAccent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(rmAccentFill))
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(6)
            .accessibilityLabel("Слушать \(track.title)")
        }
    }
}

struct PodcastCardView: View {
    let podcast: Podcast

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverArt(url: podcast.imageURL, cornerRadius: 14)
                .frame(width: 144, height: 144)
            Text(podcast.title)
                .rmTypography(.subheadline, weight: .semibold)
                .foregroundColor(rmText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                .rmTypography(.caption, weight: .semibold)
                .foregroundColor(podcast.isComingSoon ? rmAccentText : rmTextSub)
        }
        .padding(10)
        .frame(width: 164, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(rmBorder, lineWidth: 1))
    }
}
