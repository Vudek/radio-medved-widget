import SwiftUI
import AppKit

// MARK: - Player

struct PlayerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var lan: LanSyncService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showDevicePicker = false
    let navigate: (WidgetRoute) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let current = player.current {
                    playerContent(current)
                } else {
                    emptyContent
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showDevicePicker) {
            PlaybackDevicePickerSheet()
                .environmentObject(lan)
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
                let quality = channel.id == "zoomer" ? "320" : "320"
                player.playLive(channel: channel, quality: quality)
                RmHaptics.impact(.light)
            }
            .frame(maxWidth: 300)
            playbackDeviceRow
        }
    }

    private var deviceStatusText: String {
        guard let active = lan.activeDeviceId else { return "Устройство не выбрано" }
        if active == lan.deviceId { return "Играет здесь" }
        if let peer = lan.peers.first(where: { $0.id == active }) {
            return "Играет на: \(peer.name)"
        }
        return "Устройство недоступно"
    }

    private var deviceStatusColor: Color {
        if lan.isActiveUnavailable { return rmLiveText }
        if lan.activeDeviceId == lan.deviceId { return rmAccentText }
        if lan.activeDeviceId == nil { return rmTextSub }
        return rmText
    }

    private var playbackDeviceRow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Устройство воспроизведения")
                        .rmTypography(.caption)
                        .foregroundColor(rmTextSub)
                    Text(deviceStatusText)
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(deviceStatusColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Устройство воспроизведения: \(deviceStatusText)")
                }
                Spacer(minLength: 4)
                RmIconButton(
                    systemName: "hifispeaker.2",
                    accessibilityLabel: "Подключиться к устройству",
                    size: 17,
                    tint: rmAccentText
                ) {
                    showDevicePicker = true
                }
            }
            RmDivider()
                .padding(.vertical, 8)
            HStack(spacing: 10) {
                Image(systemName: "airplayaudio")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(rmFieldFill)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AirPlay и Bluetooth")
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmText)
                    Text("Системный вывод звука этого Mac")
                        .rmTypography(.caption)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                AirPlayRoutePickerView()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AirPlay и Bluetooth")
                    .help("Выбрать системный вывод звука (AirPlay или Bluetooth) для этого Mac")
            }
        }
        .rmCard(padding: 10, cornerRadius: 16)
    }

    private func playerContent(_ current: PlaybackDescriptor) -> some View {
        let isLive = current.kind == .live
        let title = isLive && !player.metadataTitle.isEmpty ? player.metadataTitle : current.title
        let artist = isLive && !player.metadataArtist.isEmpty ? player.metadataArtist : current.artist
        return VStack(spacing: 14) {
            artwork(current, isLive: isLive)

            VStack(spacing: 5) {
                Text(title.isEmpty ? (isLive ? "Прямой эфир" : "Без названия") : title)
                    .font(rmFont(23, .heavy))
                    .foregroundColor(rmText)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(artist.isEmpty ? "Radio Medved" : artist)
                    .rmTypography(.subheadline)
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if isLive {
                    let channelName = model.channels.first(where: { $0.id == current.channelId })?.displayName
                        ?? (current.channelId == "zoomer" ? "Zoomer Radio" : "Radio Medved")
                    Text("\(channelName) · AAC \(current.quality ?? "320")")
                        .rmTypography(.footnote, weight: .semibold)
                        .foregroundColor(rmAccentText)
                } else if current.kind == .episode {
                    Text("Подкаст")
                        .rmTypography(.footnote, weight: .semibold)
                        .foregroundColor(rmAccentText)
                } else if current.kind == .preview {
                    Text("Превью трека")
                        .rmTypography(.footnote, weight: .semibold)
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

            playbackDeviceRow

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

            Text("Системная громкость и остальные параметры вывода звука Mac управляются в Пункте управления macOS; кнопка «AirPlay и Bluetooth» выбирает системный аудиовыход этого Mac. Уровень радио меняет только громкость этого приложения.")
                .rmTypography(.caption)
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private func artwork(_ current: PlaybackDescriptor, isLive: Bool) -> some View {
        if isLive {
            ZStack(alignment: .topLeading) {
                ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: 196)
                    .frame(width: 196, height: 196)
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                    Text("В ЭФИРЕ")
                        .rmTypography(.caption2, weight: .bold)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(rmLive))
                .padding(9)
            }
            .frame(width: 196, height: 196)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Прямой эфир. \(current.title)")
        } else {
            CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: 24)
                .frame(width: 210, height: 210)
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
            .rmTypography(.caption, weight: .medium, monospacedDigits: true)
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
                    size: 21,
                    tint: rmText
                ) {
                    player.playPreviousStation()
                    RmHaptics.impact(.light)
                }
            } else {
                RmIconButton(
                    systemName: "gobackward.10",
                    accessibilityLabel: "Назад на 10 секунд",
                    size: 23,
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
                    size: 21,
                    tint: rmText
                ) {
                    player.playNextStation()
                    RmHaptics.impact(.light)
                }
            } else {
                RmIconButton(
                    systemName: "goforward.10",
                    accessibilityLabel: "Вперёд на 10 секунд",
                    size: 23,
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
                        .font(.system(size: 27, weight: .bold))
                        .foregroundColor(rmOnAccent)
                        .offset(x: player.isPlaying ? 0 : 2)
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
                    ChipButton(title: channel.displayName, selected: current.channelId == channel.id) {
                        switchChannel(channel, current: current)
                    }
                }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(model.channels) { channel in
                    ChipButton(
                        title: channel.displayName,
                        selected: current.channelId == channel.id,
                        expands: false
                    ) {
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                RmIconButton(
                    systemName: player.muted || player.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    accessibilityLabel: player.muted || player.volume <= 0.01 ? "Включить звук" : "Выключить звук",
                    size: 15,
                    tint: player.muted ? rmAccentText : rmTextSub
                ) {
                    player.toggleMuted()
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
                .opacity(player.muted ? 0.6 : 1)
                .accessibilityLabel("Уровень радио")
                .accessibilityValue(player.muted
                    ? "Звук выключен"
                    : "\(Int((player.volume * 100).rounded())) процентов")
                Text("\(Int((player.volume * 100).rounded()))%")
                    .rmTypography(.caption, weight: .medium, monospacedDigits: true)
                    .foregroundColor(rmTextSub)
                    .frame(width: 40, alignment: .trailing)
            }
            Text("Уровень радио синхронизируется с аккаунтом и устройствами в локальной сети. Системный вывод звука — кнопка «AirPlay и Bluetooth» или Пункт управления macOS.")
                .rmTypography(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 12, cornerRadius: 16)
    }
}

// MARK: - About

struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var updater = AppUpdater()
    @State private var copiedEmail = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        ChannelLogo(channelId: "medved", url: nil, size: 54)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.settings.infoAboutTitle.isEmpty ? "Medved" : model.settings.infoAboutTitle)
                                .font(rmFont(20, .heavy))
                                .foregroundColor(rmText)
                            if !model.settings.aboutText.isEmpty {
                                Text(model.settings.aboutText)
                                    .rmTypography(.subheadline)
                                    .foregroundColor(rmTextSub)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !model.settings.infoAboutText.isEmpty {
                        Text(model.settings.infoAboutText)
                            .rmTypography(.body)
                            .foregroundColor(rmText)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .rmCard(padding: 14)

                RmGroupHeader(title: "Сайт и поддержка")
                RmListCard {
                    LinkRow(
                        title: "Официальный сайт",
                        subtitle: "radiomedved.ru",
                        systemImage: "safari.fill",
                        urlString: "https://www.radiomedved.ru"
                    )
                    if !model.settings.infoContactsText.isEmpty {
                        RmDivider()
                        Text(model.settings.infoContactsText)
                            .rmTypography(.subheadline)
                            .foregroundColor(rmTextSub)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                    if !model.settings.infoVk.isEmpty {
                        RmDivider()
                        LinkRow(
                            title: "ВКонтакте",
                            subtitle: "Сообщество радио",
                            assetImage: "VK",
                            urlString: model.settings.infoVk
                        )
                    }
                    if !model.settings.infoTg.isEmpty {
                        RmDivider()
                        LinkRow(
                            title: "Telegram",
                            subtitle: "Новости и анонсы",
                            assetImage: "Telegram",
                            urlString: model.settings.infoTg
                        )
                    }
                    RmDivider()
                    LinkRow(
                        title: "Связь с разработчиком",
                        subtitle: "@vudekosu · обновления и обратная связь",
                        assetImage: "Telegram",
                        urlString: "https://t.me/vudekosu"
                    )
                    if !model.settings.infoEmail.isEmpty {
                        RmDivider()
                        emailRow
                    }
                    if model.settings.showDonation {
                        RmDivider()
                        LinkRow(
                            title: "Поддержать радио",
                            subtitle: "dalink.to/radiomedved",
                            systemImage: "heart.fill",
                            urlString: model.settings.donationURL
                        )
                    }
                }

                if !model.settings.infoRightsText.isEmpty {
                    RmGroupHeader(title: model.settings.infoRightsTitle.isEmpty ? "Правообладателям" : model.settings.infoRightsTitle)
                    Text(model.settings.infoRightsText)
                        .rmTypography(.subheadline)
                        .foregroundColor(rmTextSub)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .rmCard(padding: 14, cornerRadius: 16)
                }

                RmGroupHeader(title: "Синхронизация")
                LanSyncCard()

                RmGroupHeader(title: "Обновления")
                updateCard

                VStack(alignment: .leading, spacing: 6) {
                    Text("Radio Medved для macOS · версия \(AppInfo.version)")
                        .rmTypography(.footnote, weight: .semibold)
                        .foregroundColor(rmTextSub)
                    Text("Потоки, метаданные, обложки, каталог и аккаунт — с официального сайта radiomedved.ru. Названия, логотипы, контент и аудиопотоки принадлежат их правообладателям.")
                        .rmTypography(.caption)
                        .foregroundColor(rmTextSub)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, RmMetrics.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(rmFieldFill)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Radio Medved для macOS")
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                    Text("Текущая версия \(AppInfo.version)")
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer(minLength: 0)
            }
            updateStatusView
            updateActions
            Text("Приложение скачает ZIP с GitHub, проверит контрольную сумму SHA-256, закроется, заменит RadioMedved.app и запустится заново. Данные и настройки сохранятся. Телеметрия не используется.")
                .rmTypography(.caption)
                .foregroundColor(rmTextSub)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 14, cornerRadius: 16)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case .checking:
            updateBusyRow("Проверяем обновления на GitHub…")
        case .upToDate:
            updateStatusRow(
                icon: "checkmark.circle.fill",
                tint: rmGreen,
                text: "Установлена последняя версия."
            )
        case .available(let version, _):
            updateStatusRow(
                icon: "arrow.down.circle.fill",
                tint: rmAccentText,
                text: "Доступна версия v\(version)."
            )
        case .downloading(let progress):
            updateProgressView(progress)
        case .verifying:
            updateBusyRow("Проверяем SHA-256 и распаковываем архив…")
        case .installing:
            updateBusyRow("Заменяем RadioMedved.app и перезапускаем…")
        case .error(let message, _):
            ErrorBannerView(message: message)
        }
    }

    @ViewBuilder
    private var updateActions: some View {
        switch updater.state {
        case .idle, .upToDate:
            PrimaryPillButton(title: "Проверить обновления", icon: "arrow.triangle.2.circlepath") {
                updater.checkForUpdates()
                RmHaptics.selection()
            }
        case .checking:
            PrimaryPillButton(
                title: "Проверить обновления",
                isLoading: true,
                loadingTitle: "Проверяем…"
            ) {}
        case .available(_, let releaseURL):
            VStack(spacing: 8) {
                PrimaryPillButton(title: "Скачать и установить", icon: "arrow.down.circle.fill") {
                    updater.downloadAndInstall()
                    RmHaptics.impact(.light)
                }
                SecondaryPillButton(title: "Открыть релиз", icon: "safari.fill") {
                    openExternalURL(releaseURL.absoluteString)
                    RmHaptics.selection()
                }
            }
        case .downloading:
            PrimaryPillButton(
                title: "Скачать и установить",
                isLoading: true,
                loadingTitle: "Скачиваем…"
            ) {}
        case .verifying:
            PrimaryPillButton(
                title: "Проверка SHA-256",
                isLoading: true,
                loadingTitle: "Проверяем SHA-256…"
            ) {}
        case .installing:
            PrimaryPillButton(
                title: "Установка",
                isLoading: true,
                loadingTitle: "Устанавливаем…"
            ) {}
        case .error(_, let releaseURL):
            VStack(spacing: 8) {
                PrimaryPillButton(title: "Повторить", icon: "arrow.clockwise") {
                    updater.retry()
                    RmHaptics.selection()
                }
                if let releaseURL = releaseURL {
                    SecondaryPillButton(title: "Открыть релиз", icon: "safari.fill") {
                        openExternalURL(releaseURL.absoluteString)
                        RmHaptics.selection()
                    }
                }
            }
        }
    }

    private func updateBusyRow(_ text: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: rmAccentText))
                .scaleEffect(0.75)
                .accessibilityHidden(true)
            Text(text)
                .rmTypography(.subheadline, weight: .medium)
                .foregroundColor(rmText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }

    private func updateStatusRow(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(tint)
                .accessibilityHidden(true)
            Text(text)
                .rmTypography(.subheadline, weight: .medium)
                .foregroundColor(rmText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }

    private func updateProgressView(_ progress: Double?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: rmAccentText))
                    .scaleEffect(0.75)
                    .accessibilityHidden(true)
                Text(UpdateSupport.downloadStatus(progress))
                    .rmTypography(.subheadline, weight: .medium)
                    .foregroundColor(rmText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let progress = progress, progress.isFinite {
                ProgressView(value: min(max(progress, 0), 1), total: 1)
                    .progressViewStyle(.linear)
                    .tint(rmAccentText)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(UpdateSupport.downloadStatus(progress))
    }

    private var emailRow: some View {
        Button {
            rmCopyToPasteboard(model.settings.infoEmail)
            copiedEmail = true
            RmHaptics.selection()
            rmAnnounce("Email скопирован")
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "envelope.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Email")
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                    Text(model.settings.infoEmail)
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                }
                Spacer()
                Text(copiedEmail ? "Скопировано" : "Копировать")
                    .rmTypography(.footnote, weight: .semibold)
                    .foregroundColor(rmAccentText)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(copiedEmail ? "Email скопирован" : "Скопировать email \(model.settings.infoEmail)")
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
            RmHaptics.selection()
        } label: {
            HStack(spacing: 12) {
                iconView
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                    Text(subtitle)
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 28)
                .accessibilityHidden(true)
        case .asset(let name):
            Image(name)
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)
                .frame(width: 28)
                .accessibilityHidden(true)
        }
    }
}
