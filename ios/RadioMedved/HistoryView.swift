import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void

    @State private var channelId = "medved"
    @State private var dateKeyString = dateKey(Date())
    @State private var selectedHour: Int? = nil
    @State private var hours: [HourCount] = []
    @State private var items: [HistoryItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var actionError: String?
    @State private var reloadToken = 0

    private var selectedDate: Date { parseDateKey(dateKeyString) }
    private var todayKey: String { dateKey(Date()) }
    private var moscowCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone.current
        return calendar
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideContent
            } else {
                compactContent
            }
        }
        .navigationTitle("История")
        .navigationBarTitleDisplayMode(.large)
        .task(id: "\(channelId)-\(dateKeyString)") {
            selectedHour = nil
            let result = try? await model.api.historyHours(channel: channelId, date: dateKeyString)
            guard !Task.isCancelled else { return }
            hours = result ?? []
        }
        .task(id: "\(channelId)-\(dateKeyString)-\(selectedHour ?? -1)-\(reloadToken)") {
            loading = true
            error = nil
            do {
                let loaded = try await model.api.history(
                    channel: channelId,
                    date: dateKeyString,
                    hour: selectedHour,
                    limit: 250
                )
                if !Task.isCancelled {
                    items = loaded
                    loading = false
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    items = []
                    loading = false
                }
            }
        }
    }

    /// iPhone: системный список с фильтрами и строками.
    private var compactContent: some View {
        List {
            Section {
                Picker("Канал", selection: $channelId) {
                    ForEach(model.channels) { channel in
                        Text(channel.name).tag(channel.id)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Канал")

                dateNavigator

                hourPicker
            } footer: {
                historyFooter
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
                    LoadingView(text: "Загружаем историю…")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        retryButton
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if items.isEmpty {
                    EmptyStateView(
                        title: "В это время ничего не найдено",
                        subtitle: "Выберите другой час или день.",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(items) { item in
                        MediaRow(
                            title: item.title,
                            subtitle: item.artist,
                            coverURL: item.coverURL,
                            onTap: { navigate(.track(item.id)) },
                            leading: AnyView(timeLabel(item)),
                            trailing: AnyView(playButton(item)),
                            showsDisclosure: true
                        )
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    /// iPad и широкий Split View: карточка фильтров и многоколоночная сетка треков.
    private var wideContent: some View {
        RmWideScroll(spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    channelPicker
                    hourPicker
                    historyFooter
                }
                .rmCard(padding: 16)

                dateNavigator
                    .rmCard(padding: 12)
                    .frame(maxWidth: 320)
            }

            if let actionError = actionError {
                ErrorBannerView(message: actionError)
            }

            if loading {
                LoadingView(text: "Загружаем историю…")
            } else if let error = error {
                VStack(alignment: .leading, spacing: 10) {
                    ErrorBannerView(message: error)
                    retryButton
                        .frame(maxWidth: 220)
                }
            } else if items.isEmpty {
                EmptyStateView(
                    title: "В это время ничего не найдено",
                    subtitle: "Выберите другой час или день.",
                    systemImage: "clock.arrow.circlepath"
                )
                .rmCard(padding: 16)
            } else {
                LazyVGrid(
                    columns: RmAdaptive.gridColumns(minimum: dynamicTypeSize.isAccessibilitySize ? 360 : 280),
                    spacing: 12
                ) {
                    ForEach(items) { item in
                        MediaCard(
                            title: item.title,
                            subtitle: item.artist,
                            coverURL: item.coverURL,
                            onTap: { navigate(.track(item.id)) },
                            leading: AnyView(timeLabel(item)),
                            trailing: AnyView(playButton(item))
                        )
                    }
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

    private var hourPicker: some View {
        Picker("Время", selection: $selectedHour) {
            Text("Весь день").tag(Int?.none)
            ForEach(hours) { hour in
                Text(String(format: "%02d:00 · %d", hour.hour, hour.count))
                    .tag(Optional(hour.hour))
            }
        }
        .pickerStyle(.menu)
        .tint(rmAccentText)
    }

    @ViewBuilder
    private var historyFooter: some View {
        if hours.isEmpty {
            Text("Выберите канал и день, чтобы увидеть, что звучало в эфире.")
                .font(.footnote)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        } else if !items.isEmpty {
            Text(rmCount(items.count, "трек", "трека", "треков"))
                .font(.footnote)
                .foregroundColor(rmTextSub)
        }
    }

    private var retryButton: some View {
        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
            reloadToken += 1
            RmHaptics.selection()
        }
    }

    private func timeLabel(_ item: HistoryItem) -> some View {
        Text(formatTime(item.playedAt))
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundColor(rmAccentText)
            .frame(minWidth: 40, alignment: .leading)
    }

    private func playButton(_ item: HistoryItem) -> some View {
        RmIconButton(
            systemName: "play.fill",
            accessibilityLabel: "Слушать \(item.title)",
            tint: rmAccentText
        ) {
            play(item)
        }
    }

    private var dateNavigator: some View {
        HStack(spacing: 8) {
            RmIconButton(systemName: "chevron.left", accessibilityLabel: "Предыдущий день") {
                changeDay(-1)
            }
            VStack(spacing: 2) {
                Text(relativeDayLabel(selectedDate))
                    .font(.body.weight(.semibold))
                    .foregroundColor(rmText)
                Text(dateKeyString)
                    .font(.caption)
                    .foregroundColor(rmTextSub)
                if dateKeyString != todayKey {
                    Button("Вернуться к сегодня") {
                        dateKeyString = todayKey
                        selectedHour = nil
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            RmIconButton(systemName: "chevron.right", accessibilityLabel: "Следующий день") {
                changeDay(1)
            }
        }
    }

    private func changeDay(_ offset: Int) {
        if let date = moscowCalendar.date(byAdding: .day, value: offset, to: selectedDate) {
            dateKeyString = dateKey(date)
            selectedHour = nil
        }
    }

    private func play(_ item: HistoryItem) {
        actionError = nil
        RmHaptics.impact(.light)
        Task {
            do {
                guard let track = try await model.api.trackById(id: item.id),
                      let url = track.customClipURL ?? track.previewURL else {
                    actionError = "Для этого трека пока нет превью."
                    RmHaptics.error()
                    return
                }
                player.playPreview(
                    url: url,
                    title: item.title,
                    artist: item.artist,
                    artworkURL: item.coverURL,
                    mediaId: "preview:track:\(item.id)"
                )
            } catch {
                actionError = error.localizedDescription
                RmHaptics.error()
            }
        }
    }
}
