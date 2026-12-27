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

@MainActor
final class AudioPlayer: NSObject, ObservableObject {
    @Published private(set) var current: PlaybackDescriptor?
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var bufferedPosition: Double = 0
    @Published private(set) var volume: Float = 1
    @Published private(set) var errorMessage: String?
    @Published private(set) var metadataTitle = ""
    @Published private(set) var metadataArtist = ""
    @Published private(set) var artworkURL: String?

    var onVolumeChanged: (@MainActor (Float) -> Void)?
    var onNextStation: (@MainActor () -> Void)?
    var onPreviousStation: (@MainActor () -> Void)?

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
    private var artworkImage: UIImage?
    private var loadedArtworkURL: String?

    init(api: RadioAPI, equalizer: EqualizerStore) {
        self.api = api
        super.init()
        let savedVolume: Float = defaults.object(forKey: "rm_volume") == nil ? 1 : defaults.float(forKey: "rm_volume")
        volume = min(max(savedVolume, 0), 1)
        player.volume = volume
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
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
            wasPlayingBeforeInterruption = isPlaying
            if isPlaying {
                pause()
            }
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
        if reason == .oldDeviceUnavailable, isPlaying {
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
            title: channel.name,
            artist: "Прямой эфир",
            artworkURL: channel.logoURL
        )
        metadataTitle = channel.name
        metadataArtist = "Прямой эфир"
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
        player.pause()
        if current?.kind == .live {
            metadataTask?.cancel()
            metadataTask = nil
            player.replaceCurrentItem(with: nil)
        }
        deactivateAudioSession()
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
        } else if player.currentItem != nil {
            configureAudioSession()
            playIntent = true
            isPlaying = true
            isBuffering = true
            player.play()
            updateNowPlayingInfo()
        } else {
            loadAndPlay(descriptor: descriptor, urlString: descriptor.url)
        }
    }

    func stop() {
        loadTask?.cancel()
        metadataTask?.cancel()
        retryTask?.cancel()
        artworkTask?.cancel()
        loadTask = nil
        metadataTask = nil
        retryTask = nil
        artworkTask = nil
        playIntent = false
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
        errorMessage = nil
        deactivateAudioSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    func seek(to seconds: Double) {
        guard let current = current, current.kind != .live else { return }
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        position = target
        updateNowPlayingInfo()
    }

    func setVolume(_ value: Float, syncServer: Bool = true) {
        let clamped = min(max(value, 0), 1)
        volume = clamped
        player.volume = clamped
        defaults.set(clamped, forKey: "rm_volume")
        if syncServer {
            onVolumeChanged?(clamped)
        }
    }

    func applyServerVolume(_ value: Float) {
        setVolume(value, syncServer: false)
    }

    // MARK: - Loading

    private func loadAndPlay(descriptor: PlaybackDescriptor, urlString: String) {
        loadTask?.cancel()
        retryTask?.cancel()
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
        guard current?.mediaId == descriptor.mediaId else { return }
        let item = AVPlayerItem(asset: asset)
        if let track = audioTrack, let tap = EqualizerTapFactory.makeTap(dsp: dsp) {
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            item.audioMix = mix
        }
        observeItem(item)
        player.replaceCurrentItem(with: item)
        configureAudioSession()
        player.volume = volume
        player.automaticallyWaitsToMinimizeStalling = true
        player.play()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self = self else { return }
            self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate ||
                self.player.currentItem?.status == .unknown
        }
        updateNowPlayingInfo()
    }

    private func observeItem(_ item: AVPlayerItem) {
        itemStatusObservation = nil
        if let token = itemFailureObserver {
            NotificationCenter.default.removeObserver(token)
        }
        if let token = itemEndObserver {
            NotificationCenter.default.removeObserver(token)
        }
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let message = item.error?.localizedDescription
            Task { @MainActor [weak self] in
                self?.handleItemStatus(status, errorMessage: message)
            }
        }
        itemFailureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleItemFailure()
            }
        }
        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if self.current?.kind == .live && self.playIntent {
                    self.scheduleReconnect()
                } else {
                    self.playIntent = false
                    self.isPlaying = false
                    self.isBuffering = false
                    self.position = self.duration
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
                if let now = try? await self.api.nowPlaying(channel: channelId) {
                    await MainActor.run {
                        guard self.current?.kind == .live, self.current?.channelId == channelId else { return }
                        self.metadataTitle = now.title
                        self.metadataArtist = now.artist
                        self.artworkURL = now.coverURL
                        self.updateNowPlayingInfo()
                        self.loadArtwork(url: now.coverURL)
                    }
                }
                try? await Task.sleep(nanoseconds: 7_000_000_000)
            }
        }
    }

    private func loadArtwork(url: String?) {
        artworkTask?.cancel()
        guard let url = url, !url.isEmpty else {
            artworkImage = nil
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
                guard self.artworkURL == url || self.loadedArtworkURL == nil || self.artworkURL == nil else { return }
                self.artworkImage = image
                self.loadedArtworkURL = image != nil ? url : nil
                self.updateNowPlayingInfo()
            }
        }
    }

    private func localChannelImage(_ channelId: String) -> UIImage? {
        guard let logo = UIImage(named: channelId == "zoomer" ? "ChannelZoomer" : "ChannelMedved") else {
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
