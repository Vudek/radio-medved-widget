import SwiftUI
import AVKit
import UIKit

struct PlayerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showDevicePicker = false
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
                Button {
                    showDevicePicker = true
                } label: {
                    Image(systemName: "hifispeaker.2")
                }
                .accessibilityLabel("Подключиться к устройству")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                RoutePickerButton()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Выбрать AirPlay или Bluetooth устройство")
                    .accessibilityHint("Открывает системный выбор аудиовыхода этого устройства")
            }
        }
        .sheet(isPresented: $showDevicePicker) {
            LanDevicePickerSheet(service: model.lanSync)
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
            PlayerDeviceSelectorBar(service: model.lanSync) {
                showDevicePicker = true
            }
            .frame(maxWidth: 360)
            SystemAudioOutputCard()
                .frame(maxWidth: 360)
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
            PlayerDeviceSelectorBar(service: model.lanSync) {
                showDevicePicker = true
            }
            SystemAudioOutputCard()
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
                PlayerDeviceSelectorBar(service: model.lanSync) {
                    showDevicePicker = true
                }
                SystemAudioOutputCard()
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
            Text("Уровень радио синхронизируется с аккаунтом и устройствами в локальной сети. Системная громкость и аудиовыход (AirPlay/Bluetooth) — в Пункте управления или карточке «AirPlay и Bluetooth».")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 12, cornerRadius: 16)
    }
}

/// Системный выбор аудиовыхода iOS/iPadOS (AirPlay, Bluetooth, динамики,
/// наушники, USB). Работает независимо от LAN Sync activeDeviceId.
private struct RoutePickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        configure(view)
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        configure(uiView)
    }

    private func configure(_ view: AVRoutePickerView) {
        view.prioritizesVideoDevices = false
        view.backgroundColor = .clear
        view.isOpaque = false
        view.tintColor = .label
        view.activeTintColor = .systemOrange
        view.accessibilityLabel = "Выбрать AirPlay или Bluetooth устройство"
        view.accessibilityHint = "Открывает системный выбор аудиовыхода этого устройства"
        view.accessibilityTraits = .button
    }
}

/// Карточка «Вывод звука этого устройства»: системный маршрут (AirPlay /
/// Bluetooth) отдельно от выбора активного устройства LAN Sync.
private struct SystemAudioOutputCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Вывод звука этого устройства")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "airplayaudio")
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmAccentText)
                        .frame(width: 40, height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(rmFieldFill)
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AirPlay и Bluetooth")
                            .font(.body.weight(.semibold))
                            .foregroundColor(rmText)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Колонка, наушники или мультимедиа автомобиля")
                            .font(.footnote)
                            .foregroundColor(rmTextSub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    RoutePickerButton()
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Выбрать AirPlay или Bluetooth устройство")
                        .accessibilityHint("Открывает системный выбор аудиовыхода этого устройства")
                }
                Text("Выбирает системный аудиовыход этого iPhone или iPad (AirPlay или Bluetooth) и не зависит от активного устройства LAN Sync. На iOS и iPadOS используется нативный AirPlay; Chromecast не поддерживается.")
                    .font(.caption)
                    .foregroundColor(rmTextSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(rmBgElev)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(rmBorder, lineWidth: 1)
            )
        }
    }
}

/// Inline-статус активного устройства эфира в плеере; открывает выбор устройства.
private struct PlayerDeviceSelectorBar: View {
    @ObservedObject var service: LanSyncService
    let openPicker: () -> Void

    private var activePeer: LanPeer? {
        guard let activeId = service.activeDeviceId, activeId != service.deviceId else { return nil }
        return service.peers.first(where: { $0.id == activeId })
    }

    private var statusTitle: String {
        guard let activeId = service.activeDeviceId else {
            return "Устройство не выбрано"
        }
        if activeId == service.deviceId {
            return "Играет здесь"
        }
        if let peer = activePeer {
            return "Играет на: \(peer.name)"
        }
        return "Устройство недоступно"
    }

    private var statusDetail: String {
        guard let activeId = service.activeDeviceId else {
            return "Выберите, где будет звучать эфир"
        }
        if activeId == service.deviceId {
            return "Это устройство"
        }
        if let peer = activePeer {
            return peer.platformLabel
        }
        return "Активное устройство не в сети"
    }

    private var statusIcon: String {
        guard let activeId = service.activeDeviceId else {
            return "hifispeaker.2"
        }
        if activeId == service.deviceId {
            return "hifispeaker.fill"
        }
        if activePeer != nil {
            return "hifispeaker.2.fill"
        }
        return "wifi.exclamationmark"
    }

    private var iconColor: Color {
        if service.isActiveDeviceUnavailable {
            return rmLiveText
        }
        if service.activeDeviceId == nil {
            return rmAccentText
        }
        return rmGreen
    }

    private var titleColor: Color {
        if service.isActiveDeviceUnavailable {
            return rmLiveText
        }
        if service.activeDeviceId == nil {
            return rmText
        }
        return rmGreen
    }

    var body: some View {
        Button(action: openPicker) {
            HStack(spacing: 12) {
                Image(systemName: statusIcon)
                    .font(.body.weight(.semibold))
                    .foregroundColor(iconColor)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(service.isActiveDeviceUnavailable ? rmLive.opacity(0.12) : rmFieldFill)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(titleColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(statusDetail)
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(rmBgElev)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(service.isActiveDeviceUnavailable ? rmLive.opacity(0.28) : rmBorder, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Устройство воспроизведения")
        .accessibilityValue("\(statusTitle). \(statusDetail)")
        .accessibilityHint("Открыть список устройств")
    }
}

/// Spotify-Connect-подобный лист выбора активного устройства эфира.
private struct LanDevicePickerSheet: View {
    @ObservedObject var service: LanSyncService
    @Environment(\.dismiss) private var dismiss

    private var selfSystemImage: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    private var selfSubtitle: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "Этот iPad" : "Этот iPhone"
    }

    var body: some View {
        NavigationStack {
            RmBackground {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        if service.isActiveDeviceUnavailable {
                            unavailableNotice
                        }
                        deviceList
                        SystemAudioOutputCard()
                        footerNote
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Подключиться к устройству")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Готово") {
                        dismiss()
                    }
                    .accessibilityLabel("Закрыть выбор устройства")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(rmFieldFill)
                    .frame(width: 76, height: 76)
                Circle()
                    .stroke(rmAccentText.opacity(0.25), lineWidth: 1.5)
                    .frame(width: 96, height: 96)
                Image(systemName: "hifispeaker.2.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(rmAccentText)
            }
            .accessibilityHidden(true)
            Text("Выберите, где будет звучать прямой эфир")
                .font(.headline.weight(.semibold))
                .foregroundColor(rmText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Звук эфира играет только на выбранном устройстве. Громкость, mute и эквалайзер синхронизируются на всех устройствах.")
                .font(.footnote)
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var unavailableNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmLiveText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Устройство недоступно")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmLiveText)
                Text("Активное устройство не в сети. Выберите это устройство или другой компьютер рядом.")
                    .font(.footnote)
                    .foregroundColor(rmTextSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(rmLive.opacity(0.10)))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(rmLive.opacity(0.28), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private var deviceList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Устройства")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(rmTextSub)
            selfRow
            ForEach(service.peers) { peer in
                peerRow(peer)
            }
            if service.peers.isEmpty {
                emptyPeersHint
            }
        }
    }

    private var selfRow: some View {
        let isActive = service.activeDeviceId == service.deviceId
        return deviceRow(
            id: service.deviceId,
            title: "Это устройство",
            subtitle: isActive ? "Играет здесь" : selfSubtitle,
            systemImage: selfSystemImage,
            isActive: isActive
        )
    }

    private func peerRow(_ peer: LanPeer) -> some View {
        let isActive = service.activeDeviceId == peer.id
        let subtitle = isActive
            ? "Играет на этом устройстве · \(peer.platformLabel)"
            : peer.detailText
        return deviceRow(
            id: peer.id,
            title: peer.name,
            subtitle: subtitle,
            systemImage: peer.systemImage,
            isActive: isActive
        )
    }

    private func deviceRow(
        id: String,
        title: String,
        subtitle: String,
        systemImage: String,
        isActive: Bool
    ) -> some View {
        Button {
            guard !isActive else { return }
            service.selectActiveDevice(id)
            RmHaptics.selection()
            UIAccessibility.post(notification: .announcement, argument: "Активное устройство: \(title)")
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundColor(isActive ? rmGreen : rmAccentText)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isActive ? rmGreen.opacity(0.14) : rmFieldFill)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundColor(rmText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundColor(isActive ? rmGreen : rmTextSub)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if isActive {
                        Image(systemName: "hifispeaker.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(rmGreen)
                    }
                    Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .foregroundColor(isActive ? rmGreen : rmTextMuted)
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isActive ? rmGreen.opacity(0.10) : rmBgElev)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isActive ? rmGreen.opacity(0.45) : rmBorder, lineWidth: isActive ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityHint(isActive ? "Активное устройство" : "Выбрать устройство воспроизведения")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var emptyPeersHint: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote.weight(.semibold))
                .foregroundColor(rmTextSub)
                .accessibilityHidden(true)
            Text(service.isRunning
                 ? "Другие устройства Radio Medved появятся здесь, когда будут в этой сети."
                 : "Синхронизация по локальной сети не запущена.")
                .font(.footnote)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(rmFieldFill))
        .accessibilityElement(children: .combine)
    }

    private var footerNote: some View {
        Text("Локальная сеть · без шифрования. Подкасты и превью треков остаются на этом устройстве.")
            .font(.caption)
            .foregroundColor(rmTextSub)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var updateChecker = UpdateChecker()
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
        .onDisappear {
            updateChecker.cancel()
        }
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

            Section("Обновления") {
                UpdateCard(checker: updateChecker)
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

            SectionTitle(title: "Обновления")
            UpdateCard(checker: updateChecker)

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

/// Карточка «Обновления»: проверка последнего релиза на GitHub без установки IPA.
private struct UpdateCard: View {
    @ObservedObject var checker: UpdateChecker

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
        }
        .rmCard(padding: 16)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.body.weight(.semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Обновления")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(UpdateText.currentVersion(AppInfo.version))
                    .font(.footnote)
                    .foregroundColor(rmTextSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Обновления. \(UpdateText.currentVersion(AppInfo.version))")
    }

    @ViewBuilder
    private var content: some View {
        switch checker.state {
        case .idle:
            idleContent
        case .checking:
            checkingContent
        case .upToDate:
            upToDateContent
        case .updateAvailable(let version, let releaseURL):
            updateAvailableContent(version: version, releaseURL: releaseURL)
        case .error(let message, let releaseURL):
            errorContent(message: message, releaseURL: releaseURL)
        }
    }

    private var idleContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Проверьте, вышла ли новая версия на GitHub. Используется только публичный GitHub API.")
                .font(.footnote)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
            checkButton(isLoading: false)
        }
    }

    private var checkingContent: some View {
        checkButton(isLoading: true)
    }

    private var upToDateContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusBox(
                systemImage: "checkmark.circle.fill",
                tint: rmGreen,
                title: UpdateText.upToDate
            )
            checkButton(isLoading: false)
        }
    }

    private func updateAvailableContent(version: String, releaseURL: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            statusBox(
                systemImage: "arrow.down.circle.fill",
                tint: rmAccentText,
                title: UpdateText.availableVersion(version),
                detail: UpdateText.installNote
            )
            PrimaryPillButton(title: UpdateText.openReleaseButton, icon: "safari.fill") {
                openExternalURL(releaseURL.absoluteString)
            }
            .accessibilityHint("Открывает страницу релиза на GitHub в Safari")
            SecondaryPillButton(title: UpdateText.checkButton, icon: "arrow.triangle.2.circlepath") {
                checker.check()
            }
            .accessibilityHint("Повторно запрашивает последний релиз с публичного GitHub API")
        }
    }

    private func errorContent(message: String, releaseURL: URL?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            statusBox(
                systemImage: "exclamationmark.triangle.fill",
                tint: rmLiveText,
                title: message
            )
            PrimaryPillButton(title: UpdateText.retryButton, icon: "arrow.clockwise") {
                checker.check()
            }
            .accessibilityHint("Повторяет проверку обновлений")
            if let releaseURL = releaseURL {
                SecondaryPillButton(title: UpdateText.openReleasesButton, icon: "safari.fill") {
                    openExternalURL(releaseURL.absoluteString)
                }
                .accessibilityHint("Открывает список релизов на GitHub в Safari")
            }
        }
    }

    private func checkButton(isLoading: Bool) -> some View {
        PrimaryPillButton(
            title: UpdateText.checkButton,
            icon: "arrow.triangle.2.circlepath",
            isLoading: isLoading,
            loadingTitle: UpdateText.checkingButton
        ) {
            checker.check()
        }
        .accessibilityHint("Запрашивает последний релиз с публичного GitHub API")
    }

    private func statusBox(
        systemImage: String,
        tint: Color,
        title: String,
        detail: String? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundColor(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(tint)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmFieldFill))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(statusAccessibilityLabel(title: title, detail: detail))
    }

    private func statusAccessibilityLabel(title: String, detail: String?) -> String {
        guard let detail = detail, !detail.isEmpty else { return title }
        return "\(title). \(detail)"
    }
}

/// Карточка «Локальная сеть»: статус LAN Sync и найденные устройства.
private struct LanSyncCard: View {
    @ObservedObject var service: LanSyncService

    private var activeStatusTitle: String {
        guard let activeId = service.activeDeviceId else {
            return "Активное устройство не выбрано"
        }
        if activeId == service.deviceId {
            return "Эфир звучит на этом устройстве"
        }
        if let peer = service.peers.first(where: { $0.id == activeId }) {
            return "Эфир звучит на: \(peer.name)"
        }
        return "Устройство недоступно"
    }

    private var activeStatusIcon: String {
        if service.isActiveDeviceUnavailable {
            return "wifi.exclamationmark"
        }
        return "hifispeaker.fill"
    }

    private var activeStatusColor: Color {
        if service.isActiveDeviceUnavailable {
            return rmLiveText
        }
        if service.activeDeviceId == nil {
            return rmTextSub
        }
        return rmGreen
    }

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
                    Text("Синхронизация Radio Medved · v2")
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: activeStatusIcon)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(activeStatusColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeStatusTitle)
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(activeStatusColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Звук эфира идёт только на выбранном устройстве, остальные работают как пульт.")
                        .font(.caption)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(service.isActiveDeviceUnavailable ? rmLive.opacity(0.10) : rmFieldFill)
            )
            .accessibilityElement(children: .combine)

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

            Text("Звук эфира играет только на выбранном в плеере устройстве. Станция, качество, громкость и эквалайзер обновляются на всех устройствах; подкасты и превью остаются локальными.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 16)
    }

    private func peerRow(_ peer: LanPeer) -> some View {
        let isActive = service.activeDeviceId == peer.id
        return HStack(spacing: 10) {
            Image(systemName: peer.systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(isActive ? rmGreen : rmAccentText)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(peer.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmText)
                    .lineLimit(2)
                Text(isActive ? "Играет на этом устройстве · \(peer.detailText)" : peer.detailText)
                    .font(.caption)
                    .foregroundColor(isActive ? rmGreen : rmTextSub)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if isActive {
                    Image(systemName: "hifispeaker.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(rmGreen)
                }
                Circle()
                    .fill(rmGreen)
                    .frame(width: 8, height: 8)
            }
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isActive
            ? "\(peer.name), \(peer.detailText), в сети, активное устройство"
            : "\(peer.name), \(peer.detailText), в сети")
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
