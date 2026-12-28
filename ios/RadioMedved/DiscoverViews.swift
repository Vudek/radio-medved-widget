import SwiftUI

struct ChartView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void

    @State private var channelId = "medved"
    @State private var chart: ChartData?
    @State private var loading = true
    @State private var error: String?
    @State private var actionError: String?
    @State private var reloadToken = 0

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideContent
            } else {
                compactContent
            }
        }
        .navigationTitle("Чарт")
        .navigationBarTitleDisplayMode(.large)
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

    private var channelPicker: some View {
        Picker("Канал", selection: $channelId) {
            ForEach(model.channels) { channel in
                Text(channel.name).tag(channel.id)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Канал")
    }

    private var compactContent: some View {
        List {
            Section {
                channelPicker
            } footer: {
                if let updated = chart?.updatedAt, !updated.isEmpty {
                    Text("Обновлён: \(formatDateTime(updated))")
                }
            }

            if let actionError = actionError {
                Section {
                    ErrorBannerView(message: actionError)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            Section {
                if loading {
                    LoadingView(text: "Загружаем чарт…")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        retryButton
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if (chart?.items.isEmpty ?? true) {
                    EmptyStateView(
                        title: "Чарт пока пуст",
                        subtitle: "Он обновится после следующего голосования на сайте.",
                        systemImage: "chart.line.uptrend.xyaxis"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(chart?.items ?? []) { item in
                        chartRow(item)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var wideContent: some View {
        RmWideScroll(spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                channelPicker
                    .frame(maxWidth: 420)
                Spacer(minLength: 0)
                if let updated = chart?.updatedAt, !updated.isEmpty {
                    Text("Обновлён: \(formatDateTime(updated))")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                        .multilineTextAlignment(.trailing)
                }
            }
            .rmCard(padding: 14)

            if let actionError = actionError {
                ErrorBannerView(message: actionError)
            }

            if loading {
                LoadingView(text: "Загружаем чарт…")
            } else if let error = error {
                VStack(alignment: .leading, spacing: 10) {
                    ErrorBannerView(message: error)
                    retryButton
                        .frame(maxWidth: 220)
                }
            } else if (chart?.items.isEmpty ?? true) {
                EmptyStateView(
                    title: "Чарт пока пуст",
                    subtitle: "Он обновится после следующего голосования на сайте.",
                    systemImage: "chart.line.uptrend.xyaxis"
                )
                .rmCard(padding: 16)
            } else {
                LazyVGrid(
                    columns: RmAdaptive.gridColumns(minimum: dynamicTypeSize.isAccessibilitySize ? 440 : 310),
                    spacing: 12
                ) {
                    ForEach(chart?.items ?? []) { item in
                        chartRow(item)
                            .rmCard(padding: 10, cornerRadius: 16)
                    }
                }
            }
        }
    }

    private var retryButton: some View {
        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
            reloadToken += 1
            RmHaptics.selection()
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
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(item.position <= 3 ? rmAccentText : rmText)
                        Image(systemName: arrowSymbol(item.arrow))
                            .font(.caption2.weight(.bold))
                            .foregroundColor(arrowColor(item.arrow))
                            .accessibilityHidden(true)
                    }
                    .frame(width: 34)
                    CoverArt(url: item.coverURL, cornerRadius: 10)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.body.weight(.semibold))
                            .foregroundColor(rmText)
                            .lineLimit(2)
                        Text(item.artist)
                            .font(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                Image(systemName: "heart")
                                    .font(.caption2.weight(.semibold))
                                Text("\(item.likeCount)")
                                    .font(.caption)
                            }
                            .foregroundColor(rmTextSub)
                            if let previous = item.prevPosition, previous != item.position {
                                Text("Было: #\(previous)")
                                    .font(.caption)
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

struct NewView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void

    @State private var channelId = "medved"
    @State private var slots: [NewSlotItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reloadToken = 0

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideContent
            } else {
                compactContent
            }
        }
        .navigationTitle("Новинки")
        .navigationBarTitleDisplayMode(.large)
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

    private var channelPicker: some View {
        Picker("Канал", selection: $channelId) {
            ForEach(model.channels) { channel in
                Text(channel.name).tag(channel.id)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Канал")
    }

    private var compactContent: some View {
        List {
            Section {
                channelPicker
            } footer: {
                Text("Свежие треки, которые звучат на волне.")
            }

            Section {
                if loading {
                    LoadingView(text: "Загружаем новинки…")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        retryButton
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if slots.isEmpty {
                    EmptyStateView(
                        title: "Новинок пока нет",
                        subtitle: "Свежие треки появятся здесь, когда попадут в эфир.",
                        systemImage: "sparkles"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(slots) { slot in
                        newSlotRow(slot)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var wideContent: some View {
        RmWideScroll(spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                channelPicker
                    .frame(maxWidth: 420)
                Spacer(minLength: 0)
                Text("Свежие треки, которые звучат на волне.")
                    .font(.footnote)
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.trailing)
            }
            .rmCard(padding: 14)

            if loading {
                LoadingView(text: "Загружаем новинки…")
            } else if let error = error {
                VStack(alignment: .leading, spacing: 10) {
                    ErrorBannerView(message: error)
                    retryButton
                        .frame(maxWidth: 220)
                }
            } else if slots.isEmpty {
                EmptyStateView(
                    title: "Новинок пока нет",
                    subtitle: "Свежие треки появятся здесь, когда попадут в эфир.",
                    systemImage: "sparkles"
                )
                .rmCard(padding: 16)
            } else {
                LazyVGrid(
                    columns: RmAdaptive.gridColumns(minimum: dynamicTypeSize.isAccessibilitySize ? 420 : 320),
                    spacing: 12
                ) {
                    ForEach(slots) { slot in
                        newSlotRow(slot)
                            .rmCard(padding: 10, cornerRadius: 16)
                    }
                }
            }
        }
    }

    private var retryButton: some View {
        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
            reloadToken += 1
            RmHaptics.selection()
        }
    }

    private func newSlotRow(_ slot: NewSlotItem) -> some View {
        let track = slot.track
        return HStack(spacing: 8) {
            Button {
                navigate(.track(track.id))
            } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .topLeading) {
                        CoverArt(url: track.coverURL, cornerRadius: 10)
                            .frame(width: 56, height: 56)
                        Text("#\(slot.sortOrder)")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(rmOnAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(rmAccentFill))
                            .padding(4)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.body.weight(.semibold))
                            .foregroundColor(rmText)
                            .lineLimit(2)
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                        HStack(spacing: 10) {
                            Label("\(track.likeCount)", systemImage: "heart")
                            Label(formatCount(track.playCount), systemImage: "play.fill")
                        }
                        .font(.caption)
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

struct PodcastsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void

    @State private var podcasts: [Podcast] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reloadToken = 0

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideContent
            } else {
                compactContent
            }
        }
        .navigationTitle("Подкасты")
        .navigationBarTitleDisplayMode(.large)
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

    private var compactContent: some View {
        List {
            Section {
                if loading {
                    LoadingView(text: "Загружаем подкасты…")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        retryButton
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if podcasts.isEmpty {
                    EmptyStateView(
                        title: "Подкастов пока нет",
                        subtitle: "Новые шоу и выпуски появятся здесь.",
                        systemImage: "mic.fill"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(podcasts) { podcast in
                        podcastRow(podcast)
                    }
                }
            }

            if !model.settings.infoTg.isEmpty {
                Section {
                    telegramLinkRow
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var wideContent: some View {
        RmWideScroll(spacing: 16) {
            if loading {
                LoadingView(text: "Загружаем подкасты…")
            } else if let error = error {
                VStack(alignment: .leading, spacing: 10) {
                    ErrorBannerView(message: error)
                    retryButton
                        .frame(maxWidth: 220)
                }
            } else if podcasts.isEmpty {
                EmptyStateView(
                    title: "Подкастов пока нет",
                    subtitle: "Новые шоу и выпуски появятся здесь.",
                    systemImage: "mic.fill"
                )
                .rmCard(padding: 16)
            } else {
                LazyVGrid(
                    columns: RmAdaptive.gridColumns(minimum: dynamicTypeSize.isAccessibilitySize ? 380 : 250),
                    spacing: 12
                ) {
                    ForEach(podcasts) { podcast in
                        PodcastGridCard(podcast: podcast) {
                            navigate(.podcast(podcast.id))
                        }
                    }
                }
            }

            if !model.settings.infoTg.isEmpty {
                telegramLinkRow
                    .rmCard(padding: 12, cornerRadius: 16)
            }
        }
    }

    private var retryButton: some View {
        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
            reloadToken += 1
            RmHaptics.selection()
        }
    }

    private var telegramLinkRow: some View {
        Button {
            openExternalURL(model.settings.infoTg)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "paperplane.fill")
                    .font(.body.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Telegram")
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmText)
                    Text("Новые выпуски и анонсы")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmTextSub)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Telegram, новые выпуски и анонсы")
    }

    private func podcastRow(_ podcast: Podcast) -> some View {
        Button {
            navigate(.podcast(podcast.id))
        } label: {
            HStack(spacing: 14) {
                CoverArt(url: podcast.imageURL, cornerRadius: 14)
                    .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(podcast.title)
                        .font(.headline)
                        .foregroundColor(rmText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !podcast.description.isEmpty {
                        Text(podcast.description.components(separatedBy: "\n").first ?? "")
                            .font(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 8) {
                        Text(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(podcast.isComingSoon ? rmAccentText : rmTextSub)
                        if let first = podcast.episodes.first {
                            Text(first.date)
                                .font(.caption)
                                .foregroundColor(rmTextSub)
                        }
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(podcast.title)
        .accessibilityValue(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
    }
}

/// Карточка подкаста для сетки iPad: обложка, описание, число выпусков и дата.
private struct PodcastGridCard: View {
    let podcast: Podcast
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                SquareCoverArt(url: podcast.imageURL, cornerRadius: 16)
                Text(podcast.title)
                    .font(rmFont(18, .heavy))
                    .foregroundColor(rmText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !podcast.description.isEmpty {
                    Text(podcast.description.components(separatedBy: "\n").first ?? "")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 8) {
                    Text(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(podcast.isComingSoon ? rmAccentText : rmTextSub)
                    if let first = podcast.episodes.first {
                        Text(first.date)
                            .font(.caption)
                            .foregroundColor(rmTextSub)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmTextMuted)
                        .accessibilityHidden(true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmBgElev))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(rmBorder, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(podcast.title)
        .accessibilityValue(podcast.isComingSoon ? "Скоро" : rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
    }
}

struct PodcastDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let podcastId: String
    let navigate: (AppRoute) -> Void

    @State private var podcast: Podcast?
    @State private var loading = true
    @State private var error: String?
    @State private var expandedEpisodeId: Int?
    @State private var reloadToken = 0

    var body: some View {
        List {
            if loading && podcast == nil {
                Section {
                    LoadingView(text: "Загружаем подкаст…")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            if let error = error, podcast == nil {
                Section {
                    EmptyStateView(
                        title: "Подкаст не найден",
                        subtitle: "Проверьте подключение и попробуйте открыть подкаст снова.",
                        systemImage: "mic.fill"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    ErrorBannerView(message: error)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                        reloadToken += 1
                        RmHaptics.selection()
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            if let podcast = podcast {
                Section {
                    podcastHeader(podcast)
                }

                Section {
                    if podcast.episodes.isEmpty {
                        EmptyStateView(
                            title: podcast.isComingSoon ? "Скоро" : "Выпусков пока нет",
                            subtitle: "Выпуски этого подкаста готовятся к публикации.",
                            systemImage: "mic.fill"
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(podcast.episodes) { episode in
                            episodeRow(podcast: podcast, episode: episode)
                        }
                    }
                } header: {
                    Text("Выпуски (\(podcast.episodes.count))")
                }
            }

        }
        .listStyle(.insetGrouped)
        .rmReadableListWidth()
        .navigationTitle(podcast?.title ?? "Подкаст")
        .navigationBarTitleDisplayMode(.inline)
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
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                CoverArt(url: podcast.imageURL, cornerRadius: 18)
                    .frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 6) {
                    Text(podcast.title)
                        .font(rmFont(22, .heavy))
                        .foregroundColor(rmText)
                        .fixedSize(horizontal: false, vertical: true)
                    if podcast.isComingSoon {
                        Text("Скоро")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(rmAccentText)
                    } else {
                        Text(rmCount(podcast.episodes.count, "выпуск", "выпуска", "выпусков"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(rmTextSub)
                    }
                }
                Spacer(minLength: 0)
            }
            if !podcast.description.isEmpty {
                Text(podcast.description)
                    .font(.subheadline)
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }

    private func episodeRow(podcast: Podcast, episode: Episode) -> some View {
        let isCurrent = player.current?.kind == .episode &&
            player.current?.podcastId == podcast.id &&
            player.current?.episodeId == episode.id
        let expanded = expandedEpisodeId == episode.id
        let isPlayable = episode.previewURL != nil || isCurrent
        let meta = [episode.date, episode.duration].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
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
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(rmOnAccent)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(ScaleButtonStyle())
                .disabled(!isPlayable)
                .opacity(isPlayable ? 1 : 0.4)
                .accessibilityLabel(isCurrent && player.isPlaying ? "Пауза" : "Слушать выпуск \(episode.num)")

                VStack(alignment: .leading, spacing: 2) {
                    Text("Выпуск #\(episode.num)")
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmText)
                        .lineLimit(2)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.subheadline)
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
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Свернуть треклист" : "Показать треклист")
                }
            }
            if expanded && !episode.description.isEmpty {
                Text(episode.description)
                    .font(.subheadline)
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
        .padding(.vertical, 4)
    }
}
