package ru.radiomedved.app.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull

const val BASE_URL = "https://www.radiomedved.ru"

fun JsonElement?.asStringOrNull(): String? = when (this) {
    null, is JsonNull -> null
    is JsonPrimitive -> content
    else -> null
}

fun JsonElement?.asString(default: String = ""): String = asStringOrNull() ?: default

fun JsonElement?.asInt(default: Int = 0): Int {
    val raw = asStringOrNull() ?: return default
    return raw.toIntOrNull() ?: raw.toDoubleOrNull()?.toInt() ?: default
}

fun JsonElement?.asBoolean(default: Boolean = false): Boolean = when (this) {
    null, is JsonNull -> default
    is JsonPrimitive -> booleanOrNull ?: when (content) {
        "1" -> true
        "0" -> false
        else -> default
    }
    else -> default
}

fun JsonObject.str(vararg keys: String): String =
    keys.firstNotNullOfOrNull { this[it]?.asStringOrNull() } ?: ""

fun JsonObject.strOrNull(vararg keys: String): String? =
    keys.firstNotNullOfOrNull { this[it]?.asStringOrNull() }

fun JsonObject.int(vararg keys: String, default: Int = 0): Int =
    keys.firstNotNullOfOrNull { key -> this[key]?.takeUnless { it is JsonNull }?.asInt(-1)?.takeIf { it != -1 } }
        ?: default

fun JsonObject.bool(vararg keys: String, default: Boolean = false): Boolean {
    val value = keys.firstNotNullOfOrNull { this[it] } ?: return default
    return value.asBoolean(default)
}

fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject

fun JsonObject.arr(key: String): List<JsonElement> = (this[key] as? JsonArray)?.toList() ?: emptyList()

fun JsonObject.objects(key: String): List<JsonObject> = arr(key).mapNotNull { it as? JsonObject }

fun absoluteUrl(path: String?): String? {
    val value = path?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    return when {
        value.startsWith("https://") || value.startsWith("http://") -> value
        value.startsWith("/") -> BASE_URL + value
        else -> "$BASE_URL/$value"
    }
}

data class Channel(
    val id: String,
    val name: String,
    val description: String,
    val logoUrl: String?,
    val streamUrl: String,
    val status: String = "active",
) {
    companion object {
        val fallback = listOf(
            Channel(
                id = "medved",
                name = "Радио Medved",
                description = "Танцевальная музыка и главные хиты",
                logoUrl = null,
                streamUrl = "https://air.radiomedved.ru/rm320_main",
            ),
            Channel(
                id = "zoomer",
                name = "Zoomer Radio",
                description = "Зумерское радио",
                logoUrl = null,
                streamUrl = "https://air.radiomedved.ru/mzr320_main",
            ),
        )
    }
}

fun parseChannel(obj: JsonObject): Channel = Channel(
    id = obj.str("id"),
    name = obj.str("name").ifBlank { "Радио" },
    description = obj.str("description"),
    logoUrl = absoluteUrl(obj.strOrNull("logo_url")),
    streamUrl = obj.str("stream_url"),
    status = obj.str("status").ifBlank { "active" },
)

fun qualityStreamUrl(channelId: String, quality: String): String = when (channelId) {
    "medved" -> if (quality == "128") "https://air.radiomedved.ru/rm128_main" else "https://air.radiomedved.ru/rm320_main"
    "zoomer" -> "https://air.radiomedved.ru/mzr320_main"
    else -> "https://air.radiomedved.ru/rm320_main"
}

data class SiteSettings(
    val showHistory: Boolean = true,
    val showChart: Boolean = false,
    val showNew: Boolean = true,
    val showTest: Boolean = false,
    val showVisualizer: Boolean = false,
    val commentsEnabled: Boolean = true,
    val aboutText: String = "",
    val infoAboutTitle: String = "Medved",
    val infoAboutText: String = "",
    val infoRightsTitle: String = "Правообладателям",
    val infoRightsText: String = "",
    val infoContactsText: String = "",
    val infoVk: String = "https://vk.com/radiomedved",
    val infoTg: String = "https://t.me/radio_medved",
    val infoEmail: String = "",
    val showDonation: Boolean = true,
    val donationUrl: String = "https://dalink.to/radiomedved",
    val chartUpdatedAt: String = "",
    val testActive: Boolean = false,
    val testTracksPerSession: Int = 10,
    val testClipSeconds: Int = 30,
    val guestBannerText: String = "",
    val showGuestBanner: Boolean = false,
)

fun parseSettings(obj: JsonObject): SiteSettings = SiteSettings(
    showHistory = obj.bool("show_history", default = true),
    showChart = obj.bool("show_chart", default = false),
    showNew = obj.bool("show_new", default = true),
    showTest = obj.bool("show_test", default = false),
    showVisualizer = obj.bool("show_visualizer", default = false),
    commentsEnabled = obj.bool("comments_enabled", default = true),
    aboutText = obj.str("about_text"),
    infoAboutTitle = obj.str("info_about_title").ifBlank { "Medved" },
    infoAboutText = obj.str("info_about_text"),
    infoRightsTitle = obj.str("info_rights_title").ifBlank { "Правообладателям" },
    infoRightsText = obj.str("info_rights_text"),
    infoContactsText = obj.str("info_contacts_text"),
    infoVk = obj.str("info_vk").ifBlank { "https://vk.com/radiomedved" },
    infoTg = obj.str("info_tg").ifBlank { "https://t.me/radio_medved" },
    infoEmail = obj.str("info_email"),
    showDonation = obj.bool("show_donation", default = true),
    chartUpdatedAt = obj.str("chart_updated_at"),
    testActive = obj.bool("test_active", default = false),
    testTracksPerSession = obj.int("test_tracks_per_session", default = 10),
    testClipSeconds = obj.int("test_clip_seconds", default = 30),
    guestBannerText = obj.str("guest_banner_text"),
    showGuestBanner = obj.bool("show_guest_banner", default = false),
)

data class NowPlaying(
    val channelId: String,
    val title: String,
    val artist: String,
    val coverUrl: String?,
    val streamUrl: String?,
    val trackId: Int?,
    val startedAt: String?,
    val hidden: Boolean,
)

fun parseNowPlaying(obj: JsonObject, channelId: String): NowPlaying = NowPlaying(
    channelId = obj.str("channelId").ifBlank { channelId },
    title = obj.str("title").ifBlank { "Прямой эфир" },
    artist = obj.str("artist").ifBlank { "Radio Medved" },
    coverUrl = absoluteUrl(obj.strOrNull("cover")),
    streamUrl = obj.strOrNull("streamUrl")?.let(::absoluteUrl),
    trackId = obj.strOrNull("trackId")?.toIntOrNull(),
    startedAt = obj.strOrNull("startedAt"),
    hidden = obj.bool("hidden"),
)

data class TrackItem(
    val id: Int,
    val title: String,
    val artist: String,
    val coverUrl: String?,
    val previewUrl: String? = null,
    val customClipUrl: String? = null,
    val likeCount: Int = 0,
    val playCount: Int = 0,
    val firstSeenAt: String? = null,
    val lastPlayedAt: String? = null,
)

fun parseTrack(obj: JsonObject): TrackItem = TrackItem(
    id = obj.int("id", "track_id"),
    title = obj.str("title"),
    artist = obj.str("artist"),
    coverUrl = absoluteUrl(obj.strOrNull("cover_url", "cover")),
    previewUrl = absoluteUrl(obj.strOrNull("preview_url")),
    customClipUrl = absoluteUrl(obj.strOrNull("custom_clip_url")),
    likeCount = obj.int("like_count"),
    playCount = obj.int("play_count"),
    firstSeenAt = obj.strOrNull("first_seen_at"),
    lastPlayedAt = obj.strOrNull("last_played_at"),
)

data class HistoryItem(
    val playedAt: String,
    val id: Int,
    val title: String,
    val artist: String,
    val coverUrl: String?,
)

fun parseHistoryItem(obj: JsonObject): HistoryItem = HistoryItem(
    playedAt = obj.str("played_at"),
    id = obj.int("id", "track_id"),
    title = obj.str("title"),
    artist = obj.str("artist"),
    coverUrl = absoluteUrl(obj.strOrNull("cover_url", "cover")),
)

data class HourCount(val hour: Int, val count: Int)

fun parseHourCount(obj: JsonObject): HourCount = HourCount(obj.int("hour"), obj.int("count"))

data class ChartItem(
    val position: Int,
    val prevPosition: Int?,
    val arrow: String,
    val trackId: Int,
    val title: String,
    val artist: String,
    val coverUrl: String?,
    val previewUrl: String?,
    val likeCount: Int,
)

data class ChartData(val updatedAt: String?, val items: List<ChartItem>)

fun parseChartItem(obj: JsonObject): ChartItem = ChartItem(
    position = obj.int("position"),
    prevPosition = obj.strOrNull("prev_position")?.toIntOrNull(),
    arrow = obj.str("arrow"),
    trackId = obj.int("track_id", "id"),
    title = obj.str("title"),
    artist = obj.str("artist"),
    coverUrl = absoluteUrl(obj.strOrNull("cover_url", "cover")),
    previewUrl = absoluteUrl(obj.strOrNull("preview_url")),
    likeCount = obj.int("like_count"),
)

data class NewSlotItem(
    val slotId: Int,
    val sortOrder: Int,
    val track: TrackItem,
)

fun parseNewSlot(obj: JsonObject): NewSlotItem = NewSlotItem(
    slotId = obj.int("slot_id"),
    sortOrder = obj.int("sort_order"),
    track = parseTrack(obj),
)

data class Episode(
    val id: Int,
    val podcastId: String,
    val num: String,
    val date: String,
    val duration: String,
    val previewUrl: String?,
    val description: String,
    val createdAt: String?,
)

fun parseEpisode(obj: JsonObject): Episode = Episode(
    id = obj.int("id"),
    podcastId = obj.str("podcast_id"),
    num = obj.str("num"),
    date = obj.str("date"),
    duration = obj.str("duration"),
    previewUrl = absoluteUrl(obj.strOrNull("preview_url")),
    description = obj.str("description"),
    createdAt = obj.strOrNull("created_at"),
)

data class Podcast(
    val id: String,
    val title: String,
    val description: String,
    val imageUrl: String?,
    val isComingSoon: Boolean,
    val isHidden: Boolean,
    val sortOrder: Int,
    val episodes: List<Episode>,
)

fun parsePodcast(obj: JsonObject): Podcast = Podcast(
    id = obj.str("id"),
    title = obj.str("title"),
    description = obj.str("description"),
    imageUrl = absoluteUrl(obj.strOrNull("image_url")),
    isComingSoon = obj.bool("is_coming_soon"),
    isHidden = obj.bool("is_hidden"),
    sortOrder = obj.int("sort_order"),
    episodes = obj.objects("episodes").map(::parseEpisode),
)

data class ExternalLink(
    val service: String,
    val url: String,
    val name: String,
    val color: String,
)

fun parseExternalLink(obj: JsonObject): ExternalLink = ExternalLink(
    service = obj.str("service"),
    url = obj.str("url"),
    name = obj.str("name").ifBlank { obj.str("service") },
    color = obj.str("color").ifBlank { "#FF8A00" },
)

data class Comment(
    val id: Int,
    val userId: Int?,
    val username: String,
    val body: String,
    val createdAt: String,
    val likesCount: Int,
    val isLiked: Boolean,
    val avatarUrl: String?,
)

fun parseComment(obj: JsonObject): Comment = Comment(
    id = obj.int("id"),
    userId = obj.strOrNull("user_id")?.toIntOrNull(),
    username = obj.str("username", "user_name", "author").ifBlank { "Слушатель" },
    body = obj.str("body", "text", "comment"),
    createdAt = obj.str("created_at"),
    likesCount = obj.int("likes_count", "likes"),
    isLiked = obj.bool("is_liked", "liked"),
    avatarUrl = absoluteUrl(obj.strOrNull("avatar_url", "avatar")),
)

data class TrackDetails(
    val track: TrackItem,
    val links: List<ExternalLink>,
    val comments: List<Comment>,
)

data class User(
    val id: Int,
    val email: String,
    val username: String?,
    val bio: String?,
    val avatarUrl: String?,
    val role: String,
    val emailVerified: Boolean,
    val gender: String?,
) {
    val displayName: String
        get() = username?.takeIf { it.isNotBlank() } ?: email.substringBefore('@')
}

fun parseUser(obj: JsonObject): User = User(
    id = obj.int("id"),
    email = obj.str("email"),
    username = obj.strOrNull("username"),
    bio = obj.strOrNull("bio"),
    avatarUrl = absoluteUrl(obj.strOrNull("avatar_url")),
    role = obj.str("role").ifBlank { "user" },
    emailVerified = obj.bool("email_verified"),
    gender = obj.strOrNull("gender"),
)

data class ProfileStats(
    val favorites: Int = 0,
    val comments: Int = 0,
    val tests: Int = 0,
)

data class TestHistoryItem(
    val id: Int,
    val trackId: Int,
    val title: String,
    val artist: String,
    val coverUrl: String?,
    val score: Int,
    val verdict: String?,
    val createdAt: String?,
    val isHidden: Boolean = false,
)

fun parseTestHistoryItem(obj: JsonObject): TestHistoryItem = TestHistoryItem(
    id = obj.int("id"),
    trackId = obj.int("track_id", "trackId"),
    title = obj.str("title"),
    artist = obj.str("artist"),
    coverUrl = absoluteUrl(obj.strOrNull("cover_url", "cover")),
    score = obj.int("score"),
    verdict = obj.strOrNull("verdict"),
    createdAt = obj.strOrNull("created_at", "createdAt"),
    isHidden = obj.bool("is_hidden"),
)

data class TestSessionSummary(
    val id: Int,
    val email: String,
    val answered: Int,
    val planned: Int,
    val startedAt: String,
    val finishedAt: String?,
)

fun parseTestSessionSummary(obj: JsonObject): TestSessionSummary = TestSessionSummary(
    id = obj.int("id"),
    email = obj.str("email"),
    answered = obj.int("answered"),
    planned = obj.int("planned"),
    startedAt = obj.str("started_at"),
    finishedAt = obj.strOrNull("finished_at"),
)

data class ProfileData(
    val user: User,
    val stats: ProfileStats,
    val tests: List<TestSessionSummary>,
)

data class MyComment(
    val id: Int,
    val trackId: Int,
    val title: String,
    val artist: String,
    val body: String,
    val createdAt: String,
    val isHidden: Boolean,
)

fun parseMyComment(obj: JsonObject): MyComment = MyComment(
    id = obj.int("id"),
    trackId = obj.int("track_id", "trackId"),
    title = obj.str("title"),
    artist = obj.str("artist"),
    body = obj.str("body", "text"),
    createdAt = obj.str("created_at"),
    isHidden = obj.bool("is_hidden"),
)

data class TestEligibility(
    val allowed: Boolean,
    val waitSec: Int,
    val cooldownHours: Int,
    val pendingSessionId: String?,
)

data class TestTrack(
    val id: Int,
    val title: String,
    val artist: String,
    val coverUrl: String?,
    val clipUrl: String?,
)

data class TestSession(
    val sessionId: String,
    val tracks: List<TestTrack>,
    val answered: Int,
)

data class SendCodeResult(val cooldown: Int, val isNew: Boolean)

data class AuthResult(val user: User, val isNew: Boolean = false)

data class MeState(
    val favorites: Set<Int>,
    val likes: Set<Int>,
    val volume: Float?,
)

data class VkConfig(val enabled: Boolean)

class ApiException(val status: Int, message: String) : Exception(message)
