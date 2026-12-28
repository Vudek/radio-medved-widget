import Foundation

let baseURL = "https://www.radiomedved.ru"

enum AppInfo {
    static let version: String = {
        let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "0.5.0" : trimmed
    }()
    static let userAgent = "RadioMedvedMac/\(version)"
}

enum NewYearEvent {
    private static let moscowCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone(secondsFromGMT: 3 * 3600) ?? .current
        return calendar
    }()

    /// The festive logo runs from December 25 through January 8 inclusive (Moscow time).
    static func isActive(on date: Date = Date()) -> Bool {
        let parts = moscowCalendar.dateComponents([.month, .day], from: date)
        guard let month = parts.month, let day = parts.day else { return false }
        return (month == 12 && day >= 25) || (month == 1 && day <= 8)
    }
}

typealias JSONDict = [String: Any]

extension Dictionary where Key == String, Value == Any {
    private func stringValue(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    func str(_ keys: String...) -> String {
        for key in keys {
            if let value = stringValue(self[key]), !value.isEmpty, value != "null" {
                return value
            }
        }
        return ""
    }

    func strOrNil(_ keys: String...) -> String? {
        for key in keys {
            if let value = stringValue(self[key]), !value.isEmpty, value != "null" {
                return value
            }
        }
        return nil
    }

    func int(_ keys: String...) -> Int {
        for key in keys {
            if let value = self[key] {
                if let s = stringValue(value), let parsed = Int(s) ?? Double(s).map({ Int($0) }) {
                    return parsed
                }
            }
        }
        return 0
    }

    func bool(_ keys: String...) -> Bool {
        for key in keys {
            guard let value = self[key] else { continue }
            if let b = value as? Bool { return b }
            if let n = value as? NSNumber { return n.boolValue }
            if let s = value as? String {
                return s == "true" || s == "1"
            }
        }
        return false
    }

    func boolDefault(_ fallback: Bool, _ key: String) -> Bool {
        guard let value = self[key] else { return fallback }
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String { return s == "true" || s == "1" }
        return fallback
    }

    func obj(_ key: String) -> JSONDict? {
        self[key] as? JSONDict
    }

    func array(_ key: String) -> [Any] {
        self[key] as? [Any] ?? []
    }

    func objects(_ key: String) -> [JSONDict] {
        array(key).compactMap { $0 as? JSONDict }
    }
}

func absoluteURL(_ path: String?) -> String? {
    let value = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if value.isEmpty { return nil }
    if value.hasPrefix("https://") || value.hasPrefix("http://") { return value }
    if value.hasPrefix("/") { return baseURL + value }
    return baseURL + "/" + value
}

func qualityStreamURL(channelId: String, quality: String) -> String {
    switch channelId {
    case "medved":
        return quality == "128" ? "https://air.radiomedved.ru/rm128_main" : "https://air.radiomedved.ru/rm320_main"
    case "zoomer":
        return "https://air.radiomedved.ru/mzr320_main"
    default:
        return "https://air.radiomedved.ru/rm320_main"
    }
}

struct Channel: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let description: String
    let logoURL: String?
    let streamURL: String
    let status: String

    static let fallback: [Channel] = [
        Channel(
            id: "medved",
            name: "Радио Medved",
            description: "Танцевальная музыка и главные хиты",
            logoURL: nil,
            streamURL: "https://air.radiomedved.ru/rm320_main",
            status: "active"
        ),
        Channel(
            id: "zoomer",
            name: "Zoomer Radio",
            description: "Зумерское радио",
            logoURL: nil,
            streamURL: "https://air.radiomedved.ru/mzr320_main",
            status: "active"
        ),
    ]
}

extension Channel {
    /// Название станции для интерфейса: сервер отдаёт короткое «Medved»,
    /// а в макетах и на iPhone станция подписана как «Radio Medved».
    var displayName: String {
        id == "medved" ? "Radio Medved" : name
    }
}

func parseChannel(_ obj: JSONDict) -> Channel {
    Channel(
        id: obj.str("id"),
        name: obj.str("name").isEmpty ? "Радио" : obj.str("name"),
        description: obj.str("description"),
        logoURL: absoluteURL(obj.strOrNil("logo_url")),
        streamURL: obj.str("stream_url"),
        status: obj.str("status").isEmpty ? "active" : obj.str("status")
    )
}

struct SiteSettings: Equatable {
    var showHistory = true
    var showChart = false
    var showNew = true
    var showTest = false
    var showVisualizer = false
    var commentsEnabled = true
    var aboutText = ""
    var infoAboutTitle = "Medved"
    var infoAboutText = ""
    var infoRightsTitle = "Правообладателям"
    var infoRightsText = ""
    var infoContactsText = ""
    var infoVk = "https://vk.com/radiomedved"
    var infoTg = "https://t.me/radio_medved"
    var infoEmail = ""
    var showDonation = true
    var donationURL = "https://dalink.to/radiomedved"
    var chartUpdatedAt = ""
    var testActive = false
    var testTracksPerSession = 10
    var testClipSeconds = 30
    var guestBannerText = ""
    var showGuestBanner = false
}

func parseSettings(_ obj: JSONDict) -> SiteSettings {
    var settings = SiteSettings()
    settings.showHistory = obj.boolDefault(true, "show_history")
    settings.showChart = obj.boolDefault(false, "show_chart")
    settings.showNew = obj.boolDefault(true, "show_new")
    settings.showTest = obj.boolDefault(false, "show_test")
    settings.showVisualizer = obj.boolDefault(false, "show_visualizer")
    settings.commentsEnabled = obj.boolDefault(true, "comments_enabled")
    settings.aboutText = obj.str("about_text")
    settings.infoAboutTitle = obj.str("info_about_title").isEmpty ? "Medved" : obj.str("info_about_title")
    settings.infoAboutText = obj.str("info_about_text")
    settings.infoRightsTitle = obj.str("info_rights_title").isEmpty ? "Правообладателям" : obj.str("info_rights_title")
    settings.infoRightsText = obj.str("info_rights_text")
    settings.infoContactsText = obj.str("info_contacts_text")
    settings.infoVk = obj.str("info_vk").isEmpty ? "https://vk.com/radiomedved" : obj.str("info_vk")
    settings.infoTg = obj.str("info_tg").isEmpty ? "https://t.me/radio_medved" : obj.str("info_tg")
    settings.infoEmail = obj.str("info_email")
    settings.showDonation = obj.boolDefault(true, "show_donation")
    settings.chartUpdatedAt = obj.str("chart_updated_at")
    settings.testActive = obj.boolDefault(false, "test_active")
    settings.testTracksPerSession = obj.int("test_tracks_per_session") == 0 ? 10 : obj.int("test_tracks_per_session")
    settings.testClipSeconds = obj.int("test_clip_seconds") == 0 ? 30 : obj.int("test_clip_seconds")
    settings.guestBannerText = obj.str("guest_banner_text")
    settings.showGuestBanner = obj.boolDefault(false, "show_guest_banner")
    return settings
}

struct NowPlaying: Equatable {
    let channelId: String
    let title: String
    let artist: String
    let coverURL: String?
    let streamURL: String?
    let trackId: Int?
    let startedAt: String?
    let hidden: Bool
}

func parseNowPlaying(_ obj: JSONDict, channelId: String) -> NowPlaying {
    let parsedChannel = obj.str("channelId")
    return NowPlaying(
        channelId: parsedChannel.isEmpty ? channelId : parsedChannel,
        title: obj.str("title").isEmpty ? "Прямой эфир" : obj.str("title"),
        artist: obj.str("artist").isEmpty ? "Radio Medved" : obj.str("artist"),
        coverURL: absoluteURL(obj.strOrNil("cover")),
        streamURL: absoluteURL(obj.strOrNil("streamUrl")),
        trackId: Int(obj.str("trackId")),
        startedAt: obj.strOrNil("startedAt"),
        hidden: obj.bool("hidden")
    )
}

struct TrackItem: Identifiable, Equatable, Hashable {
    let id: Int
    let title: String
    let artist: String
    let coverURL: String?
    let previewURL: String?
    let customClipURL: String?
    let likeCount: Int
    let playCount: Int

    init(
        id: Int,
        title: String,
        artist: String,
        coverURL: String?,
        previewURL: String? = nil,
        customClipURL: String? = nil,
        likeCount: Int = 0,
        playCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.coverURL = coverURL
        self.previewURL = previewURL
        self.customClipURL = customClipURL
        self.likeCount = likeCount
        self.playCount = playCount
    }
}

func parseTrack(_ obj: JSONDict) -> TrackItem {
    TrackItem(
        id: obj.int("id", "track_id"),
        title: obj.str("title"),
        artist: obj.str("artist"),
        coverURL: absoluteURL(obj.strOrNil("cover_url", "cover")),
        previewURL: absoluteURL(obj.strOrNil("preview_url")),
        customClipURL: absoluteURL(obj.strOrNil("custom_clip_url")),
        likeCount: obj.int("like_count"),
        playCount: obj.int("play_count")
    )
}

struct HistoryItem: Identifiable, Equatable, Hashable {
    let playedAt: String
    let id: Int
    let title: String
    let artist: String
    let coverURL: String?
}

func parseHistoryItem(_ obj: JSONDict) -> HistoryItem {
    HistoryItem(
        playedAt: obj.str("played_at"),
        id: obj.int("id", "track_id"),
        title: obj.str("title"),
        artist: obj.str("artist"),
        coverURL: absoluteURL(obj.strOrNil("cover_url", "cover"))
    )
}

struct HourCount: Identifiable, Equatable {
    let hour: Int
    let count: Int
    var id: Int { hour }
}

func parseHourCount(_ obj: JSONDict) -> HourCount {
    HourCount(hour: obj.int("hour"), count: obj.int("count"))
}

struct ChartItem: Identifiable, Equatable {
    let position: Int
    let prevPosition: Int?
    let arrow: String
    let trackId: Int
    let title: String
    let artist: String
    let coverURL: String?
    let previewURL: String?
    let likeCount: Int
    var id: Int { position }
}

struct ChartData: Equatable {
    let updatedAt: String?
    let items: [ChartItem]
}

func parseChartItem(_ obj: JSONDict) -> ChartItem {
    ChartItem(
        position: obj.int("position"),
        prevPosition: Int(obj.str("prev_position")),
        arrow: obj.str("arrow"),
        trackId: obj.int("track_id", "id"),
        title: obj.str("title"),
        artist: obj.str("artist"),
        coverURL: absoluteURL(obj.strOrNil("cover_url", "cover")),
        previewURL: absoluteURL(obj.strOrNil("preview_url")),
        likeCount: obj.int("like_count")
    )
}

struct NewSlotItem: Identifiable, Equatable {
    let slotId: Int
    let sortOrder: Int
    let track: TrackItem
    var id: Int { slotId }
}

func parseNewSlot(_ obj: JSONDict) -> NewSlotItem {
    NewSlotItem(slotId: obj.int("slot_id"), sortOrder: obj.int("sort_order"), track: parseTrack(obj))
}

struct Episode: Identifiable, Equatable, Hashable {
    let id: Int
    let podcastId: String
    let num: String
    let date: String
    let duration: String
    let previewURL: String?
    let description: String
}

func parseEpisode(_ obj: JSONDict) -> Episode {
    Episode(
        id: obj.int("id"),
        podcastId: obj.str("podcast_id"),
        num: obj.str("num"),
        date: obj.str("date"),
        duration: obj.str("duration"),
        previewURL: absoluteURL(obj.strOrNil("preview_url")),
        description: obj.str("description")
    )
}

struct Podcast: Identifiable, Equatable, Hashable {
    let id: String
    let title: String
    let description: String
    let imageURL: String?
    let isComingSoon: Bool
    let isHidden: Bool
    let sortOrder: Int
    let episodes: [Episode]
}

func parsePodcast(_ obj: JSONDict) -> Podcast {
    Podcast(
        id: obj.str("id"),
        title: obj.str("title"),
        description: obj.str("description"),
        imageURL: absoluteURL(obj.strOrNil("image_url")),
        isComingSoon: obj.bool("is_coming_soon"),
        isHidden: obj.bool("is_hidden"),
        sortOrder: obj.int("sort_order"),
        episodes: obj.objects("episodes").map(parseEpisode)
    )
}

struct ExternalLink: Identifiable, Equatable {
    let service: String
    let url: String
    let name: String
    let color: String
    var id: String { service + url }
}

func parseExternalLink(_ obj: JSONDict) -> ExternalLink {
    let service = obj.str("service")
    return ExternalLink(
        service: service,
        url: obj.str("url"),
        name: obj.str("name").isEmpty ? service : obj.str("name"),
        color: obj.str("color").isEmpty ? "#FF8A00" : obj.str("color")
    )
}

struct CommentItem: Identifiable, Equatable {
    let id: Int
    let userId: Int?
    let username: String
    let body: String
    let createdAt: String
    let likesCount: Int
    let isLiked: Bool
    let avatarURL: String?
}

func parseComment(_ obj: JSONDict) -> CommentItem {
    CommentItem(
        id: obj.int("id"),
        userId: Int(obj.str("user_id")),
        username: obj.str("username", "user_name", "author").isEmpty ? "Слушатель" : obj.str("username", "user_name", "author"),
        body: obj.str("body", "text", "comment"),
        createdAt: obj.str("created_at"),
        likesCount: obj.int("likes_count", "likes"),
        isLiked: obj.bool("is_liked", "liked"),
        avatarURL: absoluteURL(obj.strOrNil("avatar_url", "avatar"))
    )
}

struct TrackDetails: Equatable {
    let track: TrackItem
    let links: [ExternalLink]
    let comments: [CommentItem]
}

struct User: Equatable {
    let id: Int
    let email: String
    let username: String?
    let bio: String?
    let avatarURL: String?
    let role: String
    let emailVerified: Bool
    let gender: String?

    var displayName: String {
        if let username = username, !username.trimmingCharacters(in: .whitespaces).isEmpty {
            return username
        }
        return email.components(separatedBy: "@").first ?? email
    }
}

func parseUser(_ obj: JSONDict) -> User {
    User(
        id: obj.int("id"),
        email: obj.str("email"),
        username: obj.strOrNil("username"),
        bio: obj.strOrNil("bio"),
        avatarURL: absoluteURL(obj.strOrNil("avatar_url")),
        role: obj.str("role").isEmpty ? "user" : obj.str("role"),
        emailVerified: obj.bool("email_verified"),
        gender: obj.strOrNil("gender")
    )
}

struct ProfileStats: Equatable {
    var favorites = 0
    var comments = 0
    var tests = 0
}

struct TestHistoryItem: Identifiable, Equatable {
    let id: Int
    let trackId: Int
    let title: String
    let artist: String
    let coverURL: String?
    let score: Int
    let verdict: String?
    let createdAt: String?
    let isHidden: Bool
}

func parseTestHistoryItem(_ obj: JSONDict) -> TestHistoryItem {
    TestHistoryItem(
        id: obj.int("id"),
        trackId: obj.int("track_id", "trackId"),
        title: obj.str("title"),
        artist: obj.str("artist"),
        coverURL: absoluteURL(obj.strOrNil("cover_url", "cover")),
        score: obj.int("score"),
        verdict: obj.strOrNil("verdict"),
        createdAt: obj.strOrNil("created_at", "createdAt"),
        isHidden: obj.bool("is_hidden")
    )
}

struct TestSessionSummary: Identifiable, Equatable {
    let id: Int
    let email: String
    let answered: Int
    let planned: Int
    let startedAt: String
    let finishedAt: String?
}

func parseTestSessionSummary(_ obj: JSONDict) -> TestSessionSummary {
    TestSessionSummary(
        id: obj.int("id"),
        email: obj.str("email"),
        answered: obj.int("answered"),
        planned: obj.int("planned"),
        startedAt: obj.str("started_at"),
        finishedAt: obj.strOrNil("finished_at")
    )
}

struct ProfileData: Equatable {
    let user: User
    let stats: ProfileStats
    let tests: [TestSessionSummary]
}

struct MyComment: Identifiable, Equatable {
    let id: Int
    let trackId: Int
    let title: String
    let artist: String
    let body: String
    let createdAt: String
    let isHidden: Bool
}

func parseMyComment(_ obj: JSONDict) -> MyComment {
    MyComment(
        id: obj.int("id"),
        trackId: obj.int("track_id", "trackId"),
        title: obj.str("title"),
        artist: obj.str("artist"),
        body: obj.str("body", "text"),
        createdAt: obj.str("created_at"),
        isHidden: obj.bool("is_hidden")
    )
}

struct TestEligibility: Equatable {
    let allowed: Bool
    let waitSec: Int
    let cooldownHours: Int
    let pendingSessionId: String?
}

struct TestTrack: Identifiable, Equatable {
    let id: Int
    let title: String
    let artist: String
    let coverURL: String?
    let clipURL: String?
}

struct TestSession: Equatable {
    let sessionId: String
    let tracks: [TestTrack]
    let answered: Int
}

struct SendCodeResult: Equatable {
    let cooldown: Int
    let isNew: Bool
}

struct AuthResult: Equatable {
    let user: User
    let isNew: Bool
}

struct MeState: Equatable {
    let favorites: Set<Int>
    let likes: Set<Int>
    let volume: Float?
}

struct VkConfig: Equatable {
    let enabled: Bool
}

struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}
