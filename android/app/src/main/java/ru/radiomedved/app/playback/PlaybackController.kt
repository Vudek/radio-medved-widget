@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package ru.radiomedved.app.playback

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import ru.radiomedved.app.R
import ru.radiomedved.app.data.Channel
import ru.radiomedved.app.data.Episode
import ru.radiomedved.app.data.Podcast
import ru.radiomedved.app.data.TrackItem
import ru.radiomedved.app.data.qualityStreamUrl

enum class PlaybackKind { NONE, LIVE, EPISODE, PREVIEW }

data class PlayerUiState(
    val connected: Boolean = false,
    val mediaId: String? = null,
    val kind: PlaybackKind = PlaybackKind.NONE,
    val channelId: String? = null,
    val quality: String? = null,
    val podcastId: String? = null,
    val episodeId: Int? = null,
    val title: String = "",
    val artist: String = "",
    val artworkUrl: String? = null,
    val isPlaying: Boolean = false,
    val playWhenReady: Boolean = false,
    val isBuffering: Boolean = false,
    val playbackState: Int = Player.STATE_IDLE,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val bufferedPositionMs: Long = 0L,
    val volume: Float = 1f,
    val muted: Boolean = false,
    val error: String? = null,
)

class PlaybackController(
    context: Context,
    private val api: ru.radiomedved.app.data.RadioApi,
) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("rm_player", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val _state = MutableStateFlow(
        PlayerUiState(
            volume = prefs.getFloat("volume", 1f).coerceIn(0f, 1f),
            muted = prefs.getBoolean("muted", false),
        ),
    )
    val state: StateFlow<PlayerUiState> = _state.asStateFlow()

    private var controller: MediaController? = null
    private var pendingAction: ((MediaController) -> Unit)? = null

    /** Called when the user changes volume in the app; null/absent means no server sync. */
    var onVolumeChanged: ((Float) -> Unit)? = null

    /** Called only for local user mutations (LAN sync dirty hook), never for remote/server updates. */
    var onLocalChange: (() -> Unit)? = null

    private val listener = object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) {
            updateState()
        }
    }

    init {
        connect()
        scope.launch {
            while (isActive) {
                val current = controller
                if (current != null && (current.playbackState == Player.STATE_BUFFERING || current.isPlaying)) {
                    updateState()
                }
                delay(500)
            }
        }
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else scope.launch { block() }
    }

    private fun effectiveVolume(state: PlayerUiState): Float =
        if (state.muted) 0f else state.volume.coerceIn(0f, 1f)

    private fun normalizeQualityForStation(channelId: String, quality: String?): String =
        if (channelId == "zoomer") "320" else if (quality == "128") "128" else "320"

    private fun connect() {
        val token = SessionToken(appContext, ComponentName(appContext, PlaybackService::class.java))
        val future = MediaController.Builder(appContext, token).buildAsync()
        future.addListener(
            {
                runCatching { future.get() }
                    .onSuccess { mediaController ->
                        controller = mediaController
                        mediaController.addListener(listener)
                        mediaController.volume = effectiveVolume(_state.value)
                        updateState()
                        pendingAction?.let { action ->
                            pendingAction = null
                            action(mediaController)
                        }
                    }
                    .onFailure { err ->
                        _state.value = _state.value.copy(
                            connected = false,
                            error = err.message ?: "Не удалось подключить плеер",
                        )
                    }
            },
            ContextCompat.getMainExecutor(appContext),
        )
    }

    private fun withController(action: (MediaController) -> Unit) {
        val current = controller
        if (current != null) action(current) else pendingAction = action
    }

    private fun localLogoUri(channelId: String): Uri {
        val drawable = if (channelId == "zoomer") R.drawable.channel_zoomer else R.drawable.channel_medved
        return Uri.parse("android.resource://${appContext.packageName}/$drawable")
    }

    private fun buildLiveItem(channel: Channel, quality: String, timestamped: Boolean): MediaItem {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        val mediaId = "live:${channel.id}:$normalizedQuality"
        val baseUri = qualityStreamUrl(channel.id, normalizedQuality)
        val uri = if (timestamped) "$baseUri?t=${System.currentTimeMillis()}" else baseUri
        val logo = channel.logoUrl?.let(Uri::parse) ?: localLogoUri(channel.id)
        val metadata = MediaMetadata.Builder()
            .setTitle(channel.name)
            .setArtist("Прямой эфир")
            .setAlbumTitle(channel.name)
            .setArtworkUri(logo)
            .setMediaType(MediaMetadata.MEDIA_TYPE_RADIO_STATION)
            .setIsPlayable(true)
            .build()
        return MediaItem.Builder()
            .setMediaId(mediaId)
            .setUri(uri)
            .setMediaMetadata(metadata)
            .setLiveConfiguration(
                MediaItem.LiveConfiguration.Builder()
                    .setTargetOffsetMs(1_500L)
                    .setMinOffsetMs(800L)
                    .setMaxOffsetMs(3_500L)
                    .setMinPlaybackSpeed(0.98f)
                    .setMaxPlaybackSpeed(1.02f)
                    .build(),
            )
            .build()
    }

    private fun updateLiveStateEager(channel: Channel, quality: String, playing: Boolean) {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        val prev = _state.value
        _state.value = prev.copy(
            mediaId = "live:${channel.id}:$normalizedQuality",
            kind = PlaybackKind.LIVE,
            channelId = channel.id,
            quality = normalizedQuality,
            podcastId = null,
            episodeId = null,
            title = channel.name,
            artist = "Прямой эфир",
            artworkUrl = channel.logoUrl ?: localLogoUri(channel.id).toString(),
            isPlaying = playing,
            playWhenReady = playing,
            isBuffering = playing,
            playbackState = if (playing) Player.STATE_BUFFERING else Player.STATE_IDLE,
            positionMs = 0L,
            durationMs = 0L,
            bufferedPositionMs = 0L,
            error = null,
        )
    }

    private fun playLiveInternal(channel: Channel, quality: String, notifyLocal: Boolean) {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        prefs.edit()
            .putString("last_channel", channel.id)
            .putString("last_quality", normalizedQuality)
            .apply()
        val hasController = controller != null
        withController { player ->
            val item = buildLiveItem(channel, normalizedQuality, timestamped = true)
            player.setMediaItem(item)
            player.prepare()
            player.play()
        }
        if (hasController) updateLiveStateEager(channel, normalizedQuality, playing = true)
        if (notifyLocal) onLocalChange?.invoke()
    }

    fun playLive(channel: Channel, quality: String) {
        playLiveInternal(channel, quality, notifyLocal = true)
    }

    fun playEpisode(podcast: Podcast, episode: Episode) {
        val url = episode.previewUrl ?: return
        val hasController = controller != null
        withController { player ->
            val mediaId = "episode:${podcast.id}:${episode.id}"
            val metadata = MediaMetadata.Builder()
                .setTitle("${podcast.title} · Выпуск ${episode.num}")
                .setArtist(episode.date)
                .setAlbumTitle(podcast.title)
                .setArtworkUri(podcast.imageUrl?.let(Uri::parse))
                .setMediaType(MediaMetadata.MEDIA_TYPE_PODCAST_EPISODE)
                .setIsPlayable(true)
                .build()
            val item = MediaItem.Builder()
                .setMediaId(mediaId)
                .setUri(url)
                .setMediaMetadata(metadata)
                .build()
            player.setMediaItem(item)
            player.prepare()
            player.play()
        }
        if (hasController) {
            val prev = _state.value
            _state.value = prev.copy(
                mediaId = "episode:${podcast.id}:${episode.id}",
                kind = PlaybackKind.EPISODE,
                channelId = null,
                quality = null,
                podcastId = podcast.id,
                episodeId = episode.id,
                title = "${podcast.title} · Выпуск ${episode.num}",
                artist = episode.date,
                artworkUrl = podcast.imageUrl,
                isPlaying = true,
                playWhenReady = true,
                isBuffering = true,
                playbackState = Player.STATE_BUFFERING,
                positionMs = 0L,
                durationMs = 0L,
                bufferedPositionMs = 0L,
                error = null,
            )
        }
        onLocalChange?.invoke()
    }

    private fun playPreviewInternal(
        url: String,
        title: String,
        artist: String,
        artworkUrl: String?,
        mediaId: String,
        notifyLocal: Boolean,
    ) {
        val hasController = controller != null
        withController { player ->
            val metadata = MediaMetadata.Builder()
                .setTitle(title)
                .setArtist(artist)
                .setArtworkUri(artworkUrl?.let(Uri::parse))
                .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
                .setIsPlayable(true)
                .build()
            val item = MediaItem.Builder()
                .setMediaId(mediaId)
                .setUri(url)
                .setMediaMetadata(metadata)
                .build()
            player.setMediaItem(item)
            player.prepare()
            player.play()
        }
        if (hasController) {
            val prev = _state.value
            _state.value = prev.copy(
                mediaId = mediaId,
                kind = PlaybackKind.PREVIEW,
                channelId = null,
                quality = null,
                podcastId = null,
                episodeId = null,
                title = title,
                artist = artist,
                artworkUrl = artworkUrl,
                isPlaying = true,
                playWhenReady = true,
                isBuffering = true,
                playbackState = Player.STATE_BUFFERING,
                positionMs = 0L,
                durationMs = 0L,
                bufferedPositionMs = 0L,
                error = null,
            )
        }
        if (notifyLocal) onLocalChange?.invoke()
    }

    fun playPreview(
        url: String,
        title: String,
        artist: String,
        artworkUrl: String? = null,
        mediaId: String = "preview:${System.nanoTime()}",
    ) {
        playPreviewInternal(url, title, artist, artworkUrl, mediaId, notifyLocal = true)
    }

    fun playTrack(track: TrackItem) {
        val url = track.customClipUrl ?: track.previewUrl
        if (url != null) {
            playPreviewInternal(url, track.title, track.artist, track.coverUrl, "preview:${System.nanoTime()}", notifyLocal = true)
        } else {
            scope.launch {
                val full = runCatching { api.trackById(track.id) }.getOrNull() ?: return@launch
                val fallback = full.customClipUrl ?: full.previewUrl ?: return@launch
                playPreviewInternal(fallback, track.title, track.artist, track.coverUrl, "preview:${System.nanoTime()}", notifyLocal = true)
            }
        }
    }

    fun togglePlayPause() {
        withController { player ->
            val item = player.currentMediaItem
            if (item == null) {
                val channelId = prefs.getString("last_channel", "medved") ?: "medved"
                val quality = prefs.getString("last_quality", "320") ?: "320"
                val channel = Channel.fallback.firstOrNull { it.id == channelId } ?: Channel.fallback.first()
                playLiveInternal(channel, quality, notifyLocal = false)
                return@withController
            }
            val mediaId = item.mediaId
            if (mediaId.startsWith("live:")) {
                val active = player.playWhenReady &&
                    player.playbackState != Player.STATE_IDLE &&
                    player.playbackState != Player.STATE_ENDED
                val parts = mediaId.split(':')
                val channelId = parts.getOrNull(1) ?: "medved"
                val quality = normalizeQualityForStation(channelId, parts.getOrNull(2))
                val channel = Channel.fallback.firstOrNull { it.id == channelId } ?: Channel.fallback.first()
                if (active) {
                    // Pausing live radio stops the stream; resuming reconnects to the live edge.
                    player.pause()
                    player.stop()
                    updateLiveStateEager(channel, quality, playing = false)
                } else {
                    val uri = qualityStreamUrl(channelId, quality) + "?t=${System.currentTimeMillis()}"
                    val freshItem = item.buildUpon().setUri(uri).build()
                    player.setMediaItem(freshItem)
                    player.prepare()
                    player.play()
                    updateLiveStateEager(channel, quality, playing = true)
                }
            } else {
                if (player.playWhenReady &&
                    player.playbackState != Player.STATE_IDLE &&
                    player.playbackState != Player.STATE_ENDED
                ) {
                    player.pause()
                } else {
                    if (player.playbackState == Player.STATE_IDLE || player.playbackState == Player.STATE_ENDED) {
                        if (player.playbackState == Player.STATE_ENDED) player.seekToDefaultPosition()
                        player.prepare()
                    }
                    player.play()
                }
            }
        }
        onLocalChange?.invoke()
    }

    fun stop() {
        val hadMedia = controller?.currentMediaItem != null || _state.value.mediaId != null
        val hasController = controller != null
        withController { player ->
            player.stop()
            player.clearMediaItems()
        }
        if (hasController) {
            val prev = _state.value
            _state.value = prev.copy(
                mediaId = null,
                kind = PlaybackKind.NONE,
                channelId = null,
                quality = null,
                podcastId = null,
                episodeId = null,
                title = "",
                artist = "",
                artworkUrl = null,
                isPlaying = false,
                playWhenReady = false,
                isBuffering = false,
                playbackState = Player.STATE_IDLE,
                positionMs = 0L,
                durationMs = 0L,
                bufferedPositionMs = 0L,
                error = null,
            )
        }
        if (hadMedia) onLocalChange?.invoke()
    }

    fun seekTo(positionMs: Long) {
        withController { player -> player.seekTo(positionMs.coerceAtLeast(0L)) }
    }

    /** Local user volume change: updates slider value, unmutes, persists and notifies hooks. */
    fun setVolume(value: Float, syncServer: Boolean = true) {
        val clamped = value.coerceIn(0f, 1f)
        val current = _state.value
        val changed = current.volume != clamped || current.muted
        if (!changed) return
        prefs.edit()
            .putFloat("volume", clamped)
            .putBoolean("muted", false)
            .apply()
        _state.value = current.copy(volume = clamped, muted = false)
        controller?.volume = clamped
        if (syncServer) onVolumeChanged?.invoke(clamped)
        onLocalChange?.invoke()
    }

    /**
     * Local mute toggle: mutes without losing the slider value; unmuting restores
     * the previous volume (or 80% when the slider itself was at zero).
     */
    fun toggleMute() {
        val current = _state.value
        val silent = current.muted || current.volume <= 0.01f
        if (silent) {
            val restored = if (current.volume <= 0.01f) 0.8f else current.volume
            prefs.edit()
                .putFloat("volume", restored)
                .putBoolean("muted", false)
                .apply()
            _state.value = current.copy(volume = restored, muted = false)
            controller?.volume = restored
            if (restored != current.volume) onVolumeChanged?.invoke(restored)
        } else {
            prefs.edit().putBoolean("muted", true).apply()
            _state.value = current.copy(muted = true)
            controller?.volume = 0f
        }
        onLocalChange?.invoke()
    }

    /** Account/server volume sync: quiet update, never triggers LAN/server hooks. */
    fun applyServerVolume(value: Float) {
        runOnMain {
            val clamped = value.coerceIn(0f, 1f)
            val current = _state.value
            if (current.volume == clamped) return@runOnMain
            prefs.edit().putFloat("volume", clamped).apply()
            _state.value = current.copy(volume = clamped)
            controller?.volume = if (current.muted) 0f else clamped
        }
    }

    /**
     * Applies a remote LAN volume/mute update without invoking local hooks.
     * Idempotent: applying identical values does not touch prefs/UI.
     */
    fun applyRemoteVolume(volume: Float, muted: Boolean) {
        runOnMain {
            val clamped = volume.coerceIn(0f, 1f)
            val current = _state.value
            if (current.volume != clamped || current.muted != muted) {
                prefs.edit()
                    .putFloat("volume", clamped)
                    .putBoolean("muted", muted)
                    .apply()
                _state.value = current.copy(volume = clamped, muted = muted)
            }
            val effective = if (muted) 0f else clamped
            if (controller?.volume != effective) controller?.volume = effective
        }
    }

    /**
     * Applies remote live playback without invoking local hooks.
     * - station == null: stop and clear live media
     * - playing == false: select paused live item without prepare()/connecting
     * - playing == true: start/reconnect with a fresh URL; quality/station changes restart
     * - skipped entirely when the local player is playing a podcast/preview
     */
    fun applyRemotePlayback(station: String?, quality: String, playing: Boolean) {
        runOnMain {
            val current = _state.value
            if (current.kind == PlaybackKind.EPISODE || current.kind == PlaybackKind.PREVIEW) {
                return@runOnMain
            }
            val normalizedStation = when (station?.trim()?.lowercase()) {
                "medved" -> "medved"
                "zoomer" -> "zoomer"
                else -> null
            }
            if (normalizedStation == null) {
                if (current.kind == PlaybackKind.NONE && current.mediaId == null && controller?.currentMediaItem == null) {
                    return@runOnMain
                }
                withController { player ->
                    if (player.currentMediaItem != null ||
                        player.playbackState != Player.STATE_IDLE ||
                        player.playWhenReady
                    ) {
                        player.stop()
                        player.clearMediaItems()
                    }
                }
                _state.value = current.copy(
                    mediaId = null,
                    kind = PlaybackKind.NONE,
                    channelId = null,
                    quality = null,
                    podcastId = null,
                    episodeId = null,
                    title = "",
                    artist = "",
                    artworkUrl = null,
                    isPlaying = false,
                    playWhenReady = false,
                    isBuffering = false,
                    playbackState = Player.STATE_IDLE,
                    positionMs = 0L,
                    durationMs = 0L,
                    bufferedPositionMs = 0L,
                    error = null,
                )
                return@runOnMain
            }
            val normalizedQuality = normalizeQualityForStation(normalizedStation, quality)
            val channel = Channel.fallback.firstOrNull { it.id == normalizedStation } ?: return@runOnMain
            val sameLive = current.kind == PlaybackKind.LIVE &&
                current.channelId == normalizedStation &&
                normalizeQualityForStation(normalizedStation, current.quality) == normalizedQuality &&
                current.mediaId == "live:$normalizedStation:$normalizedQuality"
            if (!playing) {
                if (sameLive && !current.isPlaying && !current.playWhenReady) return@runOnMain
                withController { player ->
                    val existingItem = player.currentMediaItem
                    if (sameLive && existingItem?.mediaId == "live:$normalizedStation:$normalizedQuality") {
                        if (player.playWhenReady || player.playbackState != Player.STATE_IDLE) {
                            player.pause()
                            player.stop()
                        }
                    } else {
                        player.pause()
                        player.stop()
                        player.setMediaItem(buildLiveItem(channel, normalizedQuality, timestamped = false))
                        player.pause()
                    }
                }
                prefs.edit()
                    .putString("last_channel", normalizedStation)
                    .putString("last_quality", normalizedQuality)
                    .apply()
                updateLiveStateEager(channel, normalizedQuality, playing = false)
            } else {
                if (sameLive && current.isPlaying) return@runOnMain
                withController { player ->
                    val item = buildLiveItem(channel, normalizedQuality, timestamped = true)
                    player.setMediaItem(item)
                    player.prepare()
                    player.play()
                }
                prefs.edit()
                    .putString("last_channel", normalizedStation)
                    .putString("last_quality", normalizedQuality)
                    .apply()
                updateLiveStateEager(channel, normalizedQuality, playing = true)
            }
        }
    }

    private fun updateState() {
        val player = controller ?: return
        val item = player.currentMediaItem
        val mediaId = item?.mediaId
        val metadata = player.mediaMetadata
        var kind = PlaybackKind.NONE
        var channelId: String? = null
        var quality: String? = null
        var podcastId: String? = null
        var episodeId: Int? = null
        when {
            mediaId == null -> Unit
            mediaId.startsWith("live:") -> {
                kind = PlaybackKind.LIVE
                val parts = mediaId.split(':')
                channelId = parts.getOrNull(1)
                quality = parts.getOrNull(2)
            }
            mediaId.startsWith("episode:") -> {
                kind = PlaybackKind.EPISODE
                val parts = mediaId.split(':')
                podcastId = parts.getOrNull(1)
                episodeId = parts.getOrNull(2)?.toIntOrNull()
            }
            mediaId.startsWith("preview:") -> kind = PlaybackKind.PREVIEW
        }
        val active = player.playWhenReady &&
            player.playbackState != Player.STATE_IDLE &&
            player.playbackState != Player.STATE_ENDED
        val duration = player.duration
        val position = runCatching { player.currentPosition }.getOrDefault(0L)
        val buffered = runCatching { player.bufferedPosition }.getOrDefault(0L)
        val current = _state.value
        _state.value = PlayerUiState(
            connected = true,
            mediaId = mediaId,
            kind = kind,
            channelId = channelId,
            quality = quality,
            podcastId = podcastId,
            episodeId = episodeId,
            title = metadata.title?.toString().orEmpty(),
            artist = metadata.artist?.toString().orEmpty(),
            artworkUrl = metadata.artworkUri?.toString(),
            isPlaying = active,
            playWhenReady = player.playWhenReady,
            isBuffering = player.playbackState == Player.STATE_BUFFERING && player.playWhenReady,
            playbackState = player.playbackState,
            positionMs = if (position == C.TIME_UNSET) 0L else position,
            durationMs = if (duration == C.TIME_UNSET || duration < 0) 0L else duration,
            bufferedPositionMs = if (buffered == C.TIME_UNSET) 0L else buffered,
            // Keep the slider value separate from the effective (muted) player volume.
            volume = current.volume.coerceIn(0f, 1f),
            muted = current.muted,
            error = player.playerError?.message,
        )
    }
}
