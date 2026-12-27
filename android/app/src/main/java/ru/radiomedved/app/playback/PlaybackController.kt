@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package ru.radiomedved.app.playback

import android.content.ComponentName
import android.content.Context
import android.net.Uri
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
    val error: String? = null,
)

class PlaybackController(
    context: Context,
    private val api: ru.radiomedved.app.data.RadioApi,
) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("rm_player", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val _state = MutableStateFlow(PlayerUiState(volume = prefs.getFloat("volume", 1f).coerceIn(0f, 1f)))
    val state: StateFlow<PlayerUiState> = _state.asStateFlow()

    private var controller: MediaController? = null
    private var pendingAction: ((MediaController) -> Unit)? = null

    /** Called when the user changes volume in the app; null/absent means no server sync. */
    var onVolumeChanged: ((Float) -> Unit)? = null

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

    private fun connect() {
        val token = SessionToken(appContext, ComponentName(appContext, PlaybackService::class.java))
        val future = MediaController.Builder(appContext, token).buildAsync()
        future.addListener(
            {
                runCatching { future.get() }
                    .onSuccess { mediaController ->
                        controller = mediaController
                        mediaController.addListener(listener)
                        mediaController.volume = prefs.getFloat("volume", 1f).coerceIn(0f, 1f)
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

    fun playLive(channel: Channel, quality: String) {
        prefs.edit().putString("last_channel", channel.id).putString("last_quality", quality).apply()
        withController { player ->
            val mediaId = "live:${channel.id}:$quality"
            val uri = qualityStreamUrl(channel.id, quality) + "?t=${System.currentTimeMillis()}"
            val logo = channel.logoUrl?.let(Uri::parse) ?: localLogoUri(channel.id)
            val metadata = MediaMetadata.Builder()
                .setTitle(channel.name)
                .setArtist("Прямой эфир")
                .setArtworkUri(logo)
                .setMediaType(MediaMetadata.MEDIA_TYPE_RADIO_STATION)
                .setIsPlayable(true)
                .build()
            val item = MediaItem.Builder()
                .setMediaId(mediaId)
                .setUri(uri)
                .setMediaMetadata(metadata)
                .build()
            player.setMediaItem(item)
            player.prepare()
            player.play()
        }
    }

    private fun localLogoUri(channelId: String): Uri {
        val drawable = if (channelId == "zoomer") R.drawable.channel_zoomer else R.drawable.channel_medved
        return Uri.parse("android.resource://${appContext.packageName}/$drawable")
    }

    fun playEpisode(podcast: Podcast, episode: Episode) {
        val url = episode.previewUrl ?: return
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
    }

    fun playPreview(
        url: String,
        title: String,
        artist: String,
        artworkUrl: String? = null,
        mediaId: String = "preview:${System.nanoTime()}",
    ) {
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
    }

    fun playTrack(track: TrackItem) {
        val url = track.customClipUrl ?: track.previewUrl
        if (url != null) {
            playPreview(url, track.title, track.artist, track.coverUrl)
        } else {
            scope.launch {
                val full = runCatching { api.trackById(track.id) }.getOrNull() ?: return@launch
                val fallback = full.customClipUrl ?: full.previewUrl ?: return@launch
                playPreview(fallback, track.title, track.artist, track.coverUrl)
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
                playLive(channel, quality)
                return@withController
            }
            val mediaId = item.mediaId
            if (mediaId.startsWith("live:")) {
                val active = player.playWhenReady &&
                    player.playbackState != Player.STATE_IDLE &&
                    player.playbackState != Player.STATE_ENDED
                if (active) {
                    // Pausing live radio stops the stream; resuming reconnects to the live edge.
                    player.pause()
                    player.stop()
                } else {
                    val parts = mediaId.split(':')
                    val channelId = parts.getOrNull(1) ?: "medved"
                    val quality = parts.getOrNull(2) ?: "320"
                    val uri = qualityStreamUrl(channelId, quality) + "?t=${System.currentTimeMillis()}"
                    val freshItem = item.buildUpon().setUri(uri).build()
                    player.setMediaItem(freshItem)
                    player.prepare()
                    player.play()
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
    }

    fun stop() {
        withController { player ->
            player.stop()
            player.clearMediaItems()
        }
    }

    fun seekTo(positionMs: Long) {
        withController { player -> player.seekTo(positionMs.coerceAtLeast(0L)) }
    }

    fun setVolume(value: Float, syncServer: Boolean = true) {
        val clamped = value.coerceIn(0f, 1f)
        prefs.edit().putFloat("volume", clamped).apply()
        _state.value = _state.value.copy(volume = clamped)
        controller?.volume = clamped
        if (syncServer) onVolumeChanged?.invoke(clamped)
    }

    fun applyServerVolume(value: Float) {
        setVolume(value, syncServer = false)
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
            volume = player.volume,
            error = player.playerError?.message,
        )
    }
}
