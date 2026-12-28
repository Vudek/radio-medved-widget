import SwiftUI

// MARK: - Chart

struct ChartView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (WidgetRoute) -> Void

    @State private var channelId = "medved"
    @State private var chart: ChartData?
    @State private var loading = true
    @State private var error: String?
    @State private var actionError: String?
    @State private var reloadToken = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RmListCard {
                    ChannelSegmentedPicker(channelId: $channelId)
                        .padding(12)
                }
                if let updated = chart?.updatedAt, !updated.isEmpty {
                    RmFootnote(text: "Обновлён: \(formatDateTime(updated))")
                }
                if let actionError = actionError {
                    ErrorBannerView(message: actionError)
                }
                content
                if !loading && error == nil && !(chart?.items.isEmpty ?? true) {
                    RmFootnote(text: rmCount(chart?.items.count ?? 0, "трек", "трека", "треков"))
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(channelId)-\(reloadToken)") {
            loading = true
            error = nil
            actionError = nil
            do {
                let loaded = try await model.api.chart(channel: channelId)
                if !Task.isCancelled {
                    chart = loaded
                    loading = false
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    loading = false
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            LoadingView(text: "Загружаем чарт…")
        } else if let error = error {
            VStack(alignment: .leading, spacing: 10) {
                ErrorBannerView(message: error)
                SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                    reloadToken += 1
                    RmHaptics.selection()
                }
            }
        } else if (chart?.items.isEmpty ?? true) {
            EmptyStateView(
                title: "Чарт пока пуст",
                subtitle: "Он обновится после следующего голосования на сайте.",
                systemImage: "chart.line.uptrend.xyaxis"
            )
            .rmCard(padding: 8)
        } else {
            let items = chart?.items ?? []
            RmListCard {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    chartRow(item)
                        .padding(.horizontal, 8)
                    if index < items.count - 1 {
                        RmDivider(leading: 62)
                    }
                }
            }
        }
    }

    private func chartRow(_ item: ChartItem) -> some View {
        HStack(spacing: 8) {
            Button {
                navigate(.track(item.trackId))
            } label: {
                HStack(spacing: 10) {
                    VStack(spacing: 2) {
                        Text("\(item.position)")
                            .rmTypography(.title3, weight: .bold, monospacedDigits: true)
                            .foregroundColor(item.position <= 3 ? rmAccentText : rmText)
                        Image(systemName: arrowSymbol(item.arrow))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(arrowColor(item.arrow))
                            .accessibilityHidden(true)
                    }
                    .frame(width: 30)
                    CoverArt(url: item.coverURL, cornerRadius: 10)
                        .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .rmTypography(.body, weight: .semibold)
                            .foregroundColor(rmText)
                            .lineLimit(2)
                        Text(item.artist)
                            .rmTypography(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                Image(systemName: "heart")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("\(item.likeCount)")
                                    .rmTypography(.caption)
                            }
                            .foregroundColor(rmTextSub)
                            if let previous = item.prevPosition, previous != item.position {
                                Text("Было: #\(previous)")
                                    .rmTypography(.caption)
                                    .foregroundColor(rmTextSub)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Место \(item.position). \(item.title), \(item.artist)")
            .accessibilityValue(chartAccessibilityValue(item))

            RmIconButton(
                systemName: "play.fill",
                accessibilityLabel: "Слушать превью \(item.title)",
                tint: rmAccentText
            ) {
                playItem(item)
            }
        }
        .padding(.vertical, 4)
    }

    private func chartAccessibilityValue(_ item: ChartItem) -> String {
        let movement: String
        if let previous = item.prevPosition {
            if previous == item.position {
                movement = "позиция без изменений"
            } else {
                let delta = abs(previous - item.position)
                let positions = rmPlural(delta, one: "позицию", few: "позиции", many: "позиций")
                movement = previous > item.position
                    ? "поднялся на \(delta) \(positions)"
                    : "опустился на \(delta) \(positions)"
            }
        } else {
            switch item.arrow {
            case "up": movement = "поднялся в чарте"
            case "down": movement = "опустился в чарте"
            default: movement = "без изменений"
            }
        }
        let likes = rmCount(item.likeCount, "отметка «Нравится»", "отметки «Нравится»", "отметок «Нравится»")
        return "\(movement), \(likes)"
    }

    private func playItem(_ item: ChartItem) {
        actionError = nil
        RmHaptics.impact(.light)
        let mediaId = "preview:track:\(item.trackId)"
        if let url = item.previewURL {
            player.playPreview(
                url: url,
                title: item.title,
                artist: item.artist,
                artworkURL: item.coverURL,
                mediaId: mediaId
            )
            return
        }
        Task {
            do {
                if let track = try await model.api.trackById(id: item.trackId),
                   let url = track.customClipURL ?? track.previewURL {
                    player.playPreview(
                        url: url,
                        title: item.title,
                        artist: item.artist,
                        artworkURL: item.coverURL,
                        mediaId: mediaId
                    )
                } else {
                    actionError = "Для этого трека пока нет превью."
                    RmHaptics.error()
                }
            } catch {
                actionError = error.localizedDescription
                RmHaptics.error()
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
        case "down": return rmLiveText
        default: return rmTextSub
        }
    }
}

// MARK: - New releases

struct NewView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (WidgetRoute) -> Void

    @State private var channelId = "medved"
    @State private var slots: [NewSlotItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reloadToken = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RmListCard {
                    ChannelSegmentedPicker(channelId: $channelId)
                        .padding(12)
                }
                RmFootnote(text: "Свежие треки, которые звучат на волне.")

                if loading {
                    LoadingView(text: "Загружаем новинки…")
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                            reloadToken += 1
                            RmHaptics.selection()
                        }
                    }
                } else if slots.isEmpty {
                    EmptyStateView(
                        title: "Новинок пока нет",
                        subtitle: "Свежие треки появятся здесь, когда попадут в эфир.",
                        systemImage: "sparkles"
                    )
                    .rmCard(padding: 8)
                } else {
                    RmListCard {
                        ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                            newSlotRow(slot)
                                .padding(.horizontal, 8)
                            if index < slots.count - 1 {
                                RmDivider(leading: 70)
                            }
                        }
                    }
                    RmFootnote(text: "На волне: \(rmCount(slots.count, "новинка", "новинки", "новинок"))")
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(channelId)-\(reloadToken)") {
            loading = true
            error = nil
            slots = []
            do {
                let loaded = try await model.api.newSlots(channel: channelId)
                if !Task.isCancelled {
                    slots = loaded
                    loading = false
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    slots = []
                    loading = false
                }
            }
        }
    }

    private func newSlotRow(_ slot: NewSlotItem) -> some View {
        let track = slot.track
        return HStack(spacing: 8) {
            Button {
                navigate(.track(track.id))
            } label: {
                HStack(spacing: 10) {
                    ZStack(alignment: .topLeading) {
                        CoverArt(url: track.coverURL, cornerRadius: 10)
                            .frame(width: 54, height: 54)
                        Text("#\(slot.sortOrder)")
                            .rmTypography(.caption2, weight: .bold)
                            .foregroundColor(rmOnAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(rmAccentFill))
                            .padding(4)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .rmTypography(.body, weight: .semibold)
                            .foregroundColor(rmText)
                            .lineLimit(2)
                        Text(track.artist)
                            .rmTypography(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                        HStack(spacing: 10) {
                            Label("\(track.likeCount)", systemImage: "heart")
                            Label(formatCount(track.playCount), systemImage: "play.fill")
                        }
                        .rmTypography(.caption)
                        .foregroundColor(rmTextSub)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Новинка \(slot.sortOrder). \(track.title), \(track.artist)")

            RmIconButton(
                systemName: "play.fill",
                accessibilityLabel: "Слушать \(track.title)",
                tint: rmAccentText
            ) {
                player.playTrack(track)
                RmHaptics.impact(.light)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Podcasts

struct PodcastsView: View {
    @EnvironmentObject private var model: AppModel
    let navigate: (WidgetRoute) -> Void

    @State private var podcasts: [Podcast] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reloadToken = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if loading {
                    LoadingView(text: "Загружаем подкасты…")
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                            reloadToken += 1
                            RmHaptics.selection()
                        }
                    }
                } else if podcasts.isEmpty {
                    EmptyStateView(
                        title: "Подкастов пока нет",
                        subtitle: "Новые шоу и выпуски появятся здесь.",
                        systemImage: "mic.fill"
                    )
                    .rmCard(padding: 8)
                } else {
                    RmListCard {
                        ForEach(Array(podcasts.enumerated()), id: \.element.id) { index, podcast in
                            podcastRow(podcast)
                            if index < podcasts.count - 1 {
                                RmDivider(leading: 102)
                            }
                        }
                    }
                }

                if !model.settings.infoTg.isEmpty {
                    Button {
                        openExternalURL(model.settings.infoTg)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(rmAccentText)
                                .frame(width: 28)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Telegram")
                                    .rmTypography(.body, weight: .semibold)
                                    .foregroundColor(rmText)
                                Text("Новые выпуски и анонсы")
                                    .rmTypography(.footnote)
                                    .foregroundColor(rmTextSub)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(rmTextSub)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .rmCard(padding: 0, cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Telegram, новые выпуски и анонсы")
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: reloadToken) {
            loading = true
            error = nil
            do {
                let loaded = try await model.api.podcasts()
                if !Task.isCancelled {
                    podcasts = loaded.filter { !$0.isHidden }
                    loading = false
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    loading = false
                }
            }
        }
    }

    private func podcastRow(_ podcast: Podcast) -> some View {
        Button {
            navigate(.podcast(podcast.id))
        } label: {
            HStack(spacing: 12) {
                CoverArt(url: podcast.imageURL, cornerRadius: 14)
                    .frame(width: 78, height: 78)
                VStack(alignment: .leading, spacing: 4) {
                    Text(podcast.title)
                        .rmTypography(.headline)
                        .foregroundColor(rmText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !podcast.description.isEmpty {
                        Text(podcast.description.components(separatedBy: "\n").first ?? "")
                            .rmTypography(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 8) {
                        Text(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                            .rmTypography(.caption, weight: .semibold)
                            .foregroundColor(podcast.isComingSoon ? rmAccentText : rmTextSub)
                        if let first = podcast.episodes.first {
                            Text(first.date)
                                .rmTypography(.caption)
                                .foregroundColor(rmTextSub)
                        }
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(podcast.title)
        .accessibilityValue(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
    }
}

// MARK: - Podcast detail

struct PodcastDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let podcastId: String
    let navigate: (WidgetRoute) -> Void

    @State private var podcast: Podcast?
    @State private var loading = true
    @State private var error: String?
    @State private var expandedEpisodeId: Int?
    @State private var reloadToken = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if loading && podcast == nil {
                    LoadingView(text: "Загружаем подкаст…")
                }

                if let error = error, podcast == nil {
                    VStack(alignment: .leading, spacing: 12) {
                        EmptyStateView(
                            title: "Подкаст не найден",
                            subtitle: "Проверьте подключение и попробуйте открыть подкаст снова.",
                            systemImage: "mic.fill"
                        )
                        ErrorBannerView(message: error)
                        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                            reloadToken += 1
                            RmHaptics.selection()
                        }
                    }
                    .rmCard(padding: 10)
                }

                if let podcast = podcast {
                    podcastHeader(podcast)
                        .rmCard(padding: 14)

                    RmGroupHeader(title: "Выпуски (\(podcast.episodes.count))")
                    if podcast.episodes.isEmpty {
                        EmptyStateView(
                            title: podcast.isComingSoon ? "Скоро" : "Выпусков пока нет",
                            subtitle: "Выпуски этого подкаста готовятся к публикации.",
                            systemImage: "mic.fill"
                        )
                        .rmCard(padding: 8)
                    } else {
                        RmListCard {
                            ForEach(Array(podcast.episodes.enumerated()), id: \.element.id) { index, episode in
                                episodeRow(podcast: podcast, episode: episode)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                if index < podcast.episodes.count - 1 {
                                    RmDivider(leading: 62)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(podcastId)-\(reloadToken)") {
            loading = true
            error = nil
            podcast = nil
            do {
                let all = try await model.api.podcasts()
                if !Task.isCancelled {
                    podcast = all.first(where: { $0.id == podcastId })
                    if podcast == nil { error = "Подкаст не найден" }
                    loading = false
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    loading = false
                }
            }
        }
    }

    private func podcastHeader(_ podcast: Podcast) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                CoverArt(url: podcast.imageURL, cornerRadius: 18)
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 6) {
                    Text(podcast.title)
                        .font(rmFont(21, .heavy))
                        .foregroundColor(rmText)
                        .fixedSize(horizontal: false, vertical: true)
                    if podcast.isComingSoon {
                        Text("Скоро")
                            .rmTypography(.subheadline, weight: .semibold)
                            .foregroundColor(rmAccentText)
                    } else {
                        Text(rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                            .rmTypography(.subheadline, weight: .semibold)
                            .foregroundColor(rmTextSub)
                    }
                }
                Spacer(minLength: 0)
            }
            if !podcast.description.isEmpty {
                Text(podcast.description)
                    .rmTypography(.subheadline)
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func episodeRow(podcast: Podcast, episode: Episode) -> some View {
        let isCurrent = player.current?.kind == .episode &&
            player.current?.podcastId == podcast.id &&
            player.current?.episodeId == episode.id
        let expanded = expandedEpisodeId == episode.id
        let isPlayable = episode.previewURL != nil || isCurrent
        let meta = [episode.date, episode.duration].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Button {
                    if isCurrent {
                        player.togglePlayPause()
                    } else if episode.previewURL != nil {
                        player.playEpisode(podcast: podcast, episode: episode)
                    }
                    RmHaptics.impact(.light)
                } label: {
                    ZStack {
                        Circle().fill(rmAccentFill).frame(width: 44, height: 44)
                        if isCurrent && player.isBuffering {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: rmOnAccent))
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(rmOnAccent)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle())
                .disabled(!isPlayable)
                .opacity(isPlayable ? 1 : 0.4)
                .accessibilityLabel(isCurrent && player.isPlaying ? "Пауза" : "Слушать выпуск \(episode.num)")

                VStack(alignment: .leading, spacing: 2) {
                    Text("Выпуск #\(episode.num)")
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                        .lineLimit(2)
                    if !meta.isEmpty {
                        Text(meta)
                            .rmTypography(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if !episode.description.isEmpty {
                    Button(expanded ? "Свернуть" : "Треклист") {
                        expandedEpisodeId = expanded ? nil : episode.id
                        RmHaptics.selection()
                    }
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Свернуть треклист" : "Показать треклист")
                }
            }
            if expanded && !episode.description.isEmpty {
                Text(episode.description)
                    .rmTypography(.subheadline)
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isCurrent && player.duration > 0 {
                ProgressView(value: min(max(player.position, 0), player.duration), total: player.duration)
                    .progressViewStyle(.linear)
                    .tint(rmAccentText)
                    .accessibilityLabel("Прогресс выпуска")
            }
        }
    }
}
