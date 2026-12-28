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
            GeometryReader { proxy in
                let wide = proxy.size.width >= 840
                ScrollView {
                    Group {
                        if let current = player.current {
                            if wide {
                                widePlayerContent(current)
                                    .frame(
                                        minHeight: max(proxy.size.height - 36, 0),
                                        alignment: .center
                                    )
                            } else {
                                playerContent(current)
                            }
                        } else {
                            emptyContent
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .frame(maxWidth: RmAdaptive.contentMaxWidth)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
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
        .frame(maxWidth: 520)
    }

    /// Одна колонка для iPhone и узких окон iPad.
    private func playerContent(_ current: PlaybackDescriptor) -> some View {
        let isLive = current.kind == .live
        return VStack(spacing: 16) {
            artwork(current, isLive: isLive, size: isLive ? 220 : 240)
            playerTitleBlock(current, isLive: isLive)
            playbackErrorBanner
            if !isLive && player.duration > 0 {
                seekControls
            }
            playbackControls(isLive: isLive)
            if isLive {
                liveChannelSwitcher(current)
            }
            stopButton(isLive: isLive)
            volumeCard
            equalizerButton
        }
        .frame(maxWidth: 520)
    }

    /// iPad: обложка и подпись слева, управление, громкость и качество справа.
    private func widePlayerContent(_ current: PlaybackDescriptor) -> some View {
        let isLive = current.kind == .live
        return HStack(alignment: .top, spacing: 32) {
            VStack(spacing: 18) {
                artwork(current, isLive: isLive, size: 320)
                playerTitleBlock(current, isLive: isLive)
            }
            .frame(maxWidth: .infinity, alignment: .top)

            VStack(spacing: 14) {
                playbackErrorBanner
                if !isLive && player.duration > 0 {
                    seekControls
                }
                playbackControls(isLive: isLive)
                if isLive {
                    liveChannelSwitcher(current)
                }
                stopButton(isLive: isLive)
                volumeCard
                equalizerButton
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var playbackErrorBanner: some View {
        if let playbackError = player.errorMessage {
            ErrorBannerView(message: playbackError)
        }
    }

    @ViewBuilder
    private func stopButton(isLive: Bool) -> some View {
        if !isLive {
            SecondaryPillButton(title: "Остановить воспроизведение", icon: "stop.fill") {
                player.stop()
                RmHaptics.impact(.light)
            }
        }
    }

    private var equalizerButton: some View {
        SecondaryPillButton(title: "Открыть эквалайзер", icon: "waveform") {
            navigate(.equalizer)
        }
    }

    private func playerTitleBlock(_ current: PlaybackDescriptor, isLive: Bool) -> some View {
        let title = isLive && !player.metadataTitle.isEmpty ? player.metadataTitle : current.title
        let artist = isLive && !player.metadataArtist.isEmpty ? player.metadataArtist : current.artist
        return VStack(spacing: 6) {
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
    }

    @ViewBuilder
    private func artwork(_ current: PlaybackDescriptor, isLive: Bool, size: CGFloat) -> some View {
        if isLive {
            ZStack(alignment: .topLeading) {
                ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: size)
                    .frame(width: size, height: size)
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
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Прямой эфир. \(current.title)")
        } else {
            let radius: CGFloat = size >= 280 ? 28 : 24
            CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: radius)
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(rmBorder, lineWidth: 1))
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
        let silenced = player.isMuted || player.volume <= 0.01
        let percent = Int((player.volume * 100).rounded())
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                RmIconButton(
                    systemName: silenced ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    accessibilityLabel: silenced ? "Включить звук" : "Выключить звук",
                    size: 16,
                    tint: rmTextSub
                ) {
                    player.toggleMute()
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
                .accessibilityValue("\(percent) процентов\(player.isMuted ? ", звук выключен" : "")")
                Text("\(percent)%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(rmTextSub)
                    .frame(width: 42, alignment: .trailing)
            }
            Text("Уровень радио синхронизируется с аккаунтом и устройствами в локальной сети. Системная громкость и аудиовыход — в Пункте управления или кнопкой маршрута в верхней панели.")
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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var copiedEmail = false

    private var rightsTitle: String {
        model.settings.infoRightsTitle.isEmpty ? "Правообладателям" : model.settings.infoRightsTitle
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideContent
            } else {
                compactContent
            }
        }
        .navigationTitle("О проекте")
        .navigationBarTitleDisplayMode(.large)
    }

    /// iPhone: исходный системный список.
    private var compactContent: some View {
        List {
            Section {
                aboutHeader
                    .padding(.vertical, 4)
            }

            Section("Сайт и поддержка") {
                officialSiteRow
                if !model.settings.infoContactsText.isEmpty {
                    Text(model.settings.infoContactsText)
                        .font(.subheadline)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.settings.infoVk.isEmpty {
                    vkRow
                }
                if !model.settings.infoTg.isEmpty {
                    telegramRow
                }
                developerRow
                if !model.settings.infoEmail.isEmpty {
                    emailRow
                }
                if model.settings.showDonation {
                    donationRow
                }
            }

            Section("Синхронизация") {
                LanSyncCard(service: model.lanSync)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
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
                Text(rightsTitle)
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
    }

    /// iPad: широкие карточки и сетка ссылок в две колонки.
    private var wideContent: some View {
        RmWideScroll(maxWidth: 1040, spacing: 16) {
            aboutHeader
                .rmCard(padding: 20)

            SectionTitle(title: "Сайт и поддержка")
            if !model.settings.infoContactsText.isEmpty {
                Text(model.settings.infoContactsText)
                    .font(.subheadline)
                    .foregroundColor(rmTextSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: RmAdaptive.gridColumns(minimum: 320, spacing: 12), spacing: 12) {
                officialSiteRow
                    .rmCard(padding: 12, cornerRadius: 16)
                if !model.settings.infoVk.isEmpty {
                    vkRow
                        .rmCard(padding: 12, cornerRadius: 16)
                }
                if !model.settings.infoTg.isEmpty {
                    telegramRow
                        .rmCard(padding: 12, cornerRadius: 16)
                }
                developerRow
                    .rmCard(padding: 12, cornerRadius: 16)
                if !model.settings.infoEmail.isEmpty {
                    emailRow
                        .rmCard(padding: 12, cornerRadius: 16)
                }
                if model.settings.showDonation {
                    donationRow
                        .rmCard(padding: 12, cornerRadius: 16)
                }
            }

            SectionTitle(title: "Синхронизация")
            LanSyncCard(service: model.lanSync)

            if !model.settings.infoRightsText.isEmpty {
                SectionTitle(title: rightsTitle)
                Text(model.settings.infoRightsText)
                    .font(.subheadline)
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .rmCard(padding: 16)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Radio Medved для iOS · версия \(AppInfo.version)")
                    .font(.footnote)
                    .foregroundColor(rmTextSub)
                Text("Потоки, метаданные, обложки, каталог и аккаунт — с официального сайта radiomedved.ru. Названия, логотипы, контент и аудиопотоки принадлежат их правообладателям.")
                    .font(.caption)
                    .foregroundColor(rmTextSub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .rmCard(padding: 16)
        }
    }

    private var aboutHeader: some View {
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
    }

    private var officialSiteRow: some View {
        LinkRow(
            title: "Официальный сайт",
            subtitle: "radiomedved.ru",
            systemImage: "safari.fill",
            urlString: "https://www.radiomedved.ru"
        )
    }

    private var vkRow: some View {
        LinkRow(
            title: "ВКонтакте",
            subtitle: "Сообщество радио",
            assetImage: "VK",
            urlString: model.settings.infoVk
        )
    }

    private var telegramRow: some View {
        LinkRow(
            title: "Telegram",
            subtitle: "Новости и анонсы",
            assetImage: "Telegram",
            urlString: model.settings.infoTg
        )
    }

    private var developerRow: some View {
        LinkRow(
            title: "Связь с разработчиком",
            subtitle: "@vudekosu · обновления и обратная связь",
            assetImage: "Telegram",
            urlString: "https://t.me/vudekosu"
        )
    }

    private var donationRow: some View {
        LinkRow(
            title: "Поддержать радио",
            subtitle: "dalink.to/radiomedved",
            systemImage: "heart.fill",
            urlString: model.settings.donationURL
        )
    }

    private var emailRow: some View {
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

    private func copyEmail() {
        UIPasteboard.general.string = model.settings.infoEmail
        copiedEmail = true
        RmHaptics.selection()
        UIAccessibility.post(notification: .announcement, argument: "Email скопирован")
    }
}

/// Карточка «Локальная сеть»: статус LAN Sync и найденные устройства.
private struct LanSyncCard: View {
    @ObservedObject var service: LanSyncService

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "wifi")
                    .font(.body.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(rmFieldFill))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Локальная сеть · без шифрования")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(rmText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Синхронизация с приложениями Radio Medved")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer(minLength: 0)
            }

            if service.peers.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmTextSub)
                        .accessibilityHidden(true)
                    Text(service.isRunning ? "Ищем устройства Radio Medved в этой сети…" : "Синхронизация не запущена")
                        .font(.subheadline)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(service.peers) { peer in
                        peerRow(peer)
                    }
                }
            }

            Text("Станция, качество, громкость и эквалайзер обновляются на всех устройствах одновременно.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 16)
    }

    private func peerRow(_ peer: LanPeer) -> some View {
        HStack(spacing: 10) {
            Image(systemName: peer.systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(peer.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmText)
                    .lineLimit(2)
                Text(peer.detailText)
                    .font(.caption)
                    .foregroundColor(rmTextSub)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Circle()
                .fill(rmGreen)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(peer.name), \(peer.detailText), в сети")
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
