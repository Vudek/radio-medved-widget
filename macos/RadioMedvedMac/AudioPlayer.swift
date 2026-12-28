import Foundation
import AVFoundation
import MediaPlayer
import Combine
import AppKit

// Аудиодвижок macOS-виджета: AVPlayer для прямого эфира, подкастов и превью,
// MTAudioProcessingTap для эквалайзера, Now Playing / пульт через MediaPlayer.
// В отличие от iOS, на macOS нет AVAudioSession: системная громкость и
// аудиовыход управляются Пунктом управления, а приложение регулирует только
// относительный «уровень радио» (player.volume).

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

@MainActor
final class AudioPlayer: NSObject, ObservableObject {
    @Published private(set) var current: PlaybackDescriptor?
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var bufferedPosition: Double = 0
    @Published private(set) var volume: Float = 1
    /// Отдельный флаг mute: ползунок «Уровень радио» хранит громкость 0…1,
    /// а приглушение не сбрасывает её значение (как в LAN Sync v1).
    @Published private(set) var muted = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var metadataTitle = ""
    @Published private(set) var metadataArtist = ""
    @Published private(set) var artworkURL: String?

    var onVolumeChanged: (@MainActor (Float) -> Void)?
    var onNextStation: (@MainActor () -> Void)?
    var onPreviousStation: (@MainActor () -> Void)?

    /// Флаг тихого применения громкости с сервера аккаунта (без LAN-эха).
    private(set) var isApplyingServerChange = false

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
    private var loadTask: Task<Void, Never>?
    private var metadataTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var playIntent = false
    private var itemFailed = false
    private var playbackEnded = false
    private var itemMediaId: String?
    private var artworkImage: NSImage?
    private var loadedArtworkURL: String?

    init(api: RadioAPI, equalizer: EqualizerStore) {
        self.api = api
        super.init()
        let savedVolume: Float = defaults.object(forKey: "rm_volume") == nil ? 1 : defaults.float(forKey: "rm_volume")
        volume = min(max(savedVolume, 0), 1)
        muted = defaults.bool(forKey: "rm_muted")
        player.volume = muted ? 0 : volume
        dsp.update(equalizer.settings)
        equalizerCancellable = equalizer.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in
                Task { @MainActor [weak self] in
                    self?.dsp.update(settings)
                }
            }
        observePlayer()
        configureRemoteCommands()
        addPeriodicTimeObserver()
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
        defaults.set(channel.id, forKey: "rm_last_channel")
        defaults.set(quality, forKey: "rm_last_quality")
        let url = qualityStreamURL(channelId: channel.id, quality: quality) + "?t=\(Int(Date().timeIntervalSince1970 * 1000))"
        let descriptor = PlaybackDescriptor(
            kind: .live,
            mediaId: "live:\(channel.id):\(quality)",
            url: url,
            channelId: channel.id,
            quality: quality,
            podcastId: nil,
            episodeId: nil,
            title: channel.displayName,
            artist: "Прямой эфир",
            artworkURL: channel.logoURL
        )
        metadataTitle = channel.displayName
        metadataArtist = "Прямой эфир"
        artworkTask?.cancel()
        artworkTask = nil
        loadedArtworkURL = nil
        artworkURL = channel.logoURL
        artworkImage = localChannelImage(channel.id)
        loadAndPlay(descriptor: descriptor, urlString: url)
        startMetadataPolling(channelId: channel.id)
    }

    func playEpisode(podcast: Podcast, episode: Episode) {
        guard let url = episode.previewURL else { return }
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
    }

    func playPreview(
        url: String,
        title: String,
        artist: String,
        artworkURL: String? = nil,
        mediaId: String? = nil
    ) {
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
        guard current != nil else { return }
        playIntent = false
        isPlaying = false
        isBuffering = false
        loadTask?.cancel()
        loadTask = nil
        retryTask?.cancel()
        retryTask = nil
        player.pause()
        if current?.kind == .live {
            metadataTask?.cancel()
            metadataTask = nil
            clearItemObservers()
            player.replaceCurrentItem(with: nil)
        }
        updateNowPlayingInfo()
    }

    func resume() {
        guard let descriptor = current else { return }
        if descriptor.kind == .live {
            let quality = descriptor.quality ?? "320"
            let channelId = descriptor.channelId ?? "medved"
            let url = qualityStreamURL(channelId: channelId, quality: quality) +
                "?t=\(Int(Date().timeIntervalSince1970 * 1000))"
            let updated = PlaybackDescriptor(
                kind: descriptor.kind,
                mediaId: descriptor.mediaId,
                url: url,
                channelId: descriptor.channelId,
                quality: descriptor.quality,
                podcastId: descriptor.podcastId,
                episodeId: descriptor.episodeId,
                title: descriptor.title,
                artist: descriptor.artist,
                artworkURL: descriptor.artworkURL
            )
            loadAndPlay(descriptor: updated, urlString: url)
            startMetadataPolling(channelId: channelId)
        } else if let item = player.currentItem,
                  itemMediaId == descriptor.mediaId,
                  !itemFailed,
                  !playbackEnded,
                  item.status != .failed {
            errorMessage = nil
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
    }

    /// Переводит виджет в состояние «эфир на паузе» без подключения к потоку:
    /// используется при смене качества на паузе и при применении удалённого
    /// состояния LAN Sync (`playing=false, station!=null`). Продолжение
    /// воспроизведения (`resume`) заново откроет свежий поток.
    func applyPausedLive(channel: Channel, quality: String) {
        let normalized = channel.id == "zoomer" ? "320" : (quality == "128" ? "128" : "320")
        defaults.set(channel.id, forKey: "rm_last_channel")
        defaults.set(normalized, forKey: "rm_last_quality")
        playIntent = false
        loadTask?.cancel()
        loadTask = nil
        metadataTask?.cancel()
        metadataTask = nil
        retryTask?.cancel()
        retryTask = nil
        artworkTask?.cancel()
        artworkTask = nil
        clearItemObservers()
        isPlaying = false
        isBuffering = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        errorMessage = nil
        position = 0
        duration = 0
        bufferedPosition = 0
        let url = qualityStreamURL(channelId: channel.id, quality: normalized)
        current = PlaybackDescriptor(
            kind: .live,
            mediaId: "live:\(channel.id):\(normalized)",
            url: url,
            channelId: channel.id,
            quality: normalized,
            podcastId: nil,
            episodeId: nil,
            title: channel.displayName,
            artist: "Прямой эфир",
            artworkURL: channel.logoURL
        )
        metadataTitle = channel.displayName
        metadataArtist = "Прямой эфир"
        artworkURL = channel.logoURL
        artworkImage = localChannelImage(channel.id)
        loadedArtworkURL = nil
        updateNowPlayingInfo()
    }

    func updatePausedLiveQuality(channel: Channel, quality: String) {
        let normalized = channel.id == "zoomer" ? "320" : quality
        guard let descriptor = current,
              descriptor.kind == .live,
              descriptor.channelId == channel.id,
              !isPlaying,
              descriptor.quality != normalized else { return }
        applyPausedLive(channel: channel, quality: normalized)
    }

    func stop() {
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
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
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

    private var effectiveVolume: Float {
        muted ? 0 : volume
    }

    func setVolume(_ value: Float, syncServer: Bool = true) {
        let clamped = min(max(value, 0), 1)
        if syncServer && muted && clamped > 0.01 {
            muted = false
            defaults.set(false, forKey: "rm_muted")
        }
        volume = clamped
        player.volume = effectiveVolume
        defaults.set(clamped, forKey: "rm_volume")
        if syncServer {
            onVolumeChanged?(clamped)
        }
    }

    func setMuted(_ value: Bool) {
        guard muted != value else { return }
        muted = value
        player.volume = effectiveVolume
        defaults.set(muted, forKey: "rm_muted")
    }

    func toggleMuted() {
        let previousVolume = volume
        if muted || volume <= 0.01 {
            if volume <= 0.01 {
                volume = 0.8
                defaults.set(volume, forKey: "rm_volume")
            }
            setMuted(false)
            if abs(volume - previousVolume) > 0.0001 {
                onVolumeChanged?(volume)
            }
        } else {
            setMuted(true)
        }
    }

    /// Громкость с сервера аккаунта: тихое обновление без LAN-эха.
    func applyServerVolume(_ value: Float) {
        let clamped = min(max(value.isFinite ? value : 1, 0), 1)
        guard abs(clamped - volume) > 0.0001 else { return }
        isApplyingServerChange = true
        defer { isApplyingServerChange = false }
        volume = clamped
        player.volume = effectiveVolume
        defaults.set(clamped, forKey: "rm_volume")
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
        player.volume = effectiveVolume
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
            let image = data.flatMap { NSImage(data: $0) }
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

    /// Локальный логотип станции на тёмной фирменной плитке — используется как
    /// обложка Now Playing и заглушка, пока с сервера не пришла обложка трека.
    private func localChannelImage(_ channelId: String) -> NSImage? {
        let assetName = channelId == "medved" && NewYearEvent.isActive()
            ? "NewYearLogo"
            : (channelId == "zoomer" ? "ChannelZoomer" : "ChannelMedved")
        guard let logo = NSImage(named: assetName) else { return nil }
        let size = logo.size
        guard size.width > 0, size.height > 0 else { return logo }
        return NSImage(size: size, flipped: false) { rect in
            NSColor(srgbRed: 0.07, green: 0.07, blue: 0.07, alpha: 1).setFill()
            NSBezierPath(rect: rect).fill()
            logo.draw(in: rect)
            return true
        }
    }

    private func updateNowPlayingInfo() {
        guard let current = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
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
    }
}
