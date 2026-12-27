import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let navigate: (AppRoute) -> Void

    @State private var channelId = "medved"
    @State private var dateKeyString = dateKey(Date())
    @State private var selectedHour: Int? = nil
    @State private var hours: [HourCount] = []
    @State private var items: [HistoryItem] = []
    @State private var loading = true
    @State private var error: String?

    private var selectedDate: Date { parseDateKey(dateKeyString) }

    private var todayKey: String { dateKey(Date()) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "История эфира", subtitle: "Что звучало")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.channels) { channel in
                            ChipButton(title: channel.name, selected: channelId == channel.id) {
                                channelId = channel.id
                                selectedHour = nil
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                dateNavigator
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                if dateKeyString != todayKey {
                    Button {
                        dateKeyString = todayKey
                        selectedHour = nil
                    } label: {
                        Text("Вернуться к сегодняшнему дню")
                            .font(rmFont(11, .bold))
                            .foregroundColor(rmOrange)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(rmOrange.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }
                if !hours.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ChipButton(title: "Все часы", selected: selectedHour == nil) {
                                selectedHour = nil
                            }
                            ForEach(hours) { hour in
                                ChipButton(
                                    title: String(format: "%02d:00 · %d", hour.hour, hour.count),
                                    selected: selectedHour == hour.hour
                                ) {
                                    selectedHour = hour.hour
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.top, 10)
                }
                VStack(spacing: 6) {
                    if let error = error {
                        ErrorBannerView(message: error)
                    }
                    if loading {
                        LoadingView(text: "Загружаем историю...")
                    } else if items.isEmpty && error == nil {
                        EmptyStateView(
                            title: "В этот час ничего не найдено",
                            subtitle: "Попробуйте выбрать другое время или день.",
                            systemImage: "clock.arrow.circlepath"
                        )
                    }
                    ForEach(items) { item in
                        MediaRow(
                            title: item.title,
                            subtitle: "\(item.artist) · \(formatTime(item.playedAt))",
                            coverURL: item.coverURL,
                            onTap: { navigate(.track(item.id)) },
                            leading: AnyView(
                                Text(formatTime(item.playedAt))
                                    .font(rmFont(11, .bold))
                                    .foregroundColor(rmOrange)
                            ),
                            trailing: AnyView(
                                Button {
                                    Task {
                                        if let track = try? await model.api.trackById(id: item.id),
                                           let url = track.customClipURL ?? track.previewURL {
                                            await MainActor.run {
                                                player.playPreview(
                                                    url: url,
                                                    title: item.title,
                                                    artist: item.artist,
                                                    artworkURL: item.coverURL
                                                )
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(rmOrange)
                                        .frame(width: 34, height: 34)
                                }
                                .buttonStyle(.plain)
                            )
                        )
                        .padding(.horizontal, 10)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .task(id: "\(channelId)-\(dateKeyString)") {
            selectedHour = nil
            if let result = try? await model.api.historyHours(channel: channelId, date: dateKeyString) {
                hours = result
            } else {
                hours = []
            }
        }
        .task(id: "\(channelId)-\(dateKeyString)-\(selectedHour ?? -1)") {
            loading = true
            error = nil
            do {
                let loaded = try await model.api.history(
                    channel: channelId,
                    date: dateKeyString,
                    hour: selectedHour,
                    limit: 250
                )
                items = loaded
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    items = []
                }
            }
            loading = false
        }
    }

    private var dateNavigator: some View {
        HStack {
            Button {
                if let previous = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) {
                    dateKeyString = dateKey(previous)
                    selectedHour = nil
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            VStack(spacing: 2) {
                Text(relativeDayLabel(selectedDate))
                    .font(rmFont(15, .heavy))
                    .foregroundColor(.white)
                Text(dateKeyString)
                    .font(rmFont(10, .regular))
                    .foregroundColor(rmTextSub)
            }
            .frame(maxWidth: .infinity)
            Button {
                if let next = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate) {
                    dateKeyString = dateKey(next)
                    selectedHour = nil
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 16).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(rmBorder, lineWidth: 1))
    }
}
