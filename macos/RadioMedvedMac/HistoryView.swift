import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (WidgetRoute) -> Void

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

    private var hourOptions: [RmMenuOption] {
        [RmMenuOption(id: "all", title: "Весь день")] + hours.map { hour in
            RmMenuOption(id: String(hour.hour), title: String(format: "%02d:00 · %d", hour.hour, hour.count))
        }
    }

    private var hourValue: String {
        selectedHour.map(String.init) ?? "all"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RmListCard {
                    VStack(alignment: .leading, spacing: 10) {
                        ChannelSegmentedPicker(channelId: $channelId)
                        dateNavigator
                        HStack(spacing: 8) {
                            RmMenuPicker(
                                title: "Время",
                                value: hourValue,
                                options: hourOptions,
                                onSelect: { newValue in
                                    selectedHour = newValue == "all" ? nil : Int(newValue)
                                }
                            )
                            Spacer(minLength: 4)
                        }
                    }
                    .padding(12)
                }

                if let actionError = actionError {
                    ErrorBannerView(message: actionError)
                }

                if loading {
                    LoadingView(text: "Загружаем историю…")
                } else if let error = error {
                    VStack(alignment: .leading, spacing: 10) {
                        ErrorBannerView(message: error)
                        SecondaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                            reloadToken += 1
                            RmHaptics.selection()
                        }
                    }
                } else if items.isEmpty {
                    EmptyStateView(
                        title: "В это время ничего не найдено",
                        subtitle: "Выберите другой час или день.",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .rmCard(padding: 8)
                } else {
                    RmListCard {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            MediaRow(
                                title: item.title,
                                subtitle: item.artist,
                                coverURL: item.coverURL,
                                onTap: { navigate(.track(item.id)) },
                                leading: AnyView(
                                    Text(formatTime(item.playedAt))
                                        .rmTypography(.footnote, weight: .semibold, monospacedDigits: true)
                                        .foregroundColor(rmAccentText)
                                        .frame(minWidth: 40, alignment: .leading)
                                ),
                                trailing: AnyView(
                                    RmIconButton(
                                        systemName: "play.fill",
                                        accessibilityLabel: "Слушать \(item.title)",
                                        tint: rmAccentText
                                    ) {
                                        play(item)
                                    }
                                ),
                                showsDisclosure: true
                            )
                            .padding(.horizontal, 8)
                            if index < items.count - 1 {
                                RmDivider(leading: 104)
                            }
                        }
                    }
                }

                if !loading && error == nil && !items.isEmpty {
                    RmFootnote(text: "\(rmCount(items.count, "трек", "трека", "треков")) · \(relativeDayLabel(selectedDate))")
                } else if hours.isEmpty && !loading && error == nil {
                    RmFootnote(text: "Выберите канал и день, чтобы увидеть, что звучало в эфире.")
                }
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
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

    private var dateNavigator: some View {
        HStack(spacing: 8) {
            RmIconButton(systemName: "chevron.left", accessibilityLabel: "Предыдущий день") {
                changeDay(-1)
            }
            VStack(spacing: 2) {
                Text(relativeDayLabel(selectedDate))
                    .rmTypography(.body, weight: .semibold)
                    .foregroundColor(rmText)
                Text(dateKeyString)
                    .rmTypography(.caption)
                    .foregroundColor(rmTextSub)
                if dateKeyString != todayKey {
                    Button("Вернуться к сегодня") {
                        dateKeyString = todayKey
                        selectedHour = nil
                    }
                    .rmTypography(.footnote, weight: .semibold)
                    .foregroundColor(rmAccentText)
                    .frame(minHeight: 32)
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            RmIconButton(systemName: "chevron.right", accessibilityLabel: "Следующий день") {
                changeDay(1)
            }
        }
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmFieldFill.opacity(0.55)))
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
