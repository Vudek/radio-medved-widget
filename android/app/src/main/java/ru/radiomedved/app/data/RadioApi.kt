package ru.radiomedved.app.data

import android.content.Context
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

data class CommentLikeResult(val likesCount: Int, val liked: Boolean)
data class CommentPostResult(val comment: Comment?, val autoHidden: Boolean)

class RadioApi(context: Context) {
    private val appContext = context.applicationContext
    private val cookieJar = PersistentCookieJar(appContext)
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        explicitNulls = false
    }
    private val jsonMediaType = "application/json; charset=utf-8".toMediaType()

    private val client = OkHttpClient.Builder()
        .cookieJar(cookieJar)
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .writeTimeout(25, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    val vkLoginUrl: String get() = "$BASE_URL/api/auth/vk"

    fun syncWebViewCookies() {
        cookieJar.syncFromWebView(BASE_URL.toHttpUrl())
    }

    private fun url(path: String, query: List<Pair<String, String?>> = emptyList()): String {
        val builder = BASE_URL.toHttpUrl().newBuilder()
        path.trimStart('/').split('/').forEach { segment -> if (segment.isNotEmpty()) builder.addPathSegment(segment) }
        query.forEach { (key, value) -> if (value != null && value.isNotEmpty()) builder.addQueryParameter(key, value) }
        return builder.build().toString()
    }

    private suspend fun request(
        method: String,
        path: String,
        query: List<Pair<String, String?>> = emptyList(),
        body: JsonElement? = null,
        bodyText: RequestBody? = null,
    ): JsonElement? = withContext(Dispatchers.IO) {
        val requestBody = when {
            bodyText != null -> bodyText
            body != null -> body.toString().toRequestBody(jsonMediaType)
            method == "POST" || method == "PUT" || method == "PATCH" -> ByteArray(0).toRequestBody(jsonMediaType)
            else -> null
        }
        val builder = Request.Builder()
            .url(url(path, query))
            .header("Accept", "application/json")
            .header("User-Agent", "RadioMedvedAndroid/0.2.0")
        if (requestBody != null) {
            builder.method(method, requestBody)
        } else {
            builder.method(method, null)
        }
        try {
            client.newCall(builder.build()).execute().use { response ->
                val text = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    val message = runCatching {
                        val parsed = json.parseToJsonElement(text) as? JsonObject
                        parsed?.strOrNull("error", "message")
                    }.getOrNull() ?: "HTTP ${response.code}"
                    throw ApiException(response.code, message)
                }
                if (response.code == 204 || text.isBlank()) return@withContext null
                runCatching { json.parseToJsonElement(text) }.getOrElse {
                    throw ApiException(response.code, "Некорректный ответ сервера")
                }
            }
        } catch (err: IOException) {
            throw ApiException(0, "Нет соединения с сервером")
        }
    }

    private suspend fun obj(method: String, path: String, query: List<Pair<String, String?>> = emptyList(), body: JsonElement? = null): JsonObject? =
        request(method, path, query, body) as? JsonObject

    private suspend fun get(path: String, query: List<Pair<String, String?>> = emptyList()): JsonObject? = obj("GET", path, query)

    private suspend fun post(path: String, body: JsonElement? = null): JsonObject? = obj("POST", path, body = body)

    suspend fun settings(): SiteSettings {
        val root = get("api/settings") ?: return SiteSettings()
        return parseSettings(root)
    }

    suspend fun channels(): List<Channel> =
        get("api/channels")?.objects("items")?.map(::parseChannel).orEmpty()

    suspend fun nowPlaying(channel: String): NowPlaying {
        val root = get("api/now-playing", listOf("channel" to channel))
            ?: throw ApiException(0, "Пустой ответ now-playing")
        return parseNowPlaying(root, channel)
    }

    suspend fun streamUrl(channel: String): String? =
        get("api/stream-url", listOf("channel" to channel))?.strOrNull("url")?.let(::absoluteUrl)

    suspend fun history(channel: String, date: String? = null, hour: Int? = null, limit: Int? = null): List<HistoryItem> =
        get(
            "api/history",
            listOf(
                "channel" to channel,
                "date" to date,
                "hour" to hour?.toString(),
                "limit" to limit?.toString(),
            ),
        )?.objects("items")?.map(::parseHistoryItem).orEmpty()

    suspend fun historyHours(channel: String, date: String): List<HourCount> =
        get("api/history/hours", listOf("channel" to channel, "date" to date))
            ?.objects("items")?.map(::parseHourCount).orEmpty()

    suspend fun searchTracks(query: String): List<TrackItem> =
        get("api/tracks/search", listOf("q" to query))?.objects("items")?.map(::parseTrack).orEmpty()

    suspend fun chart(channel: String): ChartData {
        val root = get("api/chart", listOf("channel" to channel))
        return ChartData(
            updatedAt = root?.strOrNull("updated_at", "updatedAt", "chart_updated_at"),
            items = root?.objects("items")?.map(::parseChartItem).orEmpty(),
        )
    }

    suspend fun newSlots(channel: String): List<NewSlotItem> =
        get("api/new", listOf("channel" to channel))?.objects("items")?.map(::parseNewSlot).orEmpty()

    suspend fun podcasts(): List<Podcast> =
        get("api/podcasts")?.objects("items")?.map(::parsePodcast).orEmpty()

    suspend fun trackDetails(id: Int): TrackDetails? {
        val root = get("api/track/$id") ?: return null
        val track = root.obj("track")?.let(::parseTrack) ?: return null
        return TrackDetails(
            track = track,
            links = root.objects("links").map(::parseExternalLink),
            comments = root.objects("comments").map(::parseComment),
        )
    }

    suspend fun trackById(id: Int): TrackItem? =
        get("api/tracks/$id")?.let(::parseTrack)

    suspend fun trackByTitle(title: String, artist: String): TrackItem? =
        get("api/tracks/lookup/by-title", listOf("title" to title, "artist" to artist))?.let(::parseTrack)

    suspend fun sendAuthCode(email: String, website: String = ""): SendCodeResult {
        val root = post("api/auth/send-code", buildJsonObject {
            put("email", email)
            put("website", website)
        })
        return SendCodeResult(root?.int("cooldown", default = 60) ?: 60, root?.bool("isNew") ?: false)
    }

    suspend fun verifyAuthCode(email: String, code: String, username: String?, gender: String?): AuthResult {
        val root = post("api/auth/verify-code", buildJsonObject {
            put("email", email)
            put("code", code)
            if (!username.isNullOrBlank()) put("username", username)
            if (!gender.isNullOrBlank()) put("gender", gender)
        }) ?: throw ApiException(0, "Пустой ответ сервера")
        val user = root.obj("user")?.let(::parseUser) ?: throw ApiException(0, "Не удалось прочитать профиль")
        return AuthResult(user, root.bool("isNew"))
    }

    suspend fun register(email: String, password: String, username: String?, gender: String?, website: String = ""): AuthResult {
        val root = post("api/auth/register", buildJsonObject {
            put("email", email)
            put("password", password)
            if (!username.isNullOrBlank()) put("username", username)
            if (!gender.isNullOrBlank()) put("gender", gender)
            put("website", website)
        }) ?: throw ApiException(0, "Пустой ответ сервера")
        val user = root.obj("user")?.let(::parseUser) ?: throw ApiException(0, "Не удалось прочитать профиль")
        return AuthResult(user)
    }

    suspend fun login(email: String, password: String): AuthResult {
        val root = post("api/auth/login", buildJsonObject {
            put("email", email)
            put("password", password)
        }) ?: throw ApiException(0, "Пустой ответ сервера")
        val user = root.obj("user")?.let(::parseUser) ?: throw ApiException(0, "Не удалось прочитать профиль")
        return AuthResult(user)
    }

    suspend fun logout() {
        post("api/auth/logout")
        cookieJar.clear()
    }

    suspend fun me(): User? {
        val root = try {
            get("api/auth/me")
        } catch (err: ApiException) {
            if (err.status == 401) return null
            throw err
        } ?: return null
        return root.obj("user")?.let(::parseUser) ?: root.takeIf { it.strOrNull("id") != null }?.let(::parseUser)
    }

    suspend fun vkConfig(): VkConfig = VkConfig(get("api/auth/vk/config")?.bool("enabled") ?: false)

    suspend fun profile(): ProfileData? {
        val root = get("api/me") ?: return null
        val user = root.obj("user")?.let(::parseUser) ?: return null
        val statsObj = root.obj("stats")
        val stats = ProfileStats(
            favorites = statsObj?.int("favorites") ?: 0,
            comments = statsObj?.int("comments") ?: 0,
            tests = statsObj?.int("tests") ?: 0,
        )
        return ProfileData(
            user = user,
            stats = stats,
            tests = root.objects("tests").map(::parseTestSessionSummary),
        )
    }

    suspend fun updateProfile(username: String?, bio: String?) {
        obj("PATCH", "api/me", body = buildJsonObject {
            put("username", username?.takeIf { it.isNotBlank() })
            put("bio", bio?.takeIf { it.isNotBlank() })
        })
    }

    suspend fun changePassword(current: String, next: String) {
        post("api/me/change-password", buildJsonObject {
            put("current", current)
            put("next", next)
        })
    }

    suspend fun sendProfileVerificationCode(): Pair<Int, String> {
        val root = post("api/me/send-verification-code")
        return (root?.int("cooldown", default = 60) ?: 60) to (root?.str("email") ?: "")
    }

    suspend fun verifyProfileEmail(code: String) {
        post("api/me/verify-email", buildJsonObject { put("code", code) })
    }

    suspend fun uploadAvatar(uri: Uri): String? = withContext(Dispatchers.IO) {
        val resolver = appContext.contentResolver
        val bytes = resolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw ApiException(0, "Не удалось прочитать файл")
        val mime = resolver.getType(uri) ?: "image/jpeg"
        val extension = when {
            mime.contains("png") -> "png"
            mime.contains("webp") -> "webp"
            else -> "jpg"
        }
        val part = MultipartBody.Part.createFormData(
            "file",
            "avatar.$extension",
            bytes.toRequestBody(mime.toMediaTypeOrNull()),
        )
        val body = MultipartBody.Builder().setType(MultipartBody.FORM).addPart(part).build()
        val request = Request.Builder()
            .url(url("api/me/avatar"))
            .header("Accept", "application/json")
            .header("User-Agent", "RadioMedvedAndroid/0.2.0")
            .post(body)
            .build()
        try {
            client.newCall(request).execute().use { response ->
                val text = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    val message = runCatching {
                        (json.parseToJsonElement(text) as? JsonObject)?.strOrNull("error", "message")
                    }.getOrNull() ?: "HTTP ${response.code}"
                    throw ApiException(response.code, message)
                }
                val root = json.parseToJsonElement(text) as? JsonObject
                absoluteUrl(root?.strOrNull("avatar_url"))
            }
        } catch (err: IOException) {
            throw ApiException(0, "Нет соединения с сервером")
        }
    }

    suspend fun deleteAvatar() {
        obj("DELETE", "api/me/avatar")
    }

    suspend fun meState(): MeState {
        val root = get("api/me/state") ?: return MeState(emptySet(), emptySet(), null)
        fun intSet(key: String): Set<Int> = (root[key] as? JsonArray)?.mapNotNull {
            it.asStringOrNull()?.toIntOrNull()
        }?.toSet() ?: emptySet()
        val volume = root.strOrNull("volume")?.toFloatOrNull()?.coerceIn(0f, 1f)
        return MeState(favorites = intSet("favorites"), likes = intSet("likes"), volume = volume)
    }

    suspend fun toggleFavorite(trackId: Int): Boolean {
        val root = post("api/me/favorites/$trackId")
        return root?.bool("favorited") ?: false
    }

    suspend fun saveVolume(value: Float) {
        obj("PUT", "api/me/volume", body = buildJsonObject { put("value", value.toDouble()) })
    }

    suspend fun favorites(): List<TrackItem> =
        get("api/me/favorites")?.objects("items")?.map(::parseTrack).orEmpty()

    suspend fun myComments(): List<MyComment> =
        get("api/me/comments")?.objects("items")?.map(::parseMyComment).orEmpty()

    suspend fun testEligibility(): TestEligibility {
        val root = get("api/test/eligibility")
        return TestEligibility(
            allowed = root?.bool("allowed", default = true) ?: true,
            waitSec = root?.int("waitSec") ?: 0,
            cooldownHours = root?.int("cooldownHours") ?: 0,
            pendingSessionId = root?.strOrNull("pendingSessionId"),
        )
    }

    suspend fun testStart(limit: Int): TestSession {
        val root = post("api/test/start", buildJsonObject { put("limit", limit) })
            ?: throw ApiException(0, "Пустой ответ теста")
        val tracks = root.objects("tracks").map { item ->
            TestTrack(
                id = item.int("id"),
                title = item.str("title"),
                artist = item.str("artist"),
                coverUrl = absoluteUrl(item.strOrNull("cover", "cover_url")),
                clipUrl = absoluteUrl(item.strOrNull("clipUrl", "clip_url")),
            )
        }
        val answeredArray = root["answered"] as? JsonArray
        return TestSession(
            sessionId = root.str("sessionId", "session_id"),
            tracks = tracks,
            answered = answeredArray?.size ?: root.int("answered"),
        )
    }

    suspend fun testAnswer(sessionId: String, trackId: Int, score: Int, verdict: String) {
        post(
            "api/test/answer",
            buildJsonObject {
                put("sessionId", sessionId)
                put("trackId", trackId)
                put("score", score)
                put("verdict", verdict)
            },
        )
    }

    suspend fun testFinish(sessionId: String) {
        post("api/test/finish", buildJsonObject { put("sessionId", sessionId) })
    }

    suspend fun testHistory(): List<TestHistoryItem> =
        get("api/test/history")?.objects("items")?.map(::parseTestHistoryItem).orEmpty()

    suspend fun postComment(trackId: Int, body: String): CommentPostResult {
        val root = post("api/track/$trackId/comments", buildJsonObject { put("body", body) })
        return CommentPostResult(
            comment = root?.obj("comment")?.let(::parseComment),
            autoHidden = root?.bool("autoHidden") ?: false,
        )
    }

    suspend fun likeComment(trackId: Int, commentId: Int): CommentLikeResult {
        val root = post("api/track/$trackId/comments/$commentId/like")
        return CommentLikeResult(
            likesCount = root?.int("likes_count") ?: 0,
            liked = root?.bool("liked", "is_liked") ?: false,
        )
    }

    suspend fun deleteComment(trackId: Int, commentId: Int) {
        obj("DELETE", "api/track/$trackId/comments/$commentId")
    }

    suspend fun fetchBytes(rawUrl: String): ByteArray? = withContext(Dispatchers.IO) {
        runCatching {
            val request = Request.Builder()
                .url(rawUrl)
                .header("User-Agent", "RadioMedvedAndroid/0.2.0")
                .build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) return@use null
                response.body?.bytes()
            }
        }.getOrNull()
    }

    suspend fun meStateRaw(): JsonObject? = get("api/me/state")

    suspend fun rawPost(path: String): JsonObject? = post(path)

    fun isUnauthorized(err: Throwable): Boolean = err is ApiException && err.status == 401
}
