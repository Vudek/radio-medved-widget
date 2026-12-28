import SwiftUI

enum AppRoute: Hashable {
    case chart
    case new
    case favorites
    case test
    case about
    case equalizer
    case player
    case track(Int)
    case podcast(String)
}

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

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedTab: AppTab = .home
    @State private var paths: [AppTab: [AppRoute]] = [:]

    private func pathBinding(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding(
            get: { paths[tab] ?? [] },
            set: { paths[tab] = $0 }
        )
    }

    private func navigate(_ route: AppRoute) {
        paths[selectedTab, default: []].append(route)
    }

    private func selectTab(_ tab: AppTab) {
        paths[tab] = []
        selectedTab = tab
    }

    private func openPlayer() {
        let currentPath = paths[selectedTab] ?? []
        if let index = currentPath.firstIndex(of: .player) {
            paths[selectedTab] = Array(currentPath.prefix(through: index))
        } else {
            paths[selectedTab, default: []].append(.player)
        }
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                regularLayout
            } else {
                compactTabs
            }
        }
        .tint(rmAccentText)
        .sheet(isPresented: $model.showAuth) {
            AuthView()
                .environmentObject(model)
        }
    }

    /// iPhone и узкий Split View: нативная панель вкладок и мини-плеер над ней.
    private var compactTabs: some View {
        TabView(selection: $selectedTab) {
            ForEach(AppTab.allCases) { tab in
                tabStack(tab)
                    .tabItem {
                        Label(tab.title, systemImage: tab.icon)
                    }
                    .tag(tab)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.player.current != nil {
                MiniPlayerBar(onOpen: openPlayer)
            }
        }
    }

    /// iPad, Split View и Stage Manager: постоянная левая панель и контент выбранной вкладки.
    private var regularLayout: some View {
        GeometryReader { proxy in
            let wideSidebar = proxy.size.width >= RmAdaptive.fullSidebarMinWidth
            HStack(spacing: 0) {
                RmSidebar(selectedTab: $selectedTab, wide: wideSidebar, selectTab: selectTab)
                    .frame(width: wideSidebar ? RmAdaptive.sidebarWidth : RmAdaptive.railWidth)
                Divider()
                VStack(spacing: 0) {
                    tabStack(selectedTab)
                        .id(selectedTab)
                    if model.player.current != nil {
                        MiniPlayerBar(onOpen: openPlayer)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(rmBg.ignoresSafeArea())
    }

    private func tabStack(_ tab: AppTab) -> some View {
        NavigationStack(path: pathBinding(for: tab)) {
            tabRoot(tab)
                .navigationDestination(for: AppRoute.self) { route in
                    destination(for: route)
                }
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
    private func destination(for route: AppRoute) -> some View {
        switch route {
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
        case .equalizer:
            EqualizerView()
        case .player:
            PlayerView(navigate: navigate)
        case .track(let id):
            TrackDetailView(trackId: id, navigate: navigate)
        case .podcast(let id):
            PodcastDetailView(podcastId: id, navigate: navigate)
        }
    }
}

/// Левая панель вкладок для iPad: с подписями в широком окне и компактная в портрете.
private struct RmSidebar: View {
    @Binding var selectedTab: AppTab
    let wide: Bool
    let selectTab: (AppTab) -> Void

    var body: some View {
        VStack(alignment: wide ? .leading : .center, spacing: 10) {
            HStack(spacing: 10) {
                ChannelLogo(channelId: "medved", url: nil, size: 44)
                if wide {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Radio Medved")
                            .font(rmFont(18, .heavy))
                            .foregroundColor(rmText)
                            .lineLimit(1)
                        Text("Прямой эфир")
                            .font(.caption)
                            .foregroundColor(rmTextSub)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
            .padding(.horizontal, wide ? 16 : 0)
            .padding(.top, 12)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Radio Medved")

            Divider()

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(AppTab.allCases) { tab in
                        sidebarButton(tab)
                    }
                }
                .padding(.horizontal, wide ? 10 : 6)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(rmBgElev.ignoresSafeArea(edges: .vertical))
    }

    private func sidebarButton(_ tab: AppTab) -> some View {
        let selected = selectedTab == tab
        return Button {
            selectTab(tab)
            RmHaptics.selection()
        } label: {
            Group {
                if wide {
                    HStack(spacing: 12) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 28)
                        Text(tab.title)
                            .font(.body.weight(selected ? .semibold : .regular))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(selected ? rmOnAccent : rmText)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(selected ? rmAccentFill : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 19, weight: .semibold))
                            .frame(width: 28, height: 28)
                        Text(tab.title)
                            .font(.caption2.weight(selected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundColor(selected ? rmAccentText : rmTextSub)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(selected ? rmAccentFill.opacity(0.14) : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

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
                HStack(spacing: 8) {
                    Button(action: onOpen) {
                        HStack(spacing: 10) {
                            if isLive {
                                ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: 44)
                            } else {
                                CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: 10)
                                    .frame(width: 44, height: 44)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    if isLive {
                                        Circle()
                                            .fill(rmLive)
                                            .frame(width: 8, height: 8)
                                            .accessibilityHidden(true)
                                    }
                                    Text(title.isEmpty ? "Сейчас играет" : title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(rmText)
                                        .lineLimit(1)
                                }
                                Text(subtitle.isEmpty ? (isLive ? "Прямой эфир" : "") : subtitle)
                                    .font(.caption)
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
                            size: 18,
                            tint: rmText
                        ) {
                            player.togglePlayPause()
                            RmHaptics.impact(.light)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: RmAdaptive.contentMaxWidth)

                if !isLive && player.duration > 0 {
                    ProgressView(value: min(max(player.position, 0), player.duration), total: player.duration)
                        .progressViewStyle(.linear)
                        .tint(rmAccentText)
                        .accessibilityHidden(true)
                        .frame(maxWidth: RmAdaptive.contentMaxWidth)
                }
            }
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Divider()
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
