import SwiftUI

struct ChartView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void

    @State private var channelId = "medved"
    @State private var chart: ChartData?
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Чарт", subtitle: "Dance-чарт радио", onBack: onBack)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.channels) { channel in
                            ChipButton(title: channel.name, selected: channelId == channel.id) {
                                channelId = channel.id
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                VStack(spacing: 6) {
                    if let error = error {
                        ErrorBannerView(message: error)
                    }
                    if loading {
                        LoadingView(text: "Загружаем чарт...")
                    } else if (chart?.items.isEmpty ?? true) && error == nil {
                        EmptyStateView(
                            title: "Чарт пока пуст",
                            subtitle: "Он обновится после следующего голосования на сайте.",
                            systemImage: "chart.line.uptrend.xyaxis"
                        )
                    }
                    ForEach(chart?.items ?? []) { item in
                        chartRow(item)
                    }
                    if let updated = chart?.updatedAt, !updated.isEmpty {
                        Text("Чарт обновлён: \(formatDateTime(updated))")
                            .font(rmFont(10, .regular))
                            .foregroundColor(rmTextSub.opacity(0.6))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .task(id: channelId) {
            loading = true
            error = nil
            do {
                chart = try await model.api.chart(channel: channelId)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
        }
    }

    private func chartRow(_ item: ChartItem) -> some View {
        HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text("\(item.position)")
                    .font(rmFont(21, .heavy))
                    .foregroundColor(item.position <= 3 ? rmOrange : .white)
                Image(systemName: arrowSymbol(item.arrow))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(arrowColor(item.arrow))
            }
            .frame(width: 40)
            CoverArt(url: item.coverURL, cornerRadius: 12)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(rmFont(14, .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(item.artist)
                    .font(rmFont(12, .regular))
                    .foregroundColor(rmTextSub)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Image(systemName: "heart")
                            .font(.system(size: 9, weight: .semibold))
                        Text("\(item.likeCount)")
                            .font(rmFont(10, .regular))
                    }
                    .foregroundColor(rmTextSub)
                    if let previous = item.prevPosition, previous != item.position {
                        Text("было #\(previous)")
                            .font(rmFont(10, .regular))
                            .foregroundColor(rmTextSub.opacity(0.6))
                    }
                }
            }
            Spacer(minLength: 2)
            Button {
                playItem(item)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(rmOrange)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { navigate(.track(item.trackId)) }
    }

    private func playItem(_ item: ChartItem) {
        if let url = item.previewURL {
            player.playPreview(url: url, title: item.title, artist: item.artist, artworkURL: item.coverURL)
        } else {
            Task {
                if let track = try? await model.api.trackById(id: item.trackId),
                   let url = track.customClipURL ?? track.previewURL {
                    await MainActor.run {
                        player.playPreview(url: url, title: item.title, artist: item.artist, artworkURL: item.coverURL)
                    }
                }
            }
        }
    }

    private func arrowSymbol(_ arrow: String) -> String {
        switch arrow {
        case "up": return "arrow.up"
        case "down": return "arrow.down"
        default: return "minus"
        }
    }

    private func arrowColor(_ arrow: String) -> Color {
        switch arrow {
        case "up": return rmGreen
        case "down": return rmLive
        default: return rmTextSub
        }
    }
}

struct NewView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void

    @State private var channelId = "medved"
    @State private var slots: [NewSlotItem] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Новинки", subtitle: "Свежее на волне", onBack: onBack)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.channels) { channel in
                            ChipButton(title: channel.name, selected: channelId == channel.id) {
                                channelId = channel.id
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                VStack(spacing: 8) {
                    if let error = error {
                        ErrorBannerView(message: error)
                    }
                    if loading {
                        LoadingView(text: "Загружаем новинки...")
                    } else if slots.isEmpty && error == nil {
                        EmptyStateView(
                            title: "Новинок пока нет",
                            subtitle: "Совсем скоро здесь появятся свежие треки.",
                            systemImage: "sparkles"
                        )
                    }
                    ForEach(slots) { slot in
                        newSlotRow(slot)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .task(id: channelId) {
            loading = true
            error = nil
            do {
                slots = try await model.api.newSlots(channel: channelId)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
        }
    }

    private func newSlotRow(_ slot: NewSlotItem) -> some View {
        let track = slot.track
        return HStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                CoverArt(url: track.coverURL, cornerRadius: 12)
                    .frame(width: 64, height: 64)
                Text("#\(slot.sortOrder)")
                    .font(rmFont(8, .black))
                    .foregroundColor(.black)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(rmOrange))
                    .padding(5)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(rmFont(14, .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(rmFont(12, .regular))
                    .foregroundColor(rmTextSub)
                    .lineLimit(1)
                Text("♥ \(track.likeCount) · ▶ \(formatCount(track.playCount))")
                    .font(rmFont(10, .regular))
                    .foregroundColor(rmTextSub.opacity(0.7))
            }
            Spacer(minLength: 4)
            Button {
                player.playTrack(track)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(rmOrange)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(rmBorder, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { navigate(.track(track.id)) }
    }
}

struct PodcastsView: View {
    @EnvironmentObject private var model: AppModel
    let navigate: (AppRoute) -> Void

    @State private var podcasts: [Podcast] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Подкасты", subtitle: "Все выпуски и авторские шоу")
                VStack(spacing: 0) {
                    if let error = error {
                        ErrorBannerView(message: error)
                            .padding(.horizontal, 16)
                    }
                    if loading {
                        LoadingView(text: "Загружаем подкасты...")
                    } else if podcasts.isEmpty && error == nil {
                        EmptyStateView(title: "Подкастов пока нет", systemImage: "mic.fill")
                    }
                    ForEach(podcasts) { podcast in
                        podcastRow(podcast)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                    }
                    Button {
                        openExternalURL(model.settings.infoTg)
                    } label: {
                        Text("Слушайте новые выпуски и следите за анонсами в Telegram")
                            .font(rmFont(12, .regular))
                            .foregroundColor(rmTextSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(padding: 14)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .padding(.top, 8)
            }
        }
        .scrollIndicators(.hidden)
        .task {
            loading = true
            error = nil
            do {
                let loaded = try await model.api.podcasts()
                podcasts = loaded.filter { !$0.isHidden }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
        }
    }

    private func podcastRow(_ podcast: Podcast) -> some View {
        HStack(spacing: 14) {
            CoverArt(url: podcast.imageURL, cornerRadius: 16)
                .frame(width: 90, height: 90)
            VStack(alignment: .leading, spacing: 4) {
                Text(podcast.title)
                    .font(rmFont(18, .heavy))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(podcast.description.components(separatedBy: "\n").first ?? "")
                    .font(rmFont(12, .regular))
                    .foregroundColor(rmTextSub)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text(podcast.isComingSoon ? "СКОРО" : "\(podcast.episodes.count) вып.")
                        .font(rmFont(10, .bold))
                        .foregroundColor(podcast.isComingSoon ? rmOrange : rmTextSub)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                    if let first = podcast.episodes.first {
                        Text(first.date)
                            .font(rmFont(10, .regular))
                            .foregroundColor(rmTextSub)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(rmBorder, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { navigate(.podcast(podcast.id)) }
    }
}

struct PodcastDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let podcastId: String
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void

    @State private var podcast: Podcast?
    @State private var loading = true
    @State private var error: String?
    @State private var expandedEpisodeId: Int?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: podcast?.title ?? "Подкаст", subtitle: "Подкаст", onBack: onBack)
                if let podcast = podcast {
                    podcastHeader(podcast)
                        .padding(.horizontal, 16)
                    VStack(spacing: 6) {
                        if podcast.episodes.isEmpty {
                            EmptyStateView(
                                title: podcast.isComingSoon ? "Скоро" : "Выпусков пока нет",
                                subtitle: "Выпуски этого подкаста готовятся к публикации.",
                                systemImage: "mic.fill"
                            )
                        }
                        ForEach(podcast.episodes) { episode in
                            episodeRow(podcast: podcast, episode: episode)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 5)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                } else {
                    if loading {
                        LoadingView(text: "Загружаем подкаст...")
                    }
                    if let error = error {
                        ErrorBannerView(message: error)
                            .padding(.horizontal, 16)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .task(id: podcastId) {
            loading = true
            error = nil
            do {
                let all = try await model.api.podcasts()
                podcast = all.first(where: { $0.id == podcastId })
                if podcast == nil { error = "Подкаст не найден" }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
        }
    }

    private func podcastHeader(_ podcast: Podcast) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                CoverArt(url: podcast.imageURL, cornerRadius: 22)
                    .frame(width: 138, height: 138)
                VStack(alignment: .leading, spacing: 6) {
                    Text(podcast.title)
                        .font(rmFont(24, .heavy))
                        .foregroundColor(.white)
                    Text(podcast.description)
                        .font(rmFont(12, .regular))
                        .foregroundColor(rmTextSub)
                        .lineSpacing(2)
                }
            }
            SectionTitle(title: "Выпуски (\(podcast.episodes.count))")
        }
        .padding(.top, 6)
    }

    private func episodeRow(podcast: Podcast, episode: Episode) -> some View {
        let isCurrent = player.current?.kind == .episode &&
            player.current?.podcastId == podcast.id &&
            player.current?.episodeId == episode.id
        let expanded = expandedEpisodeId == episode.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if isCurrent {
                        player.togglePlayPause()
                    } else {
                        player.playEpisode(podcast: podcast, episode: episode)
                    }
                } label: {
                    ZStack {
                        Circle().fill(rmOrange).frame(width: 42, height: 42)
                        if isCurrent && player.isBuffering {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .black))
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.black)
                        }
                    }
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Выпуск #\(episode.num)")
                        .font(rmFont(14, .bold))
                        .foregroundColor(.white)
                    Text("\(episode.date) · \(episode.duration)")
                        .font(rmFont(11, .regular))
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                if !episode.description.isEmpty {
                    Button(expanded ? "Свернуть" : "Треклист") {
                        expandedEpisodeId = expanded ? nil : episode.id
                    }
                    .font(rmFont(11, .bold))
                    .foregroundColor(rmOrange)
                    .buttonStyle(.plain)
                }
            }
            if expanded && !episode.description.isEmpty {
                Text(episode.description)
                    .font(rmFont(12, .regular))
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .padding(.top, 10)
            }
            if isCurrent && player.duration > 0 {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(rmOrange)
                            .frame(width: proxy.size.width * min(max(player.position / player.duration, 0), 1))
                    }
                }
                .frame(height: 2)
                .padding(.top, 8)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(isCurrent ? rmOrange.opacity(0.12) : rmBgElev)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(isCurrent ? rmOrange.opacity(0.5) : rmBorder, lineWidth: 1)
        )
    }
}
