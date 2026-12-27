import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    let api = RadioAPI()
    let equalizer = EqualizerStore()
    let player: AudioPlayer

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
        Task {
            await refreshSite()
            await refreshSession()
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
