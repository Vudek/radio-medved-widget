import SwiftUI
import Combine
import AppKit

// MARK: - Navigation model

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case history
    case podcasts
    case search
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Главная"
        case .history: return "История"
        case .podcasts: return "Подкасты"
        case .search: return "Поиск"
        case .profile: return "Профиль"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .history: return "clock.fill"
        case .podcasts: return "mic.fill"
        case .search: return "magnifyingglass"
        case .profile: return "person.fill"
        }
    }
}

/// Внутренние разделы, открываемые поверх текущей вкладки.
/// Собственный стек путей заменяет NavigationStack: так у компактного окна
/// без системной панели навигации всегда есть своя кнопка «Назад».
enum WidgetRoute: Hashable {
    case player
    case equalizer
    case chart
    case new
    case favorites
    case test
    case about
    case track(Int)
    case podcast(String)

    var title: String {
        switch self {
        case .player: return "Плеер"
        case .equalizer: return "Эквалайзер"
        case .chart: return "Чарт"
        case .new: return "Новинки"
        case .favorites: return "Избранное"
        case .test: return "Тест треков"
        case .about: return "О проекте"
        case .track: return "Трек"
        case .podcast: return "Подкаст"
        }
    }
}

/// Запрос навигации из строки состояния или команд меню.
enum PendingSection: String, Equatable {
    case home
    case history
    case podcasts
    case search
    case profile
    case player
    case equalizer
    case chart
    case new
    case favorites
    case test
    case about
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer

    @State private var selectedTab: AppTab = .home
    @State private var paths: [AppTab: [WidgetRoute]] = [:]
    @State private var contrastRevision = 0

    private var currentPath: [WidgetRoute] { paths[selectedTab] ?? [] }
    private var topRoute: WidgetRoute? { currentPath.last }

    var body: some View {
        ZStack {
            RmBackground {
                VStack(spacing: 0) {
                    widgetHeader
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if player.current != nil && topRoute != .player {
                        MiniPlayerBar {
                            openRoute(.player)
                        }
                    }
                    WidgetTabBar(selection: selectedTab, onSelect: selectTab)
                }
                // Смена системного Increase Contrast пересоздаёт поддерево,
                // чтобы динамические NSColor-токены перечитали флаг контраста.
                .id(contrastRevision)
            }
        }
        .background(WindowConfigurator(alwaysOnTop: model.alwaysOnTop))
        .sheet(isPresented: $model.showAuth) {
            AuthView()
                .environmentObject(model)
                .environmentObject(model.player)
                .environmentObject(model.equalizer)
                .environmentObject(model.lanSync)
        }
        .onAppear { consumePendingSection() }
        .onChange(of: model.pendingSection) { _ in
            consumePendingSection()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
            contrastRevision += 1
        }
    }

    // MARK: Chrome

    private var widgetHeader: some View {
        HStack(spacing: 2) {
            // Слева оставлено место под системные кнопки окна (закрыть,
            // свернуть, развернуть), которые рисуются поверх контента.
            Spacer().frame(width: RmMetrics.trafficLightInset)
            if let route = topRoute {
                RmIconButton(
                    systemName: "chevron.left",
                    accessibilityLabel: "Назад",
                    size: 16,
                    tint: rmAccentText
                ) {
                    goBack()
                }
                Text(route.title)
                    .font(rmFont(20, .heavy))
                    .foregroundColor(rmText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if route != .equalizer {
                    RmIconButton(
                        systemName: "waveform",
                        accessibilityLabel: "Эквалайзер",
                        size: 17,
                        tint: rmAccentText
                    ) {
                        openRoute(.equalizer)
                    }
                } else {
                    Color.clear
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
            } else {
                brandButton
                Spacer(minLength: 4)
                RmIconButton(
                    systemName: "waveform",
                    accessibilityLabel: "Эквалайзер",
                    size: 17,
                    tint: rmAccentText
                ) {
                    navigate(.equalizer)
                }
                moreMenu
            }
        }
        .padding(.trailing, 8)
        .frame(height: 48)
    }

    private var brandButton: some View {
        let asset = NewYearEvent.isActive() ? "NewYearLogo" : "ChannelMedved"
        return Button {
            selectTab(.home)
        } label: {
            HStack(spacing: 8) {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                    .padding(3)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: "#121212")))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(rmBorder, lineWidth: 1))
                    .accessibilityHidden(true)
                Text("Radio Medved")
                    .font(rmFont(20, .heavy))
                    .foregroundColor(rmText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Radio Medved, на главную")
    }

    private var moreMenu: some View {
        Menu {
            Button {
                openRoute(.player)
            } label: {
                Label("Плеер", systemImage: "play.circle")
            }
            Button {
                openRoute(.equalizer)
            } label: {
                Label("Эквалайзер", systemImage: "waveform")
            }
            Button {
                openRoute(.about)
            } label: {
                Label("О проекте", systemImage: "info.circle")
            }
            Divider()
            Toggle("Поверх всех окон", isOn: $model.alwaysOnTop)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(rmText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Дополнительно")
        .help("Дополнительно")
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let route = topRoute {
            destination(route)
        } else {
            tabRoot(selectedTab)
        }
    }

    @ViewBuilder
    private func tabRoot(_ tab: AppTab) -> some View {
        switch tab {
        case .home:
            HomeView(navigate: navigate, selectTab: selectTab)
        case .history:
            HistoryView(navigate: navigate)
        case .podcasts:
            PodcastsView(navigate: navigate)
        case .search:
            SearchView(navigate: navigate)
        case .profile:
            ProfileView(navigate: navigate)
        }
    }

    @ViewBuilder
    private func destination(_ route: WidgetRoute) -> some View {
        switch route {
        case .player:
            PlayerView(navigate: navigate)
        case .equalizer:
            EqualizerView()
        case .chart:
            ChartView(navigate: navigate)
        case .new:
            NewView(navigate: navigate)
        case .favorites:
            FavoritesView(navigate: navigate)
        case .test:
            TestView(selectTab: selectTab)
        case .about:
            AboutView()
        case .track(let id):
            TrackDetailView(trackId: id, navigate: navigate)
        case .podcast(let id):
            PodcastDetailView(podcastId: id, navigate: navigate)
        }
    }

    // MARK: Navigation actions

    private func navigate(_ route: WidgetRoute) {
        paths[selectedTab, default: []].append(route)
    }

    private func selectTab(_ tab: AppTab) {
        paths[tab] = []
        selectedTab = tab
    }

    private func openRoute(_ route: WidgetRoute) {
        let path = currentPath
        if let index = path.firstIndex(of: route) {
            paths[selectedTab] = Array(path.prefix(through: index))
        } else {
            paths[selectedTab, default: []].append(route)
        }
    }

    private func goBack() {
        guard var path = paths[selectedTab], !path.isEmpty else { return }
        path.removeLast()
        paths[selectedTab] = path
        RmHaptics.selection()
    }

    private func consumePendingSection() {
        guard let section = model.pendingSection else { return }
        apply(section)
        Task { @MainActor in
            if model.pendingSection == section {
                model.pendingSection = nil
            }
        }
    }

    private func apply(_ section: PendingSection) {
        switch section {
        case .home:
            selectTab(.home)
        case .history:
            selectTab(.history)
        case .podcasts:
            selectTab(.podcasts)
        case .search:
            selectTab(.search)
        case .profile:
            selectTab(.profile)
        case .player:
            openRoute(.player)
        case .equalizer:
            openRoute(.equalizer)
        case .chart:
            openRoute(.chart)
        case .new:
            openRoute(.new)
        case .favorites:
            openRoute(.favorites)
        case .test:
            openRoute(.test)
        case .about:
            openRoute(.about)
        }
    }
}

// MARK: - Tab bar

struct WidgetTabBar: View {
    let selection: AppTab
    let onSelect: (AppTab) -> Void

    var body: some View {
        VStack(spacing: 0) {
            RmDivider()
            HStack(spacing: 0) {
                ForEach(AppTab.allCases) { tab in
                    let selected = tab == selection
                    Button {
                        onSelect(tab)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 17, weight: .semibold))
                                .frame(height: 20)
                            Text(tab.title)
                                .rmTypography(.caption2, weight: selected ? .semibold : .medium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundColor(selected ? rmAccentText : rmTextSub)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)
            .padding(.bottom, 6)
        }
        .background(rmBgElev)
    }
}

// MARK: - Mini player

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: AudioPlayer
    let onOpen: () -> Void

    var body: some View {
        if let current = player.current {
            let isLive = current.kind == .live
            let title = isLive
                ? (player.metadataTitle.isEmpty ? current.title : player.metadataTitle)
                : current.title
            let subtitle = isLive
                ? (player.metadataArtist.isEmpty ? current.artist : player.metadataArtist)
                : current.artist
            let accessibilityTitle = title.isEmpty ? (isLive ? "Прямой эфир" : "Без названия") : title
            VStack(spacing: 0) {
                RmDivider()
                HStack(spacing: 8) {
                    Button(action: onOpen) {
                        HStack(spacing: 10) {
                            if isLive {
                                ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: 40)
                            } else {
                                CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: 10)
                                    .frame(width: 40, height: 40)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    if isLive {
                                        Circle()
                                            .fill(rmLive)
                                            .frame(width: 7, height: 7)
                                            .accessibilityHidden(true)
                                    }
                                    Text(title.isEmpty ? "Сейчас играет" : title)
                                        .rmTypography(.subheadline, weight: .semibold)
                                        .foregroundColor(rmText)
                                        .lineLimit(1)
                                }
                                Text(subtitle.isEmpty ? (isLive ? "Прямой эфир" : "") : subtitle)
                                    .rmTypography(.caption)
                                    .foregroundColor(rmTextSub)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Сейчас играет: \(accessibilityTitle)")
                    .accessibilityValue(miniPlayerAccessibilityValue(current: current, isLive: isLive, subtitle: subtitle))
                    .accessibilityHint("Открыть плеер")

                    if player.isBuffering {
                        ProgressView()
                            .tint(rmAccentText)
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Буферизация")
                    } else {
                        RmIconButton(
                            systemName: player.isPlaying ? "pause.fill" : "play.fill",
                            accessibilityLabel: player.isPlaying ? "Пауза" : "Продолжить воспроизведение",
                            size: 17,
                            tint: rmText
                        ) {
                            player.togglePlayPause()
                            RmHaptics.impact(.light)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial)

                if !isLive && player.duration > 0 {
                    ProgressView(value: min(max(player.position, 0), player.duration), total: player.duration)
                        .progressViewStyle(.linear)
                        .tint(rmAccentText)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func miniPlayerAccessibilityValue(
        current: PlaybackDescriptor,
        isLive: Bool,
        subtitle: String
    ) -> String {
        let state: String
        if player.isBuffering {
            state = "буферизация"
        } else if player.isPlaying {
            state = "играет"
        } else {
            state = "пауза"
        }
        var parts: [String] = []
        let artist = subtitle.isEmpty ? (isLive ? "Прямой эфир" : "Без исполнителя") : subtitle
        parts.append(artist)
        if isLive, !current.title.isEmpty, current.title != artist {
            parts.append(current.title)
        }
        parts.append(state)
        return parts.joined(separator: ", ")
    }
}
