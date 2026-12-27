import SwiftUI
import AVKit
import UIKit

struct PlayerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let navigate: (AppRoute) -> Void

    var body: some View {
        RmBackground {
            ScrollView {
                VStack(spacing: 18) {
                    if let current = player.current {
                        playerContent(current)
                    } else {
                        emptyContent
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Плеер")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                RoutePickerButton()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Выбрать аудиовыход")
            }
        }
    }

    private var emptyContent: some View {
        VStack(spacing: 16) {
            EmptyStateView(
                title: "Сейчас ничего не играет",
                subtitle: "Включите прямой эфир Radio Medved или Zoomer Radio.",
                systemImage: "headphones"
            )
            PrimaryPillButton(title: "Включить эфир", icon: "play.fill") {
                let channel = model.channels.first ?? Channel.fallback[0]
                player.playLive(channel: channel, quality: "320")
                RmHaptics.impact(.light)
            }
            .frame(maxWidth: 320)
        }
    }

    private func playerContent(_ current: PlaybackDescriptor) -> some View {
        let isLive = current.kind == .live
        let title = isLive && !player.metadataTitle.isEmpty ? player.metadataTitle : current.title
        let artist = isLive && !player.metadataArtist.isEmpty ? player.metadataArtist : current.artist
        return VStack(spacing: 16) {
            artwork(current, isLive: isLive)

            VStack(spacing: 6) {
                Text(title.isEmpty ? (isLive ? "Прямой эфир" : "Без названия") : title)
                    .font(.title2.weight(.bold))
                    .foregroundColor(rmText)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(artist.isEmpty ? "Radio Medved" : artist)
                    .font(.subheadline)
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if isLive {
                    let channelName = model.channels.first(where: { $0.id == current.channelId })?.name
                        ?? (current.channelId ?? "Medved")
                    Text("\(channelName) · AAC \(current.quality ?? "320")")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmAccentText)
                } else if current.kind == .episode {
                    Text("Подкаст")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmAccentText)
                } else if current.kind == .preview {
                    Text("Превью трека")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmAccentText)
                }
            }

            if let playbackError = player.errorMessage {
                ErrorBannerView(message: playbackError)
            }

            if !isLive && player.duration > 0 {
                seekControls
            }

            playbackControls(isLive: isLive)

            if isLive {
                liveChannelSwitcher(current)
            }

            if !isLive {
                SecondaryPillButton(title: "Остановить воспроизведение", icon: "stop.fill") {
                    player.stop()
                    RmHaptics.impact(.light)
                }
            }

            volumeCard

            SecondaryPillButton(title: "Открыть эквалайзер", icon: "waveform") {
                navigate(.equalizer)
            }
        }
    }

    @ViewBuilder
    private func artwork(_ current: PlaybackDescriptor, isLive: Bool) -> some View {
        if isLive {
            ZStack(alignment: .topLeading) {
                ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: 220)
                    .frame(width: 220, height: 220)
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                    Text("В ЭФИРЕ")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(rmLive))
                .padding(10)
            }
            .frame(width: 220, height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Прямой эфир. \(current.title)")
        } else {
            CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: 24)
                .frame(width: 240, height: 240)
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(rmBorder, lineWidth: 1))
        }
    }

    private var seekControls: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { min(max(player.position, 0), max(player.duration, 1)) },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(player.duration, 1)
            )
            .tint(rmAccentFill)
            .accessibilityLabel("Позиция воспроизведения")
            .accessibilityValue("\(formatDuration(player.position)) из \(formatDuration(player.duration))")
            HStack {
                Text(formatDuration(player.position))
                Spacer()
                Text(formatDuration(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(rmTextSub)
        }
        .frame(maxWidth: .infinity)
    }

    private func playbackControls(isLive: Bool) -> some View {
        HStack(spacing: 20) {
            if isLive {
                RmIconButton(
                    systemName: "backward.end.fill",
                    accessibilityLabel: "Предыдущая станция",
                    size: 22,
                    tint: rmText
                ) {
                    player.playPreviousStation()
                    RmHaptics.impact(.light)
                }
            } else {
                RmIconButton(
                    systemName: "gobackward.10",
                    accessibilityLabel: "Назад на 10 секунд",
                    size: 24,
                    tint: rmText
                ) {
                    player.seek(to: max(0, player.position - 10))
                    RmHaptics.selection()
                }
            }

            mainPlayButton

            if isLive {
                RmIconButton(
                    systemName: "forward.end.fill",
                    accessibilityLabel: "Следующая станция",
                    size: 22,
                    tint: rmText
                ) {
                    player.playNextStation()
                    RmHaptics.impact(.light)
                }
            } else {
                RmIconButton(
                    systemName: "goforward.10",
                    accessibilityLabel: "Вперёд на 10 секунд",
                    size: 24,
                    tint: rmText
                ) {
                    let target = player.duration > 0
                        ? min(player.duration, player.position + 10)
                        : player.position + 10
                    player.seek(to: target)
                    RmHaptics.selection()
                }
            }
        }
    }

    private var mainPlayButton: some View {
        Button {
            player.togglePlayPause()
            RmHaptics.impact(.medium)
        } label: {
            ZStack {
                Circle()
                    .fill(rmAccentFill)
                    .frame(width: 72, height: 72)
                if player.isBuffering {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: rmOnAccent))
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(rmOnAccent)
                }
            }
            .frame(width: 72, height: 72)
            .contentShape(Circle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(player.isBuffering ? "Буферизация" : (player.isPlaying ? "Пауза" : "Продолжить воспроизведение"))
    }

    @ViewBuilder
    private func liveChannelSwitcher(_ current: PlaybackDescriptor) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                ForEach(model.channels) { channel in
                    ChipButton(title: channel.name, selected: current.channelId == channel.id) {
                        switchChannel(channel, current: current)
                    }
                }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(model.channels) { channel in
                    ChipButton(title: channel.name, selected: current.channelId == channel.id) {
                        switchChannel(channel, current: current)
                    }
                }
            }
        }
    }

    private func switchChannel(_ channel: Channel, current: PlaybackDescriptor) {
        let quality = channel.id == "zoomer" ? "320" : (current.quality ?? "320")
        player.playLive(channel: channel, quality: quality)
        RmHaptics.impact(.light)
    }

    private var volumeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                RmIconButton(
                    systemName: player.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    accessibilityLabel: player.volume <= 0.01 ? "Включить звук" : "Выключить звук",
                    size: 16,
                    tint: rmTextSub
                ) {
                    player.setVolume(player.volume > 0.01 ? 0 : 0.8)
                    RmHaptics.selection()
                }
                Slider(
                    value: Binding(
                        get: { Double(player.volume) },
                        set: { player.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
                .tint(rmAccentFill)
                .accessibilityLabel("Уровень радио")
                .accessibilityValue("\(Int((player.volume * 100).rounded())) процентов")
                Text("\(Int((player.volume * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(rmTextSub)
                    .frame(width: 42, alignment: .trailing)
            }
            Text("Уровень радио синхронизируется с аккаунтом. Системная громкость и аудиовыход — в Пункте управления или кнопкой маршрута в верхней панели.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 12, cornerRadius: 16)
    }
}

private struct RoutePickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .label
        view.activeTintColor = .label
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    @State private var copiedEmail = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 14) {
                        ChannelLogo(channelId: "medved", url: nil, size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.settings.infoAboutTitle.isEmpty ? "Medved" : model.settings.infoAboutTitle)
                                .font(rmFont(20, .heavy))
                                .foregroundColor(rmText)
                            if !model.settings.aboutText.isEmpty {
                                Text(model.settings.aboutText)
                                    .font(.subheadline)
                                    .foregroundColor(rmTextSub)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !model.settings.infoAboutText.isEmpty {
                        Text(model.settings.infoAboutText)
                            .font(.body)
                            .foregroundColor(rmText)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Сайт и поддержка") {
                LinkRow(
                    title: "Официальный сайт",
                    subtitle: "radiomedved.ru",
                    systemImage: "safari.fill",
                    urlString: "https://www.radiomedved.ru"
                )
                if !model.settings.infoContactsText.isEmpty {
                    Text(model.settings.infoContactsText)
                        .font(.subheadline)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.settings.infoVk.isEmpty {
                    LinkRow(
                        title: "ВКонтакте",
                        subtitle: "Сообщество радио",
                        assetImage: "VK",
                        urlString: model.settings.infoVk
                    )
                }
                if !model.settings.infoTg.isEmpty {
                    LinkRow(
                        title: "Telegram",
                        subtitle: "Новости и анонсы",
                        assetImage: "Telegram",
                        urlString: model.settings.infoTg
                    )
                }
                LinkRow(
                    title: "Связь с разработчиком",
                    subtitle: "@vudekosu · обновления и обратная связь",
                    assetImage: "Telegram",
                    urlString: "https://t.me/vudekosu"
                )
                if !model.settings.infoEmail.isEmpty {
                    Button {
                        copyEmail()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "envelope.fill")
                                .font(.body.weight(.semibold))
                                .foregroundColor(rmAccentText)
                                .frame(width: 28)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Email")
                                    .font(.body.weight(.semibold))
                                    .foregroundColor(rmText)
                                Text(model.settings.infoEmail)
                                    .font(.footnote)
                                    .foregroundColor(rmTextSub)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Text(copiedEmail ? "Скопировано" : "Копировать")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(rmAccentText)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(copiedEmail ? "Email скопирован" : "Скопировать email \(model.settings.infoEmail)")
                }
                if model.settings.showDonation {
                    LinkRow(
                        title: "Поддержать радио",
                        subtitle: "dalink.to/radiomedved",
                        systemImage: "heart.fill",
                        urlString: model.settings.donationURL
                    )
                }
            }

            Section {
                if !model.settings.infoRightsText.isEmpty {
                    Text(model.settings.infoRightsText)
                        .font(.subheadline)
                        .foregroundColor(rmTextSub)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text(model.settings.infoRightsTitle.isEmpty ? "Правообладателям" : model.settings.infoRightsTitle)
            }

            Section {
                Text("Radio Medved для iOS · версия \(AppInfo.version)")
                    .font(.footnote)
                    .foregroundColor(rmTextSub)
                Text("Потоки, метаданные, обложки, каталог и аккаунт — с официального сайта radiomedved.ru. Названия, логотипы, контент и аудиопотоки принадлежат их правообладателям.")
                    .font(.caption)
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("О проекте")
        .navigationBarTitleDisplayMode(.large)
    }

    private func copyEmail() {
        UIPasteboard.general.string = model.settings.infoEmail
        copiedEmail = true
        RmHaptics.selection()
        UIAccessibility.post(notification: .announcement, argument: "Email скопирован")
    }
}

private enum LinkRowIcon {
    case system(String)
    case asset(String)
}

private struct LinkRow: View {
    let title: String
    let subtitle: String
    let icon: LinkRowIcon
    let urlString: String

    init(title: String, subtitle: String, systemImage: String, urlString: String) {
        self.title = title
        self.subtitle = subtitle
        self.icon = .system(systemImage)
        self.urlString = urlString
    }

    init(title: String, subtitle: String, assetImage: String, urlString: String) {
        self.title = title
        self.subtitle = subtitle
        self.icon = .asset(assetImage)
        self.urlString = urlString
    }

    var body: some View {
        Button {
            openExternalURL(urlString)
        } label: {
            HStack(spacing: 12) {
                iconView
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmText)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(subtitle)")
        .accessibilityHint("Открывает внешний сайт")
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .system(let name):
            Image(systemName: name)
                .font(.body.weight(.semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 28)
                .accessibilityHidden(true)
        case .asset(let name):
            Image(name)
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
    }
}
