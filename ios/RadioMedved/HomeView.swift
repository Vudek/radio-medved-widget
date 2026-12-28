import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void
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

    private var qualityBinding: Binding<String> {
        Binding(
            get: { quality },
            set: { newValue in
                if channel.id == "medved" { selectedQuality = newValue }
                guard player.current?.kind == .live, player.current?.channelId == channel.id else { return }
                if player.isPlaying {
                    player.playLive(channel: channel, quality: newValue)
                    RmHaptics.impact(.light)
                } else {
                    player.updatePausedLiveQuality(channel: channel, quality: newValue)
                }
            }
        )
    }

    private var sectionsTaskId: String {
        "\(channel.id)-\(model.settings.showNew)-\(model.settings.showChart)-\(model.settings.showHistory)"
    }

    var body: some View {
        RmBackground {
            GeometryReader { proxy in
                let wide = proxy.size.width >= RmAdaptive.twoColumnMinWidth
                    && !dynamicTypeSize.isAccessibilitySize
                ScrollView {
                    if wide {
                        wideContent
                    } else {
                        compactContent
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .navigationTitle("Radio Medved")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(value: AppRoute.equalizer) {
                    Image(systemName: "waveform")
                }
                .accessibilityLabel("Эквалайзер")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        navigate(.player)
                    } label: {
                        Label("Плеер", systemImage: "play.circle")
                    }
                    Button {
                        navigate(.about)
                    } label: {
                        Label("О проекте", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Дополнительно")
            }
        }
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

    /// iPhone и узкое окно iPad (Split View / Stage Manager): исходная одноколоночная лента.
    private var compactContent: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            if model.settings.showGuestBanner && !model.settings.guestBannerText.isEmpty {
                guestBanner
                    .padding(.horizontal, 16)
            }
            liveCard
                .padding(.horizontal, 16)
            if model.settings.showDonation {
                donationButton
                    .padding(.horizontal, 16)
            }
            sectionsGrid
                .padding(.horizontal, 16)
            if model.settings.showNew && !newSlots.isEmpty {
                newSlotsSection(wide: false)
            }
            if model.settings.showChart && !chart.isEmpty {
                chartSection(wide: false)
            }
            if model.settings.showHistory && !history.isEmpty {
                historySection(wide: false)
            }
            if !podcasts.isEmpty {
                podcastsSection(wide: false)
            }
            siteButton
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .padding(.top, 8)
        .padding(.bottom, 20)
    }

    /// iPad в альбомной ориентации и широком окне: эфир слева, разделы справа, сетки ниже.
    private var wideContent: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            if model.settings.showGuestBanner && !model.settings.guestBannerText.isEmpty {
                guestBanner
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 16) {
                    liveCard
                    if model.settings.showDonation {
                        donationButton
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                VStack(spacing: 16) {
                    sectionsGrid
                    siteButton
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            if model.settings.showNew && !newSlots.isEmpty {
                newSlotsSection(wide: true)
            }
            if model.settings.showChart && !chart.isEmpty {
                chartSection(wide: true)
            }
            if model.settings.showHistory && !history.isEmpty {
                historySection(wide: true)
            }
            if !podcasts.isEmpty {
                podcastsSection(wide: true)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: RmAdaptive.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private var guestBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmLiveText)
                .accessibilityHidden(true)
            Text(model.settings.guestBannerText)
                .font(.subheadline.weight(.medium))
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
        VStack(alignment: .leading, spacing: 14) {
            Picker("Канал", selection: $selectedChannelId) {
                ForEach(model.channels) { item in
                    Text(item.name).tag(item.id)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Канал")

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    liveCover
                    liveInfo
                }
            } else {
                HStack(alignment: .center, spacing: 14) {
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

            HStack(spacing: 8) {
                if channel.id == "zoomer" {
                    Text("Качество")
                        .font(.subheadline)
                        .foregroundColor(rmTextSub)
                    Spacer(minLength: 4)
                    Text("AAC 320")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(rmText)
                } else {
                    Picker("Качество", selection: qualityBinding) {
                        Text("AAC 320").tag("320")
                        Text("AAC 128").tag("128")
                    }
                    .pickerStyle(.menu)
                    .tint(rmAccentText)
                }
            }
        }
        .rmCard(padding: 16)
    }

    private var liveCover: some View {
        let cover = ZStack(alignment: .topLeading) {
            CoverArt(url: nowPlaying?.coverURL, cornerRadius: 18)
                .frame(width: 112, height: 112)
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 5, height: 5)
                Text("В ЭФИРЕ")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(rmLive))
            .padding(8)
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
                .accessibilityLabel("Сейчас в эфире: \(nowPlaying?.title ?? channel.name)")
                .accessibilityHint("Открыть страницу трека")
            } else {
                cover.accessibilityHidden(true)
            }
        }
    }

    private var liveInfo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(nowPlaying?.title ?? (nowError != nil ? "Нет данных эфира" : "Подключаемся…"))
                .font(rmFont(20, .heavy))
                .foregroundColor(rmText)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(nowPlaying?.artist ?? channel.name)
                .font(.subheadline)
                .foregroundColor(rmTextSub)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let nowError = nowError, nowPlaying == nil {
                Text(nowError)
                    .font(.caption)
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
                            .frame(width: 56, height: 56)
                        if liveMatchesSelection && player.isBuffering {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: rmOnAccent))
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: liveMatchesSelection && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(rmOnAccent)
                                .offset(x: liveMatchesSelection && player.isPlaying ? 0 : 1)
                        }
                    }
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(liveMatchesSelection && player.isPlaying ? "Пауза" : "Слушать эфир")
                Text(liveStatusText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(liveMatchesSelection && player.isPlaying ? rmAccentText : rmTextSub)
                    .lineLimit(2)
            }
            if let trackId = nowPlaying?.trackId {
                let isFavorite = model.favorites.contains(trackId)
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) {
                        SecondaryPillButton(
                            title: isFavorite ? "В избранном" : "В избранное",
                            icon: isFavorite ? "heart.fill" : "heart"
                        ) {
                            toggleFavorite(trackId)
                        }
                        .accessibilityLabel(isFavorite ? "Убрать трек из избранного" : "Добавить трек в избранное")
                        .frame(maxWidth: .infinity)
                        SecondaryPillButton(title: "Слушать превью", icon: "headphones") {
                            openTrackPreview(trackId)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    HStack(spacing: 8) {
                        SecondaryPillButton(
                            title: isFavorite ? "В избранном" : "В избранное",
                            icon: isFavorite ? "heart.fill" : "heart"
                        ) {
                            toggleFavorite(trackId)
                        }
                        .accessibilityLabel(isFavorite ? "Убрать трек из избранного" : "Добавить трек в избранное")
                        SecondaryPillButton(title: "Превью", icon: "headphones") {
                            openTrackPreview(trackId)
                        }
                        .accessibilityLabel("Слушать превью трека")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var donationButton: some View {
        Button {
            openExternalURL(model.settings.donationURL)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmFieldFill))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Поддержать радио")
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmText)
                    Text("dalink.to/radiomedved")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmTextSub)
                    .accessibilityHidden(true)
            }
            .rmCard(padding: 14, cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Поддержать радио")
        .accessibilityHint("Открывает сайт dalink.to")
    }

    private var sectionsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Разделы")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 260 : 150), spacing: 10)],
                spacing: 10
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
                    NavigationLink(value: AppRoute.chart) {
                        HomeTileLabel(title: "Чарт", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Чарт")
                }

                if model.settings.showNew {
                    NavigationLink(value: AppRoute.new) {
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

                NavigationLink(value: AppRoute.favorites) {
                    HomeTileLabel(title: "Избранное", systemImage: "heart.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Избранное")

                if model.settings.showTest {
                    NavigationLink(value: AppRoute.test) {
                        HomeTileLabel(title: "Тест треков", systemImage: "music.note.list")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Тест треков")
                }

                NavigationLink(value: AppRoute.equalizer) {
                    HomeTileLabel(title: "Эквалайзер", systemImage: "waveform")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Эквалайзер")

                NavigationLink(value: AppRoute.about) {
                    HomeTileLabel(title: "О проекте", systemImage: "info.circle")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("О проекте")
            }
        }
    }

    @ViewBuilder
    private func newSlotsSection(wide: Bool) -> some View {
        if wide {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Новинки", actionTitle: "Все") { navigate(.new) }
                LazyVGrid(columns: RmAdaptive.gridColumns(minimum: 168, spacing: 12), spacing: 14) {
                    ForEach(newSlots) { slot in
                        TrackCard(track: slot.track, navigate: navigate, fillsWidth: true)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Новинки", actionTitle: "Все") { navigate(.new) }
                    .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(newSlots) { slot in
                            TrackCard(track: slot.track, navigate: navigate)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    @ViewBuilder
    private func chartSection(wide: Bool) -> some View {
        if wide {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Чарт", actionTitle: "Весь чарт") { navigate(.chart) }
                LazyVGrid(columns: RmAdaptive.gridColumns(minimum: 300, spacing: 12), spacing: 12) {
                    ForEach(chart.prefix(6)) { item in
                        MediaCard(
                            title: item.title,
                            subtitle: item.artist,
                            coverURL: item.coverURL,
                            onTap: { navigate(.track(item.trackId)) },
                            leading: AnyView(chartRank(item.position))
                        )
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: "Чарт", actionTitle: "Весь чарт") { navigate(.chart) }
                    .padding(.horizontal, 16)
                ForEach(chart.prefix(5)) { item in
                    MediaRow(
                        title: item.title,
                        subtitle: item.artist,
                        coverURL: item.coverURL,
                        onTap: { navigate(.track(item.trackId)) },
                        leading: AnyView(chartRank(item.position))
                    )
                    .padding(.horizontal, 8)
                }
            }
        }
    }

    private func chartRank(_ position: Int) -> some View {
        Text("\(position)")
            .font(.headline.weight(.bold))
            .monospacedDigit()
            .foregroundColor(position <= 3 ? rmAccentText : rmTextSub)
            .frame(minWidth: 24, alignment: .leading)
    }

    @ViewBuilder
    private func historySection(wide: Bool) -> some View {
        if wide {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Недавно в эфире", actionTitle: "Вся история") {
                    selectTab(.history)
                }
                LazyVGrid(columns: RmAdaptive.gridColumns(minimum: 300, spacing: 12), spacing: 12) {
                    ForEach(history) { item in
                        MediaCard(
                            title: item.title,
                            subtitle: "\(item.artist) · \(formatTime(item.playedAt))",
                            coverURL: item.coverURL,
                            onTap: { navigate(.track(item.id)) }
                        )
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: "Недавно в эфире", actionTitle: "Вся история") {
                    selectTab(.history)
                }
                .padding(.horizontal, 16)
                ForEach(history) { item in
                    MediaRow(
                        title: item.title,
                        subtitle: "\(item.artist) · \(formatTime(item.playedAt))",
                        coverURL: item.coverURL,
                        onTap: { navigate(.track(item.id)) }
                    )
                    .padding(.horizontal, 8)
                }
            }
        }
    }

    @ViewBuilder
    private func podcastsSection(wide: Bool) -> some View {
        if wide {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Подкасты", actionTitle: "Все") {
                    selectTab(.podcasts)
                }
                LazyVGrid(columns: RmAdaptive.gridColumns(minimum: 180, spacing: 12), spacing: 12) {
                    ForEach(podcasts) { podcast in
                        Button {
                            navigate(.podcast(podcast.id))
                        } label: {
                            PodcastCardView(podcast: podcast, fillsWidth: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(podcast.title)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Подкасты", actionTitle: "Все") {
                    selectTab(.podcasts)
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(podcasts) { podcast in
                            Button {
                                navigate(.podcast(podcast.id))
                            } label: {
                                PodcastCardView(podcast: podcast)
                            }
                            .buttonStyle(.plain)
                            .frame(width: 190)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(podcast.title)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private var siteButton: some View {
        Button {
            openExternalURL("https://www.radiomedved.ru")
        } label: {
            HStack(spacing: 12) {
                ChannelLogo(channelId: "medved", url: nil, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("radiomedved.ru")
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmText)
                    Text("Официальный сайт радио")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .accessibilityHidden(true)
            }
            .rmCard(padding: 14, cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Официальный сайт radiomedved.ru")
    }

    private func playLiveOrToggle() {
        actionError = nil
        if liveMatchesSelection {
            player.togglePlayPause()
        } else {
            player.playLive(channel: channel, quality: quality)
        }
        RmHaptics.impact(.light)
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
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(rmBorder, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct TrackCard: View {
    let track: TrackItem
    let navigate: (AppRoute) -> Void
    var fillsWidth: Bool = false
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var cardWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 190 : 150
    }

    var body: some View {
        let fixedWidth: CGFloat? = fillsWidth ? nil : cardWidth
        let maxWidth: CGFloat? = fillsWidth ? .infinity : nil
        ZStack(alignment: .topTrailing) {
            Button {
                navigate(.track(track.id))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    if fillsWidth {
                        SquareCoverArt(url: track.coverURL, cornerRadius: 16)
                    } else {
                        CoverArt(url: track.coverURL, cornerRadius: 16)
                            .frame(width: cardWidth, height: cardWidth)
                    }
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(rmText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(width: fixedWidth, alignment: .leading)
                .frame(maxWidth: maxWidth, alignment: .leading)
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
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(rmOnAccent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(rmAccentFill))
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(8)
            .accessibilityLabel("Слушать \(track.title)")
        }
    }
}

struct PodcastCardView: View {
    let podcast: Podcast
    var fillsWidth: Bool = false

    var body: some View {
        let maxWidth: CGFloat? = fillsWidth ? .infinity : nil
        VStack(alignment: .leading, spacing: 8) {
            if fillsWidth {
                SquareCoverArt(url: podcast.imageURL, cornerRadius: 14)
            } else {
                CoverArt(url: podcast.imageURL, cornerRadius: 14)
                    .frame(width: 170, height: 170)
            }
            Text(podcast.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                .font(.caption.weight(.semibold))
                .foregroundColor(podcast.isComingSoon ? rmAccentText : rmTextSub)
        }
        .padding(10)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(rmBorder, lineWidth: 1))
    }
}
