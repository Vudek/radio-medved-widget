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
    case home = "Главная"
    case history = "История"
    case podcasts = "Подкасты"
    case search = "Поиск"
    case profile = "Профиль"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .history: return "clock.arrow.circlepath"
        case .podcasts: return "mic.fill"
        case .search: return "magnifyingglass"
        case .profile: return "person.fill"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var tab: AppTab = .home
    @State private var path: [AppRoute] = []

    private var navigate: (AppRoute) -> Void {
        { route in path.append(route) }
    }

    private var goBack: () -> Void {
        { if !path.isEmpty { path.removeLast() } }
    }

    var body: some View {
        RmBackground {
            NavigationStack(path: $path) {
                VStack(spacing: 0) {
                    Group {
                        switch tab {
                        case .home:
                            HomeView(navigate: navigate, selectTab: { newTab in
                                tab = newTab
                                path.removeAll()
                            })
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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if model.player.current != nil {
                        MiniPlayerBar(onOpen: {
                            if path.last != .player { path.append(.player) }
                        })
                    }

                    if path.isEmpty {
                        bottomBar
                    }
                }
                .background(Color.clear)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: AppRoute.self) { route in
                    Group {
                        switch route {
                        case .chart:
                            ChartView(onBack: goBack, navigate: navigate)
                        case .new:
                            NewView(onBack: goBack, navigate: navigate)
                        case .favorites:
                            FavoritesView(onBack: goBack, navigate: navigate)
                        case .test:
                            TestView(
                                onBack: goBack,
                                navigate: navigate,
                                selectTab: { newTab in
                                    tab = newTab
                                    path.removeAll()
                                }
                            )
                        case .about:
                            AboutView(onBack: goBack)
                        case .equalizer:
                            EqualizerView(onBack: goBack)
                        case .player:
                            PlayerView(onBack: goBack, navigate: navigate)
                        case .track(let id):
                            TrackDetailView(trackId: id, onBack: goBack, navigate: navigate)
                        case .podcast(let id):
                            PodcastDetailView(podcastId: id, onBack: goBack, navigate: navigate)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
                }
            }
        }
        .sheet(isPresented: $model.showAuth) {
            AuthView()
                .environmentObject(model)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { item in
                Button {
                    tab = item
                    path.removeAll()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 46, height: 30)
                            .background(
                                Capsule().fill(tab == item ? rmOrange.opacity(0.16) : Color.clear)
                            )
                        Text(item.rawValue)
                            .font(rmFont(10, .semibold))
                    }
                    .foregroundColor(tab == item ? rmOrange : rmTextSub)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 7)
        .padding(.bottom, 4)
        .background(
            rmBgElev
                .ignoresSafeArea(edges: .bottom)
                .overlay(Rectangle().fill(rmBorder).frame(height: 1), alignment: .top)
        )
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var model: AppModel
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
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Button(action: onOpen) {
                        HStack(spacing: 10) {
                            if isLive {
                                ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: 42)
                            } else {
                                CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: 10)
                                    .frame(width: 42, height: 42)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    if isLive {
                                        Circle().fill(rmLive).frame(width: 6, height: 6)
                                    }
                                    Text(title.isEmpty ? "Сейчас играет" : title)
                                        .font(rmFont(13, .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                }
                                Text(subtitle)
                                    .font(rmFont(11, .regular))
                                    .foregroundColor(rmTextSub)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                    }
                    .buttonStyle(.plain)

                    if player.isBuffering {
                        ProgressView()
                            .tint(rmOrange)
                            .scaleEffect(0.75)
                            .frame(width: 38, height: 38)
                    } else {
                        Button {
                            player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        player.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 32, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                if !isLive && player.duration > 0 {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.10))
                            Capsule()
                                .fill(rmOrange)
                                .frame(width: proxy.size.width * min(max(player.position / player.duration, 0), 1))
                        }
                    }
                    .frame(height: 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                rmBgElev
                    .overlay(Rectangle().fill(rmBorder).frame(height: 1), alignment: .top)
            )
        }
    }
}
