import SwiftUI
import UIKit

struct PlayerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: AudioPlayer
    let onBack: () -> Void
    let navigate: (AppRoute) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(
                    title: "Плеер",
                    subtitle: subtitle,
                    onBack: onBack
                ) {
                    Button {
                        navigate(.equalizer)
                    } label: {
                        Image(systemName: "waveform")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(rmOrange)
                            .frame(width: 38, height: 38)
                    }
                    .buttonStyle(.plain)
                }
                if let current = player.current {
                    playerContent(current)
                } else {
                    EmptyStateView(
                        title: "Сейчас ничего не играет",
                        subtitle: "Включите прямой эфир Radio Medved или Zoomer Radio.",
                        systemImage: "headphones"
                    )
                    PrimaryPillButton(title: "Включить эфир", icon: "play.fill") {
                        let channel = model.channels.first ?? Channel.fallback[0]
                        player.playLive(channel: channel, quality: "320")
                    }
                    .padding(.horizontal, 40)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    private var subtitle: String {
        guard let current = player.current else { return "Сейчас играет" }
        switch current.kind {
        case .live: return "Прямой эфир"
        case .episode: return "Подкаст"
        case .preview: return "Превью"
        }
    }

    @ViewBuilder
    private func playerContent(_ current: PlaybackDescriptor) -> some View {
        let isLive = current.kind == .live
        let title = isLive && !player.metadataTitle.isEmpty ? player.metadataTitle : current.title
        let artist = isLive && !player.metadataArtist.isEmpty ? player.metadataArtist : current.artist
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if isLive {
                    ChannelLogo(channelId: current.channelId ?? "medved", url: nil, size: 190)
                        .frame(width: 240, height: 240)
                } else {
                    CoverArt(url: player.artworkURL ?? current.artworkURL, cornerRadius: 28)
                        .frame(width: 240, height: 240)
                }
                if isLive {
                    Text("В ЭФИРЕ")
                        .font(rmFont(9, .black))
                        .tracking(0.9)
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(rmLive))
                        .padding(12)
                }
            }
            .frame(width: 240, height: 240)
            .background(
                RoundedRectangle(cornerRadius: 28)
                    .fill(LinearGradient(colors: [rmOrange.opacity(0.35), rmBgElev], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(rmBorder, lineWidth: 1))
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 28))

            Spacer().frame(height: 20)
            Text(title.isEmpty ? (isLive ? "Прямой эфир" : "Без названия") : title)
                .font(rmFont(24, .heavy))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 20)
            Spacer().frame(height: 5)
            Text(artist.isEmpty ? "Radio Medved" : artist)
                .font(rmFont(14, .semibold))
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
            if isLive {
                Spacer().frame(height: 8)
                let channelName = model.channels.first(where: { $0.id == current.channelId })?.name ?? (current.channelId ?? "Medved")
                Text("\(channelName) · AAC \(current.quality ?? "320")")
                    .font(rmFont(11, .bold))
                    .foregroundColor(rmOrange)
            }
            Spacer().frame(height: 18)
            if !isLive && player.duration > 0 {
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { min(max(player.position, 0), max(player.duration, 1)) },
                            set: { player.seek(to: $0) }
                        ),
                        in: 0...max(player.duration, 1)
                    )
                    .tint(rmOrange)
                    HStack {
                        Text(formatDuration(player.position))
                        Spacer()
                        Text(formatDuration(player.duration))
                    }
                    .font(rmFont(10, .regular))
                    .foregroundColor(rmTextSub)
                }
                .padding(.horizontal, 20)
            }
            Spacer().frame(height: 14)
            HStack(spacing: 20) {
                if !isLive {
                    Button {
                        player.seek(to: max(0, player.position - 10))
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle().fill(rmOrange).frame(width: 72, height: 72)
                        if player.isBuffering {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .black))
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundColor(.black)
                        }
                    }
                }
                .buttonStyle(ScaleButtonStyle())
                if isLive {
                    Button {
                        player.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        player.seek(to: player.position + 10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            if !isLive {
                Spacer().frame(height: 8)
                SecondaryPillButton(title: "Остановить", icon: "stop.fill") {
                    player.stop()
                }
            }
            Spacer().frame(height: 20)
            VStack(spacing: 12) {
                HStack(spacing: 4) {
                    Button {
                        player.setVolume(player.volume > 0.01 ? 0 : 0.8)
                    } label: {
                        Image(systemName: player.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(rmTextSub)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    Slider(
                        value: Binding(
                            get: { Double(player.volume) },
                            set: { player.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .tint(rmOrange)
                    Text("\(Int(player.volume * 100))%")
                        .font(rmFont(11, .semibold))
                        .foregroundColor(rmTextSub)
                        .frame(width: 38, alignment: .trailing)
                }
                SecondaryPillButton(title: "Открыть эквалайзер", icon: "waveform") {
                    navigate(.equalizer)
                }
                .frame(maxWidth: .infinity)
            }
            .glassCard(padding: 14)
            .padding(.horizontal, 20)
            .padding(.top, 20)
            if isLive {
                HStack(spacing: 10) {
                    ForEach(model.channels) { channel in
                        SecondaryPillButton(title: channel.name) {
                            let quality = channel.id == "zoomer" ? "320" : (current.quality ?? "320")
                            player.playLive(channel: channel, quality: quality)
                        }
                    }
                }
                .padding(.top, 14)
            }
        }
    }
}

struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "О проекте", subtitle: "Radio Medved", onBack: onBack)
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            ChannelLogo(channelId: "medved", url: nil, size: 54)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.settings.infoAboutTitle.isEmpty ? "Medved" : model.settings.infoAboutTitle)
                                    .font(rmFont(20, .heavy))
                                    .foregroundColor(.white)
                                Text(model.settings.aboutText)
                                    .font(rmFont(12, .regular))
                                    .foregroundColor(rmTextSub)
                            }
                        }
                        if !model.settings.infoAboutText.isEmpty {
                            Text(model.settings.infoAboutText)
                                .font(rmFont(13, .regular))
                                .foregroundColor(.white.opacity(0.86))
                                .lineSpacing(3)
                        }
                    }
                    .glassCard(padding: 18)

                    Button {
                        openExternalURL("https://www.radiomedved.ru")
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Официальный сайт")
                                    .font(rmFont(14, .bold))
                                    .foregroundColor(.white)
                                Text("radiomedved.ru")
                                    .font(rmFont(12, .regular))
                                    .foregroundColor(rmOrange)
                            }
                            Spacer()
                            Image(systemName: "headphones")
                                .foregroundColor(rmOrange)
                        }
                        .glassCard(padding: 14)
                    }
                    .buttonStyle(.plain)

                    SectionTitle(title: "Контакты и связь")
                        .padding(.top, 4)
                    if !model.settings.infoContactsText.isEmpty {
                        Text(model.settings.infoContactsText)
                            .font(rmFont(12, .regular))
                            .foregroundColor(rmTextSub)
                            .lineSpacing(2)
                    }
                    HStack(spacing: 8) {
                        ContactChip(title: "ВКонтакте") {
                            openExternalURL(model.settings.infoVk)
                        }
                        ContactChip(title: "Telegram") {
                            openExternalURL(model.settings.infoTg)
                        }
                    }
                    if !model.settings.infoEmail.isEmpty {
                        ContactChip(title: model.settings.infoEmail, subtitle: "Нажмите, чтобы скопировать") {
                            UIPasteboard.general.string = model.settings.infoEmail
                        }
                    }
                    if model.settings.showDonation {
                        Button {
                            openExternalURL(model.settings.donationURL)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(rmOrange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Поддержать радио")
                                        .font(rmFont(14, .bold))
                                        .foregroundColor(.white)
                                    Text("dalink.to/radiomedved — сбор на аэрогриль для студии")
                                        .font(rmFont(11, .regular))
                                        .foregroundColor(rmTextSub)
                                }
                                Spacer()
                            }
                            .glassCard(padding: 16)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)
                    }
                    SectionTitle(title: model.settings.infoRightsTitle.isEmpty ? "Правообладателям" : model.settings.infoRightsTitle)
                        .padding(.top, 6)
                    if !model.settings.infoRightsText.isEmpty {
                        Text(model.settings.infoRightsText)
                            .font(rmFont(11, .regular))
                            .foregroundColor(rmTextSub)
                            .lineSpacing(2)
                    }
                    Text("Radio Medved для iOS · версия 0.2.0\nПотоки, метаданные, обложки, каталог и аккаунт — с официального сайта radiomedved.ru. Названия, логотипы, контент и аудиопотоки принадлежат их правообладателям.")
                        .font(rmFont(10, .regular))
                        .foregroundColor(rmTextSub.opacity(0.55))
                        .lineSpacing(2)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
    }
}

private struct ContactChip: View {
    let title: String
    var subtitle: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(rmFont(12, .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(rmFont(10, .regular))
                        .foregroundColor(rmTextSub)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(rmBgElev))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(rmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
