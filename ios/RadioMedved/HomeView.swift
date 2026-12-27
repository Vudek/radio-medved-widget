import SwiftUI
import AVFoundation

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (AppRoute) -> Void
    let selectTab: (AppTab) -> Void

    @State private var selectedChannelId = "medved"
    @State private var selectedQuality = "320"
    @State private var nowPlaying: NowPlaying?
    @State private var nowError: String?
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

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                header
                if model.settings.showGuestBanner && !model.settings.guestBannerText.isEmpty {
                    guestBanner
                }
                liveCard
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                if model.settings.showDonation {
                    donationCard
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }
                sectionsGrid
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                if !newSlots.isEmpty {
                    newSlotsSection
                        .padding(.top, 20)
                }
                if !chart.isEmpty {
                    chartSection
                        .padding(.top, 20)
                }
                if !history.isEmpty {
                    historySection
                        .padding(.top, 20)
                }
                if !podcasts.isEmpty {
                    podcastsSection
                        .padding(.top, 20)
                }
                siteCard
                    .padding(.horizontal, 16)
                    .padding(.top, 22)
                    .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .task(id: channel.id) {
            await pollNowPlaying()
        }
        .task(id: channel.id) {
            newSlots = []
            chart = []
            history = []
            if let slots = try? await model.api.newSlots(channel: channel.id), !Task.isCancelled {
                newSlots = slots
            }
            if let loadedChart = try? await model.api.chart(channel: channel.id), !Task.isCancelled {
                chart = loadedChart.items
            }
            if let loadedHistory = try? await model.api.history(channel: channel.id, limit: 5), !Task.isCancelled {
                history = loadedHistory
            }
        }
        .task {
            if let loaded = try? await model.api.podcasts() {
                podcasts = loaded.filter { !$0.isHidden }
            }
        }
        .onChange(of: player.current) { current in
            if let current = current, current.kind == .live, let id = current.channelId {
                selectedChannelId = id
                if id == "medved", let q = current.quality, q == "128" || q == "320" {
                    selectedQuality = q
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ChannelLogo(channelId: "medved", url: nil, size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text("RADIO MEDVED")
                    .font(rmFont(20, .black, italic: true))
                    .foregroundColor(.white)
                Text("Прямой эфир · \(channel.name)")
                    .font(rmFont(11, .regular))
                    .foregroundColor(rmTextSub)
            }
            Spacer()
            Button { navigate(.player) } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(rmOrange)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            Button { navigate(.equalizer) } label: {
                Image(systemName: "waveform")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(rmOrange)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            Button {
                navigate(.about)
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(rmTextSub)
                    .frame(width: 36, height: 38)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var guestBanner: some View {
        Text(model.settings.guestBannerText)
            .font(rmFont(12, .bold))
            .foregroundColor(rmLive)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(rmLive.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(rmLive.opacity(0.3), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 4)
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(model.channels) { item in
                    let selected = item.id == channel.id
                    Button {
                        if item.id != channel.id {
                            selectedChannelId = item.id
                            if player.current?.kind == .live {
                                let nextQuality = item.id == "zoomer" ? "320" : selectedQuality
                                player.playLive(channel: item, quality: nextQuality)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            ChannelLogo(channelId: item.id, url: item.logoURL, size: 30)
                            Text(item.name)
                                .font(rmFont(12, .bold))
                                .foregroundColor(selected ? .black : .white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(selected ? rmOrange : Color.white.opacity(0.05))
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(alignment: .center, spacing: 14) {
                Button {
                    if let id = nowPlaying?.trackId {
                        navigate(.track(id))
                    }
                } label: {
                    ZStack(alignment: .topLeading) {
                        CoverArt(url: nowPlaying?.coverURL, cornerRadius: 18)
                            .frame(width: 104, height: 104)
                        Text("В ЭФИРЕ")
                            .font(rmFont(8, .black))
                            .tracking(0.6)
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(rmLive))
                            .padding(8)
                    }
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    Text(nowPlaying?.title ?? (nowError != nil ? "Нет данных эфира" : "Подключаемся..."))
                        .font(rmFont(19, .heavy))
                        .foregroundColor(.white)
                        .lineLimit(2)
                    Text(nowPlaying?.artist ?? channel.name)
                        .font(rmFont(13, .semibold))
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    HStack(spacing: 10) {
                        Button {
                            if liveMatchesSelection {
                                player.togglePlayPause()
                            } else {
                                player.playLive(channel: channel, quality: quality)
                            }
                        } label: {
                            ZStack {
                                Circle().fill(rmOrange).frame(width: 54, height: 54)
                                if liveMatchesSelection && player.isBuffering {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .black))
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: player.isPlaying && liveMatchesSelection ? "pause.fill" : "play.fill")
                                        .font(.system(size: 22, weight: .bold))
                                        .foregroundColor(.black)
                                        .offset(x: player.isPlaying && liveMatchesSelection ? 0 : 1)
                                }
                            }
                        }
                        .buttonStyle(ScaleButtonStyle())
                        Text(liveMatchesSelection
                             ? (player.isBuffering ? "Буферизация..." : (player.isPlaying ? "Играет" : "Пауза"))
                             : "Слушать эфир")
                            .font(rmFont(11, .bold))
                            .foregroundColor(player.isPlaying && liveMatchesSelection ? rmOrangeLight : rmTextSub)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Text("Качество")
                    .font(rmFont(11, .semibold))
                    .foregroundColor(rmTextSub)
                let qualities = channel.id == "zoomer" ? ["320"] : ["320", "128"]
                ForEach(qualities, id: \.self) { value in
                    ChipButton(
                        title: value == "320" ? "AAC 320" : "AAC 128",
                        selected: quality == value
                    ) {
                        if value != quality {
                            if channel.id == "medved" { selectedQuality = value }
                            if player.current?.kind == .live, player.current?.channelId == channel.id {
                                player.playLive(channel: channel, quality: channel.id == "zoomer" ? "320" : value)
                            }
                        }
                    }
                }
                Spacer(minLength: 4)
                if let trackId = nowPlaying?.trackId {
                    let isFavorite = model.favorites.contains(trackId)
                    Button {
                        if model.user == nil {
                            model.requestAuth()
                        } else {
                            Task { _ = try? await model.toggleFavorite(trackId: trackId) }
                        }
                    } label: {
                        Image(systemName: isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(isFavorite ? rmLive : rmTextSub)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    Button {
                        Task {
                            if let full = try? await model.api.trackById(id: trackId),
                               let url = full.customClipURL ?? full.previewURL {
                                await MainActor.run {
                                    player.playPreview(
                                        url: url,
                                        title: nowPlaying?.title ?? full.title,
                                        artist: nowPlaying?.artist ?? full.artist,
                                        artworkURL: nowPlaying?.coverURL ?? full.coverURL
                                    )
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "headphones")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Button {
                    player.setVolume(player.volume > 0.01 ? 0 : 0.8)
                } label: {
                    Image(systemName: player.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(rmTextSub)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                Slider(
                    value: Binding(
                        get: { Double(player.volume) },
                        set: { player.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
                .tint(rmOrange)
                Text("\(Int(player.volume * 100))%")
                    .font(rmFont(11, .semibold))
                    .foregroundColor(rmTextSub)
                    .frame(width: 38, alignment: .trailing)
                Button { navigate(.player) } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(rmOrange)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }
        }
        .glassCard(padding: 16)
    }

    private var donationCard: some View {
        Button {
            openExternalURL(model.settings.donationURL)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(rmOrange)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 12).fill(rmOrange.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Поддержать радио")
                        .font(rmFont(13, .bold))
                        .foregroundColor(.white)
                    Text("dalink.to/radiomedved")
                        .font(rmFont(11, .regular))
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(rmTextSub)
            }
            .glassCard(padding: 14)
        }
        .buttonStyle(.plain)
    }

    private var sectionsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Разделы")
            let tiles: [HomeQuickTile] = [
                HomeQuickTile(title: "История", icon: "clock.arrow.circlepath") { selectTab(.history) },
                HomeQuickTile(title: "Чарт", icon: "chart.line.uptrend.xyaxis") { navigate(.chart) },
                HomeQuickTile(title: "Новинки", icon: "sparkles") { navigate(.new) },
                HomeQuickTile(title: "Подкасты", icon: "mic.fill") { selectTab(.podcasts) },
                HomeQuickTile(title: "Избранное", icon: "heart.fill") { navigate(.favorites) },
                HomeQuickTile(title: "Тест треков", icon: "music.note.list") { navigate(.test) },
                HomeQuickTile(title: "Эквалайзер", icon: "waveform") { navigate(.equalizer) },
                HomeQuickTile(title: "О проекте", icon: "info.circle") { navigate(.about) },
            ]
            let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(tiles) { tile in
                    Button(action: tile.action) {
                        HStack(spacing: 10) {
                            Image(systemName: tile.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(rmOrange)
                                .frame(width: 32, height: 32)
                                .background(RoundedRectangle(cornerRadius: 10).fill(rmOrange.opacity(0.13)))
                            Text(tile.title)
                                .font(rmFont(12, .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16).fill(rmBgElev))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(rmBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var newSlotsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Новинки на волне", actionTitle: "Все") { navigate(.new) }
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

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Чарт", actionTitle: "Весь чарт") { navigate(.chart) }
                .padding(.horizontal, 16)
            ForEach(chart.prefix(5)) { item in
                MediaRow(
                    title: item.title,
                    subtitle: item.artist,
                    coverURL: item.coverURL,
                    onTap: { navigate(.track(item.trackId)) },
                    leading: AnyView(
                        Text("\(item.position)")
                            .font(rmFont(16, .heavy))
                            .foregroundColor(item.position <= 3 ? rmOrange : rmTextSub)
                    )
                )
                .padding(.horizontal, 10)
            }
        }
    }

    private var historySection: some View {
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
                .padding(.horizontal, 10)
            }
        }
    }

    private var podcastsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Подкасты", actionTitle: "Все") {
                selectTab(.podcasts)
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(podcasts) { podcast in
                        PodcastCardView(podcast: podcast)
                            .frame(width: 190)
                            .onTapGesture { navigate(.podcast(podcast.id)) }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var siteCard: some View {
        Button {
            openExternalURL("https://www.radiomedved.ru")
        } label: {
            HStack(spacing: 12) {
                ChannelLogo(channelId: "medved", url: nil, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("radiomedved.ru")
                        .font(rmFont(14, .bold))
                        .foregroundColor(.white)
                    Text("Официальный сайт радио")
                        .font(rmFont(12, .regular))
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(rmOrange)
            }
            .glassCard(padding: 16)
        }
        .buttonStyle(.plain)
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
}

private struct HomeQuickTile: Identifiable {
    let title: String
    let icon: String
    let action: () -> Void
    var id: String { title }
}

struct TrackCard: View {
    let track: TrackItem
    let navigate: (AppRoute) -> Void
    @EnvironmentObject private var player: AudioPlayer

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                navigate(.track(track.id))
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    CoverArt(url: track.coverURL, cornerRadius: 16)
                        .frame(width: 140, height: 140)
                    Spacer().frame(height: 8)
                    Text(track.title)
                        .font(rmFont(13, .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(rmFont(11, .regular))
                        .foregroundColor(rmTextSub)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(width: 140, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button {
                player.playTrack(track)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(rmOrange))
            }
            .buttonStyle(.plain)
            .offset(x: -8, y: 58)
        }
    }
}

struct PodcastCardView: View {
    let podcast: Podcast

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverArt(url: podcast.imageURL, cornerRadius: 12)
                .aspectRatio(1, contentMode: .fit)
            Text(podcast.title)
                .font(rmFont(14, .heavy))
                .foregroundColor(.white)
                .lineLimit(1)
            Text(podcast.isComingSoon ? "Скоро" : "\(podcast.episodes.count) вып.")
                .font(rmFont(11, .semibold))
                .foregroundColor(podcast.isComingSoon ? rmOrange : rmTextSub)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(rmBorder, lineWidth: 1))
    }
}
