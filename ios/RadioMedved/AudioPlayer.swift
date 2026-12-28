import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

enum PlaybackKind: String {
    case live
    case episode
    case preview
}

struct PlaybackDescriptor: Equatable {
    let kind: PlaybackKind
    let mediaId: String
    let url: String
    let channelId: String?
    let quality: String?
    let podcastId: String?
    let episodeId: Int?
    let title: String
    let artist: String
    let artworkURL: String?
}

private struct SavedRemoteLiveSession: Equatable {
    let station: String
    let quality: String
    let playing: Bool
}

@MainActor
final class AudioPlayer: NSObject, ObservableObject {
    @Published private(set) var current: PlaybackDescriptor?
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var bufferedPosition: Double = 0
    @Published private(set) var volume: Float = 1
    @Published private(set) var isMuted = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var metadataTitle = ""
    @Published private(set) var metadataArtist = ""
    @Published private(set) var artworkURL: String?

    var onVolumeChanged: (@MainActor (Float) -> Void)?
    var onNextStation: (@MainActor () -> Void)?
    var onPreviousStation: (@MainActor () -> Void)?
    /// Вызывается при локальных изменениях воспроизведения/громкости (не при LAN Sync).
    var onSyncStateChanged: (() -> Void)?
    /// Возвращает true, если эфир должен звучать на этом устройстве.
    /// Может автоматически назначить это устройство активным при локальной команде эфира.
    var resolveLiveOwnership: @MainActor () -> Bool = { true }
    /// Возвращает true, если активное устройство эфира — удалённый peer
    /// (`activeDeviceId != nil && activeDeviceId != self`), не меняя владельца.
    var isRemoteActiveDevice: @MainActor () -> Bool = { false }

    private let player = AVPlayer()
    private let api: RadioAPI
    private let dsp = EqualizerDSP()
    private let defaults = UserDefaults.standard
    private var equalizerCancellable: AnyCancellable?
    private var timeObserver: Any?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var itemFailureObserver: NSObjectProtocol?
    private var itemEndObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var wasPlayingBeforeInterruption = false
    private var loadTask: Task<Void, Never>?
    private var metadataTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var playIntent = false
    private var itemFailed = false
    private var playbackEnded = false
    private var itemMediaId: String?
    private var artworkImage: UIImage?
    private var loadedArtworkURL: String?
    private var isApplyingRemoteChanges = false
    private var audioSessionActive = false
    private var systemNowPlayingVisible = false
    private var savedRemoteLive: SavedRemoteLiveSession?

    /// Подкаст или превью трека играют локально и игнорируют входящий LAN-эфир.
    var isNonLivePlayback: Bool {
        guard let current = current else { return false }
        return current.kind != .live
    }

    init(api: RadioAPI, equalizer: EqualizerStore) {
        self.api = api
        super.init()
        let savedVolume: Float = defaults.object(forKey: "rm_volume") == nil ? 1 : defaults.float(forKey: "rm_volume")
        volume = min(max(savedVolume, 0), 1)
        isMuted = defaults.bool(forKey: "rm_muted")
        player.volume = isMuted ? 0 : volume
        dsp.update(equalizer.settings)
        equalizerCancellable = equalizer.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in
                Task { @MainActor [weak self] in
                    self?.dsp.update(settings)
                }
            }
        observePlayer()
        observeAudioSession()
        configureRemoteCommands()
        addPeriodicTimeObserver()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
        try? session.setActive(true)
        audioSessionActive = true
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        audioSessionActive = false
    }

    private func observeAudioSession() {
        let session = AVAudioSession.sharedInstance()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let rawValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawValue) else { return }
            var shouldResume = false
            if type == .ended {
                let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume)
            }
            Task { @MainActor [weak self] in
                self?.handleInterruption(type: type, shouldResume: shouldResume)
            }
        }
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let rawValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawValue) else { return }
            Task { @MainActor [weak self] in
                self?.handleRouteChange(reason)
            }
        }
    }

    private func handleInterruption(type: AVAudioSession.InterruptionType, shouldResume: Bool) {
        switch type {
        case .began:
            // Зеркальный live-режим не владеет аудиосессией и не должен
            // отправлять паузу удалённому активному устройству.
            guard isPlaying, playIntent else { return }
            wasPlayingBeforeInterruption = true
            pause()
        case .ended:
            let shouldContinue = shouldResume && wasPlayingBeforeInterruption && current != nil
            wasPlayingBeforeInterruption = false
            if shouldContinue {
                resume()
            }
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ reason: AVAudioSession.RouteChangeReason) {
        if reason == .oldDeviceUnavailable, isPlaying, playIntent {
            pause()
        }
    }

    private func observePlayer() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isBuffering = self.playIntent &&
                    (self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate || self.player.currentItem?.status == .unknown)
            }
        }
    }

    private func addPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let seconds = time.seconds
                if seconds.isFinite && seconds >= 0 {
                    self.position = seconds
                }
                if let item = self.player.currentItem {
                    let itemDuration = item.duration.seconds
                    if self.current?.kind == .live {
                        self.duration = 0
                    } else if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                    if let range = item.loadedTimeRanges.last?.timeRangeValue {
                        let buffered = range.start.seconds + range.duration.seconds
                        if buffered.isFinite {
                            self.bufferedPosition = buffered
                        }
                    }
                }
                if self.current?.kind != .live, self.duration > 0 {
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.stopCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if self.current == nil {
                    self.togglePlayPause()
                } else {
                    self.resume()
                }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.current?.kind == .live else { return }
                self.onNextStation?()
            }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.current?.kind == .live else { return }
                self.onPreviousStation?()
            }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = positionEvent.positionTime
            Task { @MainActor in
                self?.seek(to: target)
            }
            return .success
        }
    }

    // MARK: - Public playback API

    func playLive(channel: Channel, quality: String) {
        let normalizedQuality = normalizedLiveQuality(quality, channelId: channel.id)
        if resolveLiveOwnership() {
            startLivePlayback(channel: channel, quality: normalizedQuality)
        } else {
            applyMirroredPlayback(
                channel: channel,
                quality: normalizedQuality,
                playing: true,
                replaceNonLive: true
            )
            notifySyncChanged()
        }
    }

    private func normalizedLiveQuality(_ quality: String, channelId: String) -> String {
        if channelId == "zoomer" { return "320" }
        return quality == "128" ? "128" : "320"
    }

    private func normalizedStationId(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        switch value {
        case "medved", "zoomer":
            return value
        default:
            return nil
        }
    }

    private func rememberRemoteLive(station: String, quality: String, playing: Bool) {
        savedRemoteLive = SavedRemoteLiveSession(
            station: station,
            quality: normalizedLiveQuality(quality, channelId: station),
            playing: playing
        )
    }

    private func rememberMirroredLive(channel: Channel, quality: String, playing: Bool) {
        guard let station = normalizedStationId(channel.id) else { return }
        rememberRemoteLive(station: station, quality: quality, playing: playing)
    }

    private func rememberMirroredLiveDescriptor(_ descriptor: PlaybackDescriptor, playing: Bool) {
        guard descriptor.kind == .live,
              let station = normalizedStationId(descriptor.channelId) else { return }
        rememberRemoteLive(
            station: station,
            quality: descriptor.quality ?? "320",
            playing: playing
        )
    }

    /// Запоминает зеркальный удалённый эфир перед локальным подкастом/превью.
    /// Если уже играет локальный не-эфирный контент, сохранённая сессия не меняется.
    private func rememberCurrentRemoteMirror() {
        guard isRemoteActiveDevice(),
              let descriptor = current,
              descriptor.kind == .live else { return }
        rememberMirroredLiveDescriptor(descriptor, playing: isPlaying)
    }

    /// Тихо запоминает принятый удалённый live-эфир, пока локально играет
    /// подкаст/превью. `channel == nil` — удалённое устройство остановило эфир;
    /// `playback: null` (локальный подкаст/превью) сюда не передаётся и не
    /// затирает сохранённую сессию.
    func rememberRemotePlayback(channel: Channel?, quality: String, playing: Bool) {
        guard let channel = channel else {
            savedRemoteLive = nil
            return
        }
        rememberMirroredLive(channel: channel, quality: quality, playing: playing)
    }

    func clearSavedRemoteLive() {
        savedRemoteLive = nil
    }

    /// Восстанавливает зеркальный удалённый эфир после остановки локального
    /// подкаста/превью, не запуская AVPlayer и не активируя аудиосессию.
    private func restoreSavedRemoteLiveIfNeeded() -> Bool {
        guard isRemoteActiveDevice(),
              let saved = savedRemoteLive,
              let channel = Channel.fallback.first(where: { $0.id == saved.station }) else {
            return false
        }
        savedRemoteLive = nil
        _ = applyMirroredPlayback(
            channel: channel,
            quality: saved.quality,
            playing: saved.playing,
            replaceNonLive: true
        )
        savedRemoteLive = nil
        return true
    }

    private func makeLiveDescriptor(channel: Channel, quality: String, url: String) -> PlaybackDescriptor {
        let normalizedQuality = normalizedLiveQuality(quality, channelId: channel.id)
        return PlaybackDescriptor(
            kind: .live,
            mediaId: "live:\(channel.id):\(normalizedQuality)",
            url: url,
            channelId: channel.id,
            quality: normalizedQuality,
            podcastId: nil,
            episodeId: nil,
            title: channel.name,
            artist: "Прямой эфир",
            artworkURL: channel.logoURL
        )
    }

    private func startLivePlayback(channel: Channel, quality: String) {
        savedRemoteLive = nil
        let normalizedQuality = normalizedLiveQuality(quality, channelId: channel.id)
        defaults.set(channel.id, forKey: "rm_last_channel")
        defaults.set(normalizedQuality, forKey: "rm_last_quality")
        let url = qualityStreamURL(channelId: channel.id, quality: normalizedQuality) +
            "?t=\(Int(Date().timeIntervalSince1970 * 1000))"
        let descriptor = makeLiveDescriptor(channel: channel, quality: normalizedQuality, url: url)
        metadataTitle = channel.name
        metadataArtist = "Прямой эфир"
        artworkTask?.cancel()
        artworkTask = nil
        loadedArtworkURL = nil
        artworkURL = channel.logoURL
        artworkImage = localChannelImage(channel.id)
        loadAndPlay(descriptor: descriptor, urlString: url)
        startMetadataPolling(channelId: channel.id)
        notifySyncChanged()
    }

    func playEpisode(podcast: Podcast, episode: Episode) {
        guard let url = episode.previewURL else { return }
        rememberCurrentRemoteMirror()
        let descriptor = PlaybackDescriptor(
            kind: .episode,
            mediaId: "episode:\(podcast.id):\(episode.id)",
            url: url,
            channelId: nil,
            quality: nil,
            podcastId: podcast.id,
            episodeId: episode.id,
            title: "\(podcast.title) · Выпуск \(episode.num)",
            artist: episode.date,
            artworkURL: podcast.imageURL
        )
        metadataTitle = descriptor.title
        metadataArtist = descriptor.artist
        artworkURL = podcast.imageURL
        artworkImage = nil
        loadAndPlay(descriptor: descriptor, urlString: url)
        loadArtwork(url: podcast.imageURL)
        notifySyncChanged()
    }

    func playPreview(
        url: String,
        title: String,
        artist: String,
        artworkURL: String? = nil,
        mediaId: String? = nil
    ) {
        rememberCurrentRemoteMirror()
        let descriptor = PlaybackDescriptor(
            kind: .preview,
            mediaId: mediaId ?? "preview:\(Int(Date().timeIntervalSince1970 * 1000))",
            url: url,
            channelId: nil,
            quality: nil,
            podcastId: nil,
            episodeId: nil,
            title: title,
            artist: artist,
            artworkURL: artworkURL
        )
        metadataTitle = title
        metadataArtist = artist
        self.artworkURL = artworkURL
        artworkImage = nil
        loadAndPlay(descriptor: descriptor, urlString: url)
        loadArtwork(url: artworkURL)
        notifySyncChanged()
    }

    func playTrack(_ track: TrackItem) {
        let mediaId = "preview:track:\(track.id)"
        if let url = track.customClipURL ?? track.previewURL {
            playPreview(
                url: url,
                title: track.title,
                artist: track.artist,
                artworkURL: track.coverURL,
                mediaId: mediaId
            )
        } else {
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let full = try? await self.api.trackById(id: track.id)
                let url = full?.customClipURL ?? full?.previewURL
                if let url = url {
                    self.playPreview(
                        url: url,
                        title: track.title,
                        artist: track.artist,
                        artworkURL: track.coverURL,
                        mediaId: mediaId
                    )
                }
            }
        }
    }

    func togglePlayPause() {
        if current == nil {
            let channelId = defaults.string(forKey: "rm_last_channel") ?? "medved"
            let quality = defaults.string(forKey: "rm_last_quality") ?? "320"
            let channel = Channel.fallback.first(where: { $0.id == channelId }) ?? Channel.fallback[0]
            playLive(channel: channel, quality: quality)
            return
        }
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func playNextStation() {
        guard current?.kind == .live else { return }
        onNextStation?()
    }

    func playPreviousStation() {
        guard current?.kind == .live else { return }
        onPreviousStation?()
    }

    func pause() {
        guard let descriptor = current else { return }
        if descriptor.kind == .live, !resolveLiveOwnership() {
            mirrorLivePlaying(false)
            notifySyncChanged()
            return
        }
        playIntent = false
        isPlaying = false
        isBuffering = false
        loadTask?.cancel()
        loadTask = nil
        retryTask?.cancel()
        retryTask = nil
        player.pause()
        if descriptor.kind == .live {
            metadataTask?.cancel()
            metadataTask = nil
            clearItemObservers()
            player.replaceCurrentItem(with: nil)
        }
        deactivateAudioSession()
        updateNowPlayingInfo()
        notifySyncChanged()
    }

    func resume() {
        guard let descriptor = current else { return }
        if descriptor.kind == .live {
            if !resolveLiveOwnership() {
                mirrorLivePlaying(true)
                notifySyncChanged()
                return
            }
            startLiveFromDescriptor(descriptor)
            notifySyncChanged()
            return
        }
        if let item = player.currentItem,
           itemMediaId == descriptor.mediaId,
           !itemFailed,
           !playbackEnded,
           item.status != .failed {
            errorMessage = nil
            configureAudioSession()
            playIntent = true
            isPlaying = true
            isBuffering = true
            let itemDuration = item.duration.seconds
            let itemPosition = player.currentTime().seconds
            if itemDuration.isFinite, itemDuration > 0,
               itemPosition.isFinite, itemPosition >= itemDuration - 0.5 {
                player.seek(to: CMTime(seconds: 0, preferredTimescale: 600))
                position = 0
            }
            player.play()
            updateNowPlayingInfo()
        } else {
            loadAndPlay(descriptor: descriptor, urlString: descriptor.url)
        }
        notifySyncChanged()
    }

    func updatePausedLiveQuality(channel: Channel, quality: String) {
        let normalized = normalizedLiveQuality(quality, channelId: channel.id)
        defaults.set(channel.id, forKey: "rm_last_channel")
        defaults.set(normalized, forKey: "rm_last_quality")
        guard let descriptor = current,
              descriptor.kind == .live,
              descriptor.channelId == channel.id,
              !isPlaying else { return }
        let isOwner = resolveLiveOwnership()
        if isOwner {
            savedRemoteLive = nil
        }
        guard descriptor.quality != normalized else {
            if isOwner {
                // Активное устройство могло быть автоматически назначено self.
                notifySyncChanged()
            }
            return
        }
        if !isOwner {
            applyMirroredPlayback(channel: channel, quality: normalized, playing: false)
            notifySyncChanged()
            return
        }
        let url = qualityStreamURL(channelId: channel.id, quality: normalized) +
            "?t=\(Int(Date().timeIntervalSince1970 * 1000))"
        current = PlaybackDescriptor(
            kind: .live,
            mediaId: "live:\(channel.id):\(normalized)",
            url: url,
            channelId: channel.id,
            quality: normalized,
            podcastId: nil,
            episodeId: nil,
            title: descriptor.title,
            artist: descriptor.artist,
            artworkURL: descriptor.artworkURL
        )
        updateNowPlayingInfo()
        notifySyncChanged()
    }

    func stop() {
        if let descriptor = current, descriptor.kind != .live {
            if restoreSavedRemoteLiveIfNeeded() {
                notifySyncChanged()
                return
            }
        }
        savedRemoteLive = nil
        loadTask?.cancel()
        metadataTask?.cancel()
        retryTask?.cancel()
        artworkTask?.cancel()
        clearItemObservers()
        loadTask = nil
        metadataTask = nil
        retryTask = nil
        artworkTask = nil
        playIntent = false
        itemFailed = false
        playbackEnded = false
        itemMediaId = nil
        isPlaying = false
        isBuffering = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        current = nil
        position = 0
        duration = 0
        bufferedPosition = 0
        metadataTitle = ""
        metadataArtist = ""
        artworkURL = nil
        artworkImage = nil
        loadedArtworkURL = nil
        errorMessage = nil
        deactivateAudioSession()
        clearSystemNowPlaying()
        notifySyncChanged()
    }

    func seek(to seconds: Double) {
        guard let current = current, current.kind != .live else { return }
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        position = target
        if duration > 0, target < duration - 0.5 {
            playbackEnded = false
        }
        updateNowPlayingInfo()
    }

    func setVolume(_ value: Float, syncServer: Bool = true) {
        let clamped = min(max(value, 0), 1)
        let wasMuted = isMuted
        let changed = abs(clamped - volume) > 0.0001 || (syncServer && wasMuted)
        volume = clamped
        if syncServer && isMuted && clamped > 0.01 {
            isMuted = false
            defaults.set(false, forKey: "rm_muted")
        }
        player.volume = isMuted ? 0 : clamped
        defaults.set(clamped, forKey: "rm_volume")
        if syncServer {
            onVolumeChanged?(clamped)
        }
        if changed {
            notifySyncChanged()
        }
    }

    /// Громкость с сервера аккаунта: тихое обновление без LAN-эха.
    func applyServerVolume(_ value: Float) {
        let clamped = min(max(value.isFinite ? value : 1, 0), 1)
        guard abs(clamped - volume) > 0.0001 else { return }
        volume = clamped
        player.volume = isMuted ? 0 : clamped
        defaults.set(clamped, forKey: "rm_volume")
    }

    func setMuted(_ muted: Bool) {
        guard muted != isMuted else { return }
        isMuted = muted
        player.volume = muted ? 0 : volume
        defaults.set(muted, forKey: "rm_muted")
        notifySyncChanged()
    }

    func toggleMute() {
        let previousVolume = volume
        if isMuted || volume <= 0.01 {
            if volume <= 0.01 {
                volume = 0.8
                defaults.set(volume, forKey: "rm_volume")
            }
            isMuted = false
        } else {
            isMuted = true
        }
        player.volume = isMuted ? 0 : volume
        defaults.set(isMuted, forKey: "rm_muted")
        if abs(volume - previousVolume) > 0.0001 {
            onVolumeChanged?(volume)
        }
        notifySyncChanged()
    }

    /// Применяет громкость/mute из LAN Sync без локального callback и без эха.
    func applyRemoteVolume(_ value: Float, muted: Bool) {
        let clamped = min(max(value.isFinite ? value : 1, 0), 1)
        let volumeChanged = abs(clamped - volume) > 0.0001
        let mutedChanged = muted != isMuted
        guard volumeChanged || mutedChanged else { return }
        volume = clamped
        isMuted = muted
        player.volume = muted ? 0 : clamped
        defaults.set(clamped, forKey: "rm_volume")
        defaults.set(muted, forKey: "rm_muted")
    }

    /// Применяет удалённое состояние эфира, когда это устройство — активное.
    /// Без эха и без перезапуска, если станция, качество и состояние уже совпадают.
    @discardableResult
    func applyRemotePlayback(channel: Channel?, quality: String, playing: Bool) -> Bool {
        if isNonLivePlayback {
            return false
        }
        savedRemoteLive = nil
        guard let channel = channel else {
            guard current != nil || playIntent || audioSessionActive else { return false }
            withRemoteApplication {
                stop()
            }
            return true
        }
        let normalizedQuality = normalizedLiveQuality(quality, channelId: channel.id)
        if !playing {
            if let current = current, current.kind == .live,
               current.channelId == channel.id,
               (current.quality ?? "320") == normalizedQuality,
               !isPlaying, !playIntent {
                return false
            }
            withRemoteApplication {
                stopStreamKeepPausedLive(channel: channel, quality: normalizedQuality)
            }
            return true
        }
        if let current = current, current.kind == .live,
           current.channelId == channel.id,
           (current.quality ?? "320") == normalizedQuality {
            if playIntent {
                return false
            }
            withRemoteApplication {
                startLivePlayback(channel: channel, quality: normalizedQuality)
            }
            return true
        }
        withRemoteApplication {
            startLivePlayback(channel: channel, quality: normalizedQuality)
        }
        return true
    }

    /// Зеркальный режим (active — другой peer или nil): остановить/освободить
    /// локальный звук эфира и сохранить общую сессию в UI без подключения потока.
    @discardableResult
    func applyMirroredPlayback(
        channel: Channel?,
        quality: String,
        playing: Bool,
        replaceNonLive: Bool = false
    ) -> Bool {
        if !replaceNonLive, let current = current, current.kind != .live {
            return false
        }
        if let channel = channel {
            rememberMirroredLive(channel: channel, quality: quality, playing: playing)
        } else {
            savedRemoteLive = nil
        }
        let hadActualAudio = releaseActualPlayback()
        clearSystemNowPlaying()
        guard let channel = channel else {
            let changed = current != nil || isPlaying || isBuffering ||
                !metadataTitle.isEmpty || !metadataArtist.isEmpty ||
                artworkURL != nil || position != 0 || duration != 0 ||
                bufferedPosition != 0 || errorMessage != nil
            if !changed && !hadActualAudio {
                return false
            }
            current = nil
            isPlaying = false
            isBuffering = false
            errorMessage = nil
            position = 0
            duration = 0
            bufferedPosition = 0
            metadataTitle = ""
            metadataArtist = ""
            artworkURL = nil
            artworkImage = nil
            loadedArtworkURL = nil
            return true
        }
        let normalizedQuality = normalizedLiveQuality(quality, channelId: channel.id)
        let url = qualityStreamURL(channelId: channel.id, quality: normalizedQuality)
        let descriptor = makeLiveDescriptor(channel: channel, quality: normalizedQuality, url: url)
        let stateUnchanged = current == descriptor &&
            isPlaying == playing &&
            !isBuffering &&
            metadataTitle == channel.name &&
            metadataArtist == "Прямой эфир" &&
            artworkURL == channel.logoURL &&
            errorMessage == nil
        if stateUnchanged && !hadActualAudio {
            return false
        }
        current = descriptor
        isPlaying = playing
        isBuffering = false
        errorMessage = nil
        position = 0
        duration = 0
        bufferedPosition = 0
        metadataTitle = channel.name
        metadataArtist = "Прямой эфир"
        artworkURL = channel.logoURL
        artworkImage = localChannelImage(channel.id)
        loadedArtworkURL = nil
        defaults.set(channel.id, forKey: "rm_last_channel")
        defaults.set(normalizedQuality, forKey: "rm_last_quality")
        return true
    }

    /// Явный выбор устройства в списке. Тихий путь: onSyncStateChanged не вызывается,
    /// сервис сам поднимает rev и рассылает state.
    func applyLocalActiveDeviceSelection(isLocalDevice: Bool) {
        savedRemoteLive = nil
        guard let descriptor = current else {
            if isLocalDevice {
                _ = releaseActualPlayback()
                clearSystemNowPlaying()
            }
            return
        }
        guard descriptor.kind == .live else { return }
        if isLocalDevice {
            if isPlaying {
                startLiveFromDescriptor(descriptor)
            } else {
                _ = releaseActualPlayback()
                isPlaying = false
                isBuffering = false
                errorMessage = nil
                updateNowPlayingInfo()
            }
        } else {
            _ = releaseActualPlayback()
            isBuffering = false
            errorMessage = nil
            clearSystemNowPlaying()
        }
    }

    /// Потеря владельца при удалённом playback: null — погасить локальный звук,
    /// не меняя зеркальное состояние сессии.
    func relinquishLiveAudioPreservingState() {
        guard current?.kind == .live else { return }
        _ = releaseActualPlayback()
        isBuffering = false
        errorMessage = nil
        clearSystemNowPlaying()
    }

    private func startLiveFromDescriptor(_ descriptor: PlaybackDescriptor) {
        let channelId = descriptor.channelId ?? "medved"
        let quality = normalizedLiveQuality(descriptor.quality ?? "320", channelId: channelId)
        let url = qualityStreamURL(channelId: channelId, quality: quality) +
            "?t=\(Int(Date().timeIntervalSince1970 * 1000))"
        defaults.set(channelId, forKey: "rm_last_channel")
        defaults.set(quality, forKey: "rm_last_quality")
        let updated = PlaybackDescriptor(
            kind: .live,
            mediaId: "live:\(channelId):\(quality)",
            url: url,
            channelId: channelId,
            quality: quality,
            podcastId: nil,
            episodeId: nil,
            title: descriptor.title,
            artist: descriptor.artist,
            artworkURL: descriptor.artworkURL
        )
        loadAndPlay(descriptor: updated, urlString: url)
        startMetadataPolling(channelId: channelId)
    }

    private func mirrorLivePlaying(_ playing: Bool) {
        _ = releaseActualPlayback()
        playIntent = false
        isPlaying = playing
        isBuffering = false
        errorMessage = nil
        clearSystemNowPlaying()
        if let descriptor = current {
            rememberMirroredLiveDescriptor(descriptor, playing: playing)
        }
    }

    @discardableResult
    private func releaseActualPlayback() -> Bool {
        let hadActual = playIntent || loadTask != nil || metadataTask != nil ||
            retryTask != nil || artworkTask != nil || player.currentItem != nil ||
            isBuffering || audioSessionActive
        guard hadActual else { return false }
        loadTask?.cancel()
        metadataTask?.cancel()
        retryTask?.cancel()
        artworkTask?.cancel()
        clearItemObservers()
        loadTask = nil
        metadataTask = nil
        retryTask = nil
        artworkTask = nil
        playIntent = false
        itemFailed = false
        playbackEnded = false
        itemMediaId = nil
        isBuffering = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        if audioSessionActive {
            deactivateAudioSession()
        }
        clearSystemNowPlaying()
        return true
    }

    private func clearSystemNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard systemNowPlayingVisible || center.nowPlayingInfo != nil else { return }
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
        systemNowPlayingVisible = false
    }

    private func withRemoteApplication(_ body: () -> Void) {
        let previous = isApplyingRemoteChanges
        isApplyingRemoteChanges = true
        body()
        isApplyingRemoteChanges = previous
    }

    private func notifySyncChanged() {
        guard !isApplyingRemoteChanges else { return }
        onSyncStateChanged?()
    }

    private func stopStreamKeepPausedLive(channel: Channel, quality: String) {
        savedRemoteLive = nil
        loadTask?.cancel()
        metadataTask?.cancel()
        retryTask?.cancel()
        artworkTask?.cancel()
        clearItemObservers()
        loadTask = nil
        metadataTask = nil
        retryTask = nil
        artworkTask = nil
        playIntent = false
        itemFailed = false
        playbackEnded = false
        itemMediaId = nil
        isPlaying = false
        isBuffering = false
        errorMessage = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        position = 0
        duration = 0
        bufferedPosition = 0
        let url = qualityStreamURL(channelId: channel.id, quality: quality)
        current = PlaybackDescriptor(
            kind: .live,
            mediaId: "live:\(channel.id):\(quality)",
            url: url,
            channelId: channel.id,
            quality: quality,
            podcastId: nil,
            episodeId: nil,
            title: channel.name,
            artist: "Прямой эфир",
            artworkURL: channel.logoURL
        )
        metadataTitle = channel.name
        metadataArtist = "Прямой эфир"
        artworkURL = channel.logoURL
        artworkImage = localChannelImage(channel.id)
        loadedArtworkURL = nil
        defaults.set(channel.id, forKey: "rm_last_channel")
        defaults.set(quality, forKey: "rm_last_quality")
        deactivateAudioSession()
        updateNowPlayingInfo()
    }

    // MARK: - Loading

    private func loadAndPlay(descriptor: PlaybackDescriptor, urlString: String) {
        loadTask?.cancel()
        retryTask?.cancel()
        clearItemObservers()
        retryTask = nil
        if descriptor.kind != .live {
            metadataTask?.cancel()
            metadataTask = nil
        }
        current = descriptor
        errorMessage = nil
        position = 0
        duration = 0
        bufferedPosition = 0
        playIntent = true
        isPlaying = true
        isBuffering = true
        configureAudioSession()
        updateNowPlayingInfo()
        loadTask = Task { @MainActor [weak self] in
            await self?.loadItem(descriptor: descriptor, urlString: urlString)
        }
    }

    private func loadItem(descriptor: PlaybackDescriptor, urlString: String) async {
        guard let url = URL(string: urlString) else {
            errorMessage = "Некорректный адрес потока"
            isPlaying = false
            isBuffering = false
            return
        }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        var audioTrack: AVAssetTrack?
        do {
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            audioTrack = tracks.first
        } catch {
            audioTrack = nil
        }
        if Task.isCancelled { return }
        guard playIntent, current?.mediaId == descriptor.mediaId else { return }
        let item = AVPlayerItem(asset: asset)
        if let track = audioTrack, let tap = EqualizerTapFactory.makeTap(dsp: dsp) {
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            item.audioMix = mix
        }
        itemFailed = false
        playbackEnded = false
        itemMediaId = descriptor.mediaId
        observeItem(item)
        player.replaceCurrentItem(with: item)
        configureAudioSession()
        player.volume = isMuted ? 0 : volume
        player.automaticallyWaitsToMinimizeStalling = true
        player.play()
        let mediaId = descriptor.mediaId
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self = self, self.playIntent, self.current?.mediaId == mediaId else { return }
            self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate ||
                self.player.currentItem?.status == .unknown
        }
        updateNowPlayingInfo()
    }

    private func clearItemObservers() {
        itemStatusObservation = nil
        if let token = itemFailureObserver {
            NotificationCenter.default.removeObserver(token)
            itemFailureObserver = nil
        }
        if let token = itemEndObserver {
            NotificationCenter.default.removeObserver(token)
            itemEndObserver = nil
        }
    }

    private func observeItem(_ item: AVPlayerItem) {
        clearItemObservers()
        let itemIdentifier = ObjectIdentifier(item)
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let message = item.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self = self,
                      let currentItem = self.player.currentItem,
                      ObjectIdentifier(currentItem) == itemIdentifier else { return }
                self.handleItemStatus(status, errorMessage: message)
            }
        }
        itemFailureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self,
                      let currentItem = self.player.currentItem,
                      ObjectIdentifier(currentItem) == itemIdentifier else { return }
                self.handleItemFailure()
            }
        }
        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self,
                      let currentItem = self.player.currentItem,
                      ObjectIdentifier(currentItem) == itemIdentifier else { return }
                if self.current?.kind == .live && self.playIntent {
                    self.scheduleReconnect()
                } else {
                    self.playIntent = false
                    self.isPlaying = false
                    self.isBuffering = false
                    self.position = self.duration
                    self.playbackEnded = self.current?.kind != .live
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func handleItemStatus(_ status: AVPlayerItem.Status, errorMessage message: String?) {
        switch status {
        case .readyToPlay:
            errorMessage = nil
            isBuffering = playIntent && player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        case .failed:
            errorMessage = message ?? "Не удалось запустить поток. Проверьте подключение и попробуйте ещё раз."
            itemFailed = true
            if current?.kind == .live && playIntent {
                scheduleReconnect()
            } else {
                playIntent = false
                isPlaying = false
                isBuffering = false
                updateNowPlayingInfo()
            }
        case .unknown:
            isBuffering = playIntent
        @unknown default:
            break
        }
    }

    private func handleItemFailure() {
        itemFailed = true
        if current?.kind == .live && playIntent {
            scheduleReconnect()
        } else {
            errorMessage = "Не удалось воспроизвести аудио. Попробуйте повторить позже."
            playIntent = false
            isPlaying = false
            isBuffering = false
            updateNowPlayingInfo()
        }
    }

    private func scheduleReconnect() {
        guard current?.kind == .live, playIntent, retryTask == nil else { return }
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self = self else { return }
                self.retryTask = nil
                guard self.current?.kind == .live, self.playIntent, let descriptor = self.current else { return }
                let channelId = descriptor.channelId ?? "medved"
                let quality = descriptor.quality ?? "320"
                let url = qualityStreamURL(channelId: channelId, quality: quality) +
                    "?t=\(Int(Date().timeIntervalSince1970 * 1000))"
                self.loadAndPlay(descriptor: descriptor, urlString: url)
                self.startMetadataPolling(channelId: channelId)
            }
        }
    }

    // MARK: - Metadata / now playing

    private func startMetadataPolling(channelId: String) {
        metadataTask?.cancel()
        metadataTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self = self else { return }
                if let now = try? await self.api.nowPlaying(channel: channelId), !Task.isCancelled {
                    await MainActor.run {
                        guard self.current?.kind == .live,
                              self.current?.channelId == channelId,
                              self.playIntent else { return }
                        self.metadataTitle = now.title
                        self.metadataArtist = now.artist
                        if let cover = now.coverURL, !cover.isEmpty {
                            self.artworkURL = cover
                        } else {
                            self.artworkURL = self.current?.artworkURL
                        }
                        self.loadArtwork(url: now.coverURL)
                        self.updateNowPlayingInfo()
                    }
                }
                try? await Task.sleep(nanoseconds: 7_000_000_000)
            }
        }
    }

    private func loadArtwork(url: String?) {
        artworkTask?.cancel()
        artworkTask = nil
        guard let url = url, !url.isEmpty else {
            if current?.kind == .live {
                artworkImage = localChannelImage(current?.channelId ?? "medved")
            } else {
                artworkImage = nil
            }
            loadedArtworkURL = nil
            updateNowPlayingInfo()
            return
        }
        if url == loadedArtworkURL, artworkImage != nil { return }
        artworkTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let data = await self.api.fetchData(url)
            if Task.isCancelled { return }
            let image = data.flatMap { UIImage(data: $0) }
            await MainActor.run {
                guard self.artworkURL == url else { return }
                if let image = image {
                    self.artworkImage = image
                    self.loadedArtworkURL = url
                } else if self.current?.kind == .live {
                    self.artworkImage = self.localChannelImage(self.current?.channelId ?? "medved")
                    self.loadedArtworkURL = nil
                } else {
                    self.artworkImage = nil
                    self.loadedArtworkURL = nil
                }
                self.updateNowPlayingInfo()
            }
        }
    }

    private func localChannelImage(_ channelId: String) -> UIImage? {
        let assetName = channelId == "medved" && NewYearEvent.isActive()
            ? "NewYearLogo"
            : (channelId == "zoomer" ? "ChannelZoomer" : "ChannelMedved")
        guard let logo = UIImage(named: assetName) else {
            return nil
        }
        let size = logo.size
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            logo.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func updateNowPlayingInfo() {
        guard let current = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            systemNowPlayingVisible = false
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: metadataTitle.isEmpty ? current.title : metadataTitle,
            MPMediaItemPropertyArtist: metadataArtist.isEmpty ? current.artist : metadataArtist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: current.kind == .live,
        ]
        if let image = artworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        if current.kind != .live, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        systemNowPlayingVisible = true
    }
}
