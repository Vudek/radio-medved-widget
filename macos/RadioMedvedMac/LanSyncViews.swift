import SwiftUI

private func rmLanPlatformIcon(_ platform: String) -> String {
    switch platform {
    case "macos": return "laptopcomputer"
    case "ios": return "iphone"
    case "android": return "phone"
    case "windows": return "pc"
    case "linux": return "terminal"
    default: return "circle.grid.2x2"
    }
}

private func rmLanPlatformLabel(_ platform: String) -> String {
    switch platform {
    case "macos": return "macOS"
    case "ios": return "iPhone / iPad"
    case "android": return "Android"
    case "windows": return "Windows"
    case "linux": return "Linux"
    default: return "Устройство"
    }
}

/// Карточка «Локальная сеть» в стиле iPhone-приложения: статус автоматической
/// синхронизации, активное устройство, список онлайн-устройств и честная
/// пометка «без шифрования».
struct LanSyncCard: View {
    @EnvironmentObject private var lan: LanSyncService

    private var statusText: String {
        guard lan.isRunning else { return "Синхронизация запускается…" }
        if lan.peers.isEmpty {
            return "Синхронизация включена · устройств рядом нет"
        }
        return "Синхронизация включена · \(rmCount(lan.peers.count, "устройство", "устройства", "устройств"))"
    }

    private var activeText: String {
        guard let active = lan.activeDeviceId else { return "Активное устройство не выбрано" }
        if active == lan.deviceId { return "Активное устройство: играет здесь" }
        if let peer = lan.peers.first(where: { $0.id == active }) {
            return "Активное устройство: \(peer.name)"
        }
        return "Активное устройство недоступно"
    }

    private var activeTextColor: Color {
        if lan.isActiveUnavailable { return rmLiveText }
        if lan.activeDeviceId == lan.deviceId { return rmAccentText }
        return rmTextSub
    }

    private var transportText: String {
        switch (lan.bonjourReady, lan.udpAvailable) {
        case (true, true): return "Bonjour и multicast"
        case (true, false): return "Bonjour (unicast)"
        case (false, true): return "multicast и broadcast"
        default: return "запуск сети…"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "wifi")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(rmAccentText)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(rmFieldFill))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Локальная сеть")
                        .rmTypography(.body, weight: .semibold)
                        .foregroundColor(rmText)
                    Text(statusText)
                        .rmTypography(.footnote)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(activeText)
                        .rmTypography(.caption, weight: .semibold)
                        .foregroundColor(activeTextColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if !lan.peers.isEmpty {
                    Text("\(lan.peers.count)")
                        .rmTypography(.subheadline, weight: .bold, monospacedDigits: true)
                        .foregroundColor(rmAccentText)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Capsule().fill(rmAccentFill.opacity(0.14)))
                        .accessibilityLabel("Устройств рядом: \(lan.peers.count)")
                }
            }

            if !lan.peers.isEmpty {
                RmDivider()
                ForEach(Array(lan.peers.enumerated()), id: \.element.id) { index, peer in
                    peerRow(peer)
                    if index < lan.peers.count - 1 {
                        RmDivider()
                    }
                }
            }

            Text("Локальная сеть · без шифрования. LAN Sync v2: эфир звучит только на активном устройстве, остальные работают как пульт; громкость и эквалайзер синхронизируются с устройствами Radio Medved в этой же сети. Канал: \(transportText).")
                .rmTypography(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 12, cornerRadius: 16)
        .accessibilityElement(children: .contain)
    }

    private func peerRow(_ peer: LanSyncPeer) -> some View {
        let isActive = lan.activeDeviceId == peer.id
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: rmLanPlatformIcon(peer.platform))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(peer.name)
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmText)
                        .lineLimit(1)
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(rmGreen)
                            .accessibilityLabel("Активное устройство")
                    }
                }
                Text(isActive ? "Играет здесь · \(peerSubtitle(peer))" : peerSubtitle(peer))
                    .rmTypography(.caption)
                    .foregroundColor(isActive ? rmAccentText : rmTextSub)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let playback = peer.playback, playback.station != nil {
                Image(systemName: playback.playing ? "speaker.wave.2.fill" : "pause.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(playback.playing ? rmAccentText : rmTextSub)
                    .accessibilityLabel(playback.playing ? "Играет эфир" : "Пауза")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(peer.name), \(isActive ? "активное устройство, " : "")\(peerSubtitle(peer))")
    }

    private func peerSubtitle(_ peer: LanSyncPeer) -> String {
        if let playback = peer.playback {
            if let station = playback.station {
                let stationName = station == "zoomer" ? "Zoomer Radio" : "Radio Medved"
                return "\(stationName) · AAC \(playback.quality) · \(playback.playing ? "играет" : "пауза")"
            }
            return "Эфир остановлен"
        }
        let title = peer.nowPlayingTitle ?? ""
        let artist = peer.nowPlayingArtist ?? ""
        let media = [title, artist].filter { !$0.isEmpty }.joined(separator: " — ")
        return media.isEmpty ? "Подкаст или превью" : "Подкаст или превью · \(media)"
    }
}

// MARK: - Playback device picker

/// Лист «Подключиться к устройству» в стиле Spotify Connect: «Это устройство»
/// всегда первым, затем онлайн-peer'ы из LAN; активное устройство отмечено.
struct PlaybackDevicePickerSheet: View {
    @EnvironmentObject private var lan: LanSyncService
    @Environment(\.dismiss) private var dismiss

    private var selfIsActive: Bool {
        lan.activeDeviceId == lan.deviceId
    }

    private var selfSubtitle: String {
        selfIsActive ? "Играет здесь · \(lan.deviceName)" : lan.deviceName
    }

    var body: some View {
        RmBackground {
            VStack(spacing: 0) {
                sheetHeader
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if lan.isActiveUnavailable {
                            unavailableBanner
                        }

                        RmGroupHeader(title: "Устройство воспроизведения")
                        RmListCard {
                            deviceRow(
                                id: lan.deviceId,
                                title: "Это устройство",
                                subtitle: selfSubtitle,
                                platform: lan.platform,
                                isActive: selfIsActive
                            )
                            ForEach(Array(lan.peers.enumerated()), id: \.element.id) { _, peer in
                                RmDivider(leading: 58)
                                deviceRow(
                                    id: peer.id,
                                    title: peer.name,
                                    subtitle: peerSubtitle(peer),
                                    platform: peer.platform,
                                    isActive: lan.activeDeviceId == peer.id
                                )
                            }
                        }

                        Text("Локальная сеть · без шифрования. Устройства Radio Medved в этой же сети находятся автоматически; эфир звучит только на выбранном устройстве.")
                            .rmTypography(.caption)
                            .foregroundColor(rmTextSub)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)

                        RmGroupHeader(title: "Вывод звука этого устройства")
                        RmListCard {
                            HStack(alignment: .center, spacing: 12) {
                                Image(systemName: "airplayaudio")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(rmAccentText)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(rmFieldFill)
                                    )
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("AirPlay и Bluetooth")
                                        .rmTypography(.subheadline, weight: .semibold)
                                        .foregroundColor(rmText)
                                    Text("Системный вывод звука этого Mac: AirPlay, Bluetooth-наушники или колонки. Отдельно от выбора устройства LAN Sync.")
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(minHeight: 56)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(width: 356, height: 480)
        .accessibilityElement(children: .contain)
    }

    private var sheetHeader: some View {
        HStack(spacing: 4) {
            Text("Подключиться к устройству")
                .font(rmFont(20, .heavy))
                .foregroundColor(rmText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Button("Готово") {
                dismiss()
            }
            .rmTypography(.subheadline, weight: .semibold)
            .foregroundColor(rmAccentText)
            .frame(minHeight: 44)
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .frame(minHeight: 48)
    }

    private var unavailableBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(rmLiveText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Устройство недоступно")
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmLiveText)
                Text("Активное устройство не в сети. Выберите «Это устройство» или другое устройство из списка.")
                    .rmTypography(.caption)
                    .foregroundColor(rmTextSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmLive.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(rmLive.opacity(0.28), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Устройство недоступно. Выберите другое устройство или это устройство.")
    }

    private func peerSubtitle(_ peer: LanSyncPeer) -> String {
        let platform = rmLanPlatformLabel(peer.platform)
        if lan.activeDeviceId == peer.id {
            return "Играет здесь · \(platform)"
        }
        return platform
    }

    private func deviceRow(
        id: String,
        title: String,
        subtitle: String,
        platform: String,
        isActive: Bool
    ) -> some View {
        Button {
            lan.selectActiveDevice(id)
            RmHaptics.selection()
            rmAnnounce("Устройство воспроизведения: \(title)")
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: rmLanPlatformIcon(platform))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(isActive ? rmAccentText : rmTextSub)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isActive ? rmAccentFill.opacity(0.14) : rmFieldFill)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(rmText)
                        .lineLimit(1)
                    Text(subtitle)
                        .rmTypography(.caption)
                        .foregroundColor(isActive ? rmAccentText : rmTextSub)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if isActive {
                    HStack(spacing: 4) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(rmGreen)
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(rmGreen)
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isActive ? rmAccentFill.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(subtitle)")
        .accessibilityValue(isActive ? "Активное устройство" : "Не выбрано")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
        .help(isActive ? "\(title) — активное устройство" : "Выбрать устройство \(title)")
    }
}
