import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    /// Общий экземпляр для SwiftUI-сцены и CarPlay-сцены (iPhone).
    static let shared = AppModel()

    let api = RadioAPI()
    let equalizer = EqualizerStore()
    let player: AudioPlayer
    let lanSync: LanSyncService

    @Published var settings = SiteSettings()
    @Published var channels = Channel.fallback
    @Published var user: User?
    @Published var favorites: Set<Int> = []
    @Published var likes: Set<Int> = []
    @Published var authLoading = true
    @Published var showAuth = false
    @Published var siteError: String?

    private let defaults = UserDefaults.standard
    private var saveVolumeTask: Task<Void, Never>?

    init() {
        lanSync = LanSyncService()
        player = AudioPlayer(api: api, equalizer: equalizer)
        player.onVolumeChanged = { [weak self] value in
            self?.saveVolume(value)
        }
        player.onNextStation = { [weak self] in
            self?.switchLiveStation(offset: 1)
        }
        player.onPreviousStation = { [weak self] in
            self?.switchLiveStation(offset: -1)
        }
        configureLanSync()
        Task {
            await refreshSite()
            await refreshSession()
        }
    }

    private func configureLanSync() {
        player.resolveLiveOwnership = { [weak self] in
            self?.lanSync.resolveLiveOwnershipForLocalCommand() ?? true
        }
        player.isRemoteActiveDevice = { [weak self] in
            self?.lanSync.hasRemoteActiveDevice ?? false
        }
        player.onSyncStateChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.lanSync.handleLocalStateChanged()
            }
        }
        equalizer.onLocalSettingsChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.lanSync.handleLocalStateChanged()
            }
        }
        lanSync.configure(callbacks: LanSyncCallbacks(
            readSnapshot: { [weak self] in self?.lanSnapshot() ?? .empty },
            readNowPlaying: { [weak self] in self?.lanNowPlaying() },
            localStateIsNonLive: { [weak self] in
                self?.player.isNonLivePlayback ?? false
            },
            applyActiveDeviceSelection: { [weak self] isLocal in
                self?.player.applyLocalActiveDeviceSelection(isLocalDevice: isLocal)
            },
            applyRemoteActiveDevice: { [weak self] activeDeviceId, playback, localNonLive in
                self?.applyRemoteActiveDevice(
                    activeDeviceId: activeDeviceId,
                    playback: playback,
                    localStateIsNonLive: localNonLive
                )
            },
            applyVolume: { [weak self] volume, muted in
                self?.player.applyRemoteVolume(volume, muted: muted)
            },
            applyEqualizer: { [weak self] payload in
                self?.equalizer.applyRemote(payload.settings)
            }
        ))
        lanSync.start()
    }

    private func lanSnapshot() -> LanSyncSnapshot {
        let playback: LanPlaybackPayload?
        if let current = player.current {
            if current.kind == .live {
                playback = LanPlaybackPayload(
                    station: current.channelId ?? "medved",
                    quality: current.quality ?? "320",
                    playing: player.isPlaying
                )
            } else {
                playback = nil
            }
        } else {
            playback = LanPlaybackPayload(station: nil, quality: "320", playing: false)
        }
        return LanSyncSnapshot(
            volume: player.volume,
            muted: player.isMuted,
            activeDeviceId: lanSync.activeDeviceId,
            playback: playback,
            equalizer: LanEqualizerPayload(settings: equalizer.settings)
        )
    }

    private func lanNowPlaying() -> LanNowPlayingPayload? {
        guard let current = player.current else { return nil }
        let isLive = current.kind == .live
        let title = isLive && !player.metadataTitle.isEmpty ? player.metadataTitle : current.title
        let artist = isLive && !player.metadataArtist.isEmpty ? player.metadataArtist : current.artist
        if title.isEmpty && artist.isEmpty { return nil }
        return LanNowPlayingPayload(title: title, artist: artist)
    }

    private func channelForStation(_ station: String) -> Channel {
        channels.first(where: { $0.id == station })
            ?? Channel.fallback.first(where: { $0.id == station })
            ?? Channel.fallback[0]
    }

    private func applyRemotePlayback(_ playback: LanPlaybackPayload) {
        let channel = playback.station.map { channelForStation($0) }
        player.applyRemotePlayback(channel: channel, quality: playback.quality, playing: playback.playing)
    }

    private func applyRemoteActiveDevice(
        activeDeviceId: String?,
        playback: LanPlaybackPayload?,
        localStateIsNonLive: Bool
    ) {
        let action = LanRemotePlaybackPolicy.action(
            activeDeviceId: activeDeviceId,
            selfDeviceId: lanSync.deviceId,
            playback: playback,
            localStateIsNonLive: localStateIsNonLive
        )
        switch action {
        case .ignoreNonLive:
            let rememberedRemote = LanRemotePlaybackPolicy.remoteLiveWhileNonLive(
                activeDeviceId: activeDeviceId,
                selfDeviceId: lanSync.deviceId,
                playback: playback,
                localStateIsNonLive: localStateIsNonLive
            )
            if activeDeviceId == lanSync.deviceId {
                player.clearSavedRemoteLive()
            } else if let remotePlayback = rememberedRemote {
                let channel = remotePlayback.station.map { channelForStation($0) }
                player.rememberRemotePlayback(
                    channel: channel,
                    quality: remotePlayback.quality,
                    playing: remotePlayback.playing
                )
            }
        case .none:
            break
        case .applyLocally(let remotePlayback):
            applyRemotePlayback(remotePlayback)
        case .mirrorLocally(let remotePlayback):
            let channel = remotePlayback.station.map { channelForStation($0) }
            player.applyMirroredPlayback(
                channel: channel,
                quality: remotePlayback.quality,
                playing: remotePlayback.playing
            )
        case .releaseLocalLive:
            player.relinquishLiveAudioPreservingState()
        }
    }

    func requestAuth() {
        showAuth = true
    }

    func refreshSite() async {
        do {
            let loadedSettings = try await api.settings()
            settings = loadedSettings
        } catch {
            siteError = error.localizedDescription
        }
        do {
            let loadedChannels = try await api.channels()
            if !loadedChannels.isEmpty {
                channels = loadedChannels
            }
        } catch {
            if siteError == nil { siteError = error.localizedDescription }
        }
    }

    func refreshSession() async {
        authLoading = true
        defer { authLoading = false }
        do {
            let current = try await api.me()
            user = current
            if current != nil {
                await loadAccountState()
            } else {
                favorites = []
                likes = []
            }
        } catch {
            user = nil
            favorites = []
            likes = []
        }
    }

    private func loadAccountState() async {
        guard let state = try? await api.meState() else { return }
        favorites = state.favorites
        likes = state.likes
        if let volume = state.volume {
            player.applyServerVolume(volume)
        }
    }

    func sendAuthCode(email: String) async throws -> SendCodeResult {
        try await api.sendAuthCode(email: email)
    }

    func verifyAuthCode(email: String, code: String, username: String?, gender: String?) async throws -> AuthResult {
        let result = try await api.verifyAuthCode(email: email, code: code, username: username, gender: gender)
        await applyLoggedIn(result.user)
        rememberEmail(email)
        return result
    }

    func login(email: String, password: String) async throws -> AuthResult {
        let result = try await api.login(email: email, password: password)
        await applyLoggedIn(result.user)
        rememberEmail(email)
        return result
    }

    private func applyLoggedIn(_ current: User) async {
        user = current
        await loadAccountState()
        showAuth = false
    }

    func logout() async {
        try? await api.logout()
        user = nil
        favorites = []
        likes = []
    }

    func refreshUser() async {
        if let current = try? await api.me() {
            user = current
        }
    }

    func importWebViewSession() {
        Task {
            await refreshSession()
            if user != nil {
                showAuth = false
            }
        }
    }

    func toggleFavorite(trackId: Int) async throws -> Bool {
        guard user != nil else {
            throw APIError(status: 401, message: "Войдите в аккаунт, чтобы добавить трек в избранное.")
        }
        let favorited = try await api.toggleFavorite(trackId: trackId)
        if favorited {
            favorites.insert(trackId)
        } else {
            favorites.remove(trackId)
        }
        return favorited
    }

    func isFavorite(_ trackId: Int) -> Bool {
        favorites.contains(trackId)
    }

    func saveVolume(_ value: Float) {
        guard user != nil else { return }
        saveVolumeTask?.cancel()
        saveVolumeTask = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !Task.isCancelled {
                try? await api.saveVolume(value)
            }
        }
    }

    func persistedEmail() -> String {
        defaults.string(forKey: "rm_last_email") ?? ""
    }

    func rememberEmail(_ email: String) {
        defaults.set(email, forKey: "rm_last_email")
    }

    /// Включает станцию по id (в том числе из CarPlay) через AudioPlayer
    /// с учётом LAN ownership/зеркалирования.
    func switchToStation(_ channelId: String) {
        let channel = channelForStation(channelId)
        let quality: String
        if channel.id == "zoomer" {
            quality = "320"
        } else if let current = player.current,
                  current.kind == .live,
                  current.channelId == channel.id,
                  let existing = current.quality,
                  existing == "128" || existing == "320" {
            quality = existing
        } else {
            quality = "320"
        }
        player.playLive(channel: channel, quality: quality)
    }

    private func switchLiveStation(offset: Int) {
        guard let current = player.current, current.kind == .live else { return }
        guard channels.count > 0 else { return }
        let currentId = current.channelId ?? "medved"
        let index = channels.firstIndex(where: { $0.id == currentId }) ?? 0
        let nextIndex = (index + offset + channels.count) % channels.count
        let next = channels[nextIndex]
        let quality = next.id == "zoomer" ? "320" : (current.quality ?? "320")
        player.playLive(channel: next, quality: quality)
    }
}
