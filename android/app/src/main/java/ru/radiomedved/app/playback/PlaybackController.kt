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
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import ru.radiomedved.app.R
import ru.radiomedved.app.cast.CastOutput
import ru.radiomedved.app.cast.CastPolicy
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
    val castDeviceName: String? = null,
    val isCasting: Boolean = false,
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

    /**
     * LAN Sync v2 ownership hooks, wired by LanSyncManager.
     * `lanAudioOwnerProvider` reports whether this device is the active audio device;
     * `lanLocalLiveCommandResolver` auto-assigns self when allowed and returns whether
     * a local live command should touch ExoPlayer (false while an online remote peer owns it).
     */
    var lanAudioOwnerProvider: (() -> Boolean)? = null
    var lanLocalLiveCommandResolver: ((station: String?, playing: Boolean) -> Boolean)? = null

    /** True when PlayerUiState mirrors a LAN live session while ExoPlayer has no live stream. */
    private var mirroringLanLive = false
    private var suppressListenerUpdates = false

    /** Google Cast output attached by AppContainer; null keeps all playback local. */
    private var castOutput: CastOutput? = null
    private var castStateJob: Job? = null
    private var lastCastConnectedId: String? = null

    /** True while live radio is routed to Cast (local live ExoPlayer audio is stopped). */
    private var castingLive = false

    private data class SavedRemoteLive(val station: String, val quality: String, val playing: Boolean)
    private var savedRemoteLive: SavedRemoteLive? = null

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

    private fun normalizeStation(channelId: String?): String? = when (channelId?.trim()?.lowercase()) {
        "medved" -> "medved"
        "zoomer" -> "zoomer"
        else -> null
    }

    private fun isLanAudioOwner(): Boolean = lanAudioOwnerProvider?.invoke() ?: true

    private fun resolveLiveCommand(station: String?, playing: Boolean): Boolean =
        lanLocalLiveCommandResolver?.invoke(station, playing) ?: true

    private inline fun quietly(block: () -> Unit) {
        suppressListenerUpdates = true
        try {
            block()
        } finally {
            suppressListenerUpdates = false
        }
    }

    // --- Google Cast output (live radio only; podcasts/previews stay local) ---

    fun attachCastOutput(output: CastOutput?) {
        castStateJob?.cancel()
        castStateJob = null
        castOutput = output
        if (output == null) {
            lastCastConnectedId = null
            if (castingLive) onCastSessionDisconnected()
            return
        }
        castStateJob = scope.launch {
            output.state.collect { castState ->
                val device = castState.connectedDevice
                if (device != null) {
                    val key = "${device.id}|${device.name}"
                    if (lastCastConnectedId != key) {
                        lastCastConnectedId = key
                        onCastSessionConnected(device.name)
                    }
                } else if (lastCastConnectedId != null || castingLive) {
                    lastCastConnectedId = null
                    onCastSessionDisconnected()
                } else if (_state.value.isCasting || _state.value.castDeviceName != null) {
                    syncCastUiFields(null)
                }
            }
        }
    }

    fun connectCastDevice(deviceId: String) {
        runOnMain {
            val output = castOutput ?: return@runOnMain
            val current = _state.value
            val localOnly = current.kind == PlaybackKind.EPISODE || current.kind == PlaybackKind.PREVIEW
            if (localOnly) {
                val decision = CastPolicy.decideConnect(
                    isLocalOnly = true,
                    isLive = false,
                    isLanAudioOwner = true,
                )
                CastPolicy.connectBlockedMessage(decision)?.let { output.reportError(it) }
                return@runOnMain
            }
            if (current.kind == PlaybackKind.LIVE) {
                val channelId = normalizeStation(current.channelId)
                if (channelId != null) {
                    val wasOwner = isLanAudioOwner()
                    val allowed = resolveLiveCommand(channelId, current.isPlaying)
                    if (!allowed) {
                        val decision = CastPolicy.decideConnect(
                            isLocalOnly = false,
                            isLive = true,
                            isLanAudioOwner = false,
                        )
                        CastPolicy.connectBlockedMessage(decision)?.let { output.reportError(it) }
                        return@runOnMain
                    }
                    if (!wasOwner && isLanAudioOwner()) onLocalChange?.invoke()
                }
            }
            output.connect(deviceId)
        }
    }

    fun disconnectCastDevice() {
        runOnMain {
            castOutput?.disconnect()
        }
    }

    private fun hasCastSession(): Boolean =
        castOutput?.state?.value?.connectedDevice != null || _state.value.isCasting

    private fun syncCastUiFields(deviceName: String?) {
        val current = _state.value
        val isCasting = deviceName != null
        if (current.isCasting == isCasting && current.castDeviceName == deviceName) return
        _state.value = current.copy(isCasting = isCasting, castDeviceName = deviceName)
    }

    private fun onCastSessionConnected(deviceName: String) {
        val current = _state.value
        if (current.kind == PlaybackKind.EPISODE || current.kind == PlaybackKind.PREVIEW) {
            val decision = CastPolicy.decideConnect(
                isLocalOnly = true,
                isLive = false,
                isLanAudioOwner = true,
            )
            CastPolicy.connectBlockedMessage(decision)?.let { castOutput?.reportError(it) }
            castOutput?.disconnect()
            return
        }
        if (current.kind == PlaybackKind.LIVE) {
            val channelId = normalizeStation(current.channelId)
            if (channelId != null) {
                val channel = Channel.fallback.firstOrNull { it.id == channelId }
                if (channel != null) {
                    val wasOwner = isLanAudioOwner()
                    val allowed = resolveLiveCommand(channelId, current.isPlaying)
                    if (!allowed) {
                        val decision = CastPolicy.decideConnect(
                            isLocalOnly = false,
                            isLive = true,
                            isLanAudioOwner = false,
                        )
                        CastPolicy.connectBlockedMessage(decision)?.let { castOutput?.reportError(it) }
                        castOutput?.disconnect()
                        return
                    }
                    if (!wasOwner && isLanAudioOwner()) onLocalChange?.invoke()
                    val quality = normalizeQualityForStation(channelId, current.quality)
                    startCastingLive(channel, quality, current.isPlaying, deviceName)
                    return
                }
            }
        }
        syncCastUiFields(deviceName)
        castOutput?.setVolume(effectiveVolume(_state.value))
    }

    private fun onCastSessionDisconnected() {
        val wasCasting = castingLive
        castingLive = false
        val currentBefore = _state.value
        _state.value = currentBefore.copy(isCasting = false, castDeviceName = null)
        if (!wasCasting) return
        val channelId = normalizeStation(currentBefore.channelId)
        val plan = CastPolicy.planDisconnect(
            wasCastingLive = wasCasting,
            isLiveKind = currentBefore.kind == PlaybackKind.LIVE,
            hasStation = channelId != null,
            wasPlaying = currentBefore.isPlaying,
            isLanAudioOwner = isLanAudioOwner(),
        )
        when (plan) {
            CastPolicy.DisconnectRestore.NONE -> Unit
            CastPolicy.DisconnectRestore.LOCAL_PLAYING -> {
                val channel = channelId?.let { id -> Channel.fallback.firstOrNull { it.id == id } }
                if (channel != null) {
                    val quality = normalizeQualityForStation(channel.id, currentBefore.quality)
                    mirroringLanLive = false
                    startLocalLive(channel, quality)
                }
            }
            CastPolicy.DisconnectRestore.LOCAL_PAUSED -> {
                val channel = channelId?.let { id -> Channel.fallback.firstOrNull { it.id == id } }
                if (channel != null) {
                    val quality = normalizeQualityForStation(channel.id, currentBefore.quality)
                    mirroringLanLive = false
                    pauseLocalLive(channel, quality)
                }
            }
            CastPolicy.DisconnectRestore.MIRROR_LIVE -> {
                val channel = channelId?.let { id -> Channel.fallback.firstOrNull { it.id == id } }
                mirroringLanLive = true
                releaseLocalAudioQuietly()
                if (channel != null) {
                    val quality = normalizeQualityForStation(channel.id, currentBefore.quality)
                    updateMirroredLiveState(channel, quality, currentBefore.isPlaying)
                } else {
                    updateStoppedState()
                }
            }
            CastPolicy.DisconnectRestore.MIRROR_STOPPED -> {
                mirroringLanLive = true
                releaseLocalAudioQuietly()
                updateStoppedState()
            }
        }
    }

    private fun startCastingLive(
        channel: Channel,
        quality: String,
        playing: Boolean,
        deviceName: String?,
    ) {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        castingLive = true
        mirroringLanLive = false
        prefs.edit()
            .putString("last_channel", channel.id)
            .putString("last_quality", normalizedQuality)
            .apply()
        releaseLocalAudioQuietly()
        updateCastingLiveState(channel, normalizedQuality, playing, deviceName)
        castOutput?.setVolume(effectiveVolume(_state.value))
        val streamUrl = qualityStreamUrl(channel.id, normalizedQuality) +
            "?t=${System.currentTimeMillis()}"
        castOutput?.loadLive(
            url = streamUrl,
            title = channel.name,
            artist = "Прямой эфир",
            artworkUrl = channel.logoUrl,
            autoplay = playing,
        )
    }

    private fun updateCastingLiveState(
        channel: Channel,
        quality: String,
        playing: Boolean,
        deviceName: String?,
    ) {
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
            isBuffering = false,
            playbackState = if (playing) Player.STATE_READY else Player.STATE_IDLE,
            positionMs = 0L,
            durationMs = 0L,
            bufferedPositionMs = 0L,
            error = null,
            castDeviceName = deviceName ?: prev.castDeviceName,
            isCasting = true,
        )
    }

    private fun endCastSessionForPolicy() {
        val output = castOutput
        val managerState = output?.state?.value
        val hadCast = castingLive ||
            _state.value.isCasting ||
            managerState?.connectedDevice != null ||
            managerState?.connectingDeviceId != null
        castingLive = false
        syncCastUiFields(null)
        if (hadCast) output?.disconnect()
    }

    private fun endCastForLocalMedia() {
        endCastSessionForPolicy()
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
                        mediaController.volume = effectiveVolume(_state.value)
                        pendingAction?.let { action ->
                            pendingAction = null
                            action(mediaController)
                        }
                        updateState()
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

    /** Mirrors a live session owned by another LAN device without connecting ExoPlayer. */
    private fun updateMirroredLiveState(channel: Channel, quality: String, playing: Boolean) {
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
            isBuffering = false,
            playbackState = if (playing) Player.STATE_READY else Player.STATE_IDLE,
            positionMs = 0L,
            durationMs = 0L,
            bufferedPositionMs = 0L,
            error = null,
        )
    }

    private fun updateStoppedState() {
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

    /** Stops/clears the local audio engine without calling local-change hooks. */
    private fun releaseLocalAudioQuietly() {
        val player = controller
        if (player == null) {
            pendingAction = null
            return
        }
        quietly {
            if (player.currentMediaItem != null ||
                player.playbackState != Player.STATE_IDLE ||
                player.playWhenReady
            ) {
                runCatching { player.stop() }
                runCatching { player.clearMediaItems() }
            }
        }
    }

    private fun localLiveIsPlaying(channelId: String, quality: String): Boolean {
        if (mirroringLanLive || castingLive) return false
        val current = _state.value
        if (current.kind != PlaybackKind.LIVE || current.channelId != channelId ||
            normalizeQualityForStation(channelId, current.quality) != quality || !current.isPlaying
        ) {
            return false
        }
        val player = controller ?: return false
        val mediaId = player.currentMediaItem?.mediaId ?: return false
        return mediaId == "live:$channelId:$quality" &&
            player.playWhenReady &&
            player.playbackState != Player.STATE_IDLE &&
            player.playbackState != Player.STATE_ENDED
    }

    private fun startLocalLive(channel: Channel, quality: String) {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        mirroringLanLive = false
        prefs.edit()
            .putString("last_channel", channel.id)
            .putString("last_quality", normalizedQuality)
            .apply()
        withController { player ->
            val item = buildLiveItem(channel, normalizedQuality, timestamped = true)
            player.setMediaItem(item)
            player.prepare()
            player.play()
        }
        updateLiveStateEager(channel, normalizedQuality, playing = true)
    }

    /** Selects a paused live item without prepare()/connecting to the stream. */
    private fun pauseLocalLive(channel: Channel, quality: String) {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        mirroringLanLive = false
        prefs.edit()
            .putString("last_channel", channel.id)
            .putString("last_quality", normalizedQuality)
            .apply()
        withController { player ->
            quietly {
                val desiredId = "live:${channel.id}:$normalizedQuality"
                val existing = player.currentMediaItem
                if (existing?.mediaId == desiredId) {
                    if (player.playWhenReady || player.playbackState != Player.STATE_IDLE) {
                        player.pause()
                        player.stop()
                    }
                } else {
                    runCatching { player.pause() }
                    runCatching { player.stop() }
                    player.setMediaItem(buildLiveItem(channel, normalizedQuality, timestamped = false))
                    player.pause()
                }
            }
        }
        updateLiveStateEager(channel, normalizedQuality, playing = false)
    }

    private fun rememberCurrentRemoteMirror() {
        val current = _state.value
        if (current.kind != PlaybackKind.LIVE || isLanAudioOwner()) return
        val station = normalizeStation(current.channelId) ?: return
        savedRemoteLive = SavedRemoteLive(
            station = station,
            quality = normalizeQualityForStation(station, current.quality),
            playing = current.isPlaying,
        )
    }

    /** Quietly remembers the shared live session while a local podcast/preview plays. */
    fun rememberRemotePlayback(station: String?, quality: String, playing: Boolean) {
        runOnMain {
            val normalizedStation = normalizeStation(station)
            if (normalizedStation == null) {
                savedRemoteLive = null
                return@runOnMain
            }
            savedRemoteLive = SavedRemoteLive(
                station = normalizedStation,
                quality = normalizeQualityForStation(normalizedStation, quality),
                playing = playing,
            )
        }
    }

    private fun restoreSavedRemoteMirrorIfNeeded(): Boolean {
        val saved = savedRemoteLive ?: return false
        if (isLanAudioOwner()) return false
        val channel = Channel.fallback.firstOrNull { it.id == saved.station } ?: return false
        mirroringLanLive = true
        updateMirroredLiveState(channel, saved.quality, saved.playing)
        return true
    }

    private fun playLiveInternal(channel: Channel, quality: String, notifyLocal: Boolean) {
        val normalizedQuality = normalizeQualityForStation(channel.id, quality)
        val applyLocally = resolveLiveCommand(channel.id, playing = true)
        if (!applyLocally) {
            if (castingLive || hasCastSession()) endCastSessionForPolicy()
            mirroringLanLive = true
            releaseLocalAudioQuietly()
            prefs.edit()
                .putString("last_channel", channel.id)
                .putString("last_quality", normalizedQuality)
                .apply()
            updateMirroredLiveState(channel, normalizedQuality, playing = true)
        } else if (hasCastSession()) {
            startCastingLive(channel, normalizedQuality, playing = true, deviceName = castOutput?.state?.value?.connectedDevice?.name)
        } else {
            startLocalLive(channel, normalizedQuality)
        }
        if (notifyLocal) onLocalChange?.invoke()
    }

    fun playLive(channel: Channel, quality: String) {
        playLiveInternal(channel, quality, notifyLocal = true)
    }

    fun playEpisode(podcast: Podcast, episode: Episode) {
        val url = episode.previewUrl ?: return
        endCastForLocalMedia()
        rememberCurrentRemoteMirror()
        mirroringLanLive = false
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
        endCastForLocalMedia()
        rememberCurrentRemoteMirror()
        mirroringLanLive = false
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
        val current = _state.value
        if (current.kind == PlaybackKind.EPISODE || current.kind == PlaybackKind.PREVIEW) {
            withController { player ->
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
            onLocalChange?.invoke()
            return
        }
        if (current.kind == PlaybackKind.LIVE && current.channelId != null) {
            val channelId = normalizeStation(current.channelId) ?: "medved"
            val channel = Channel.fallback.firstOrNull { it.id == channelId } ?: Channel.fallback.first()
            val quality = normalizeQualityForStation(channelId, current.quality)
            val targetPlaying = !current.isPlaying
            val applyLocally = resolveLiveCommand(channelId, targetPlaying)
            prefs.edit()
                .putString("last_channel", channelId)
                .putString("last_quality", quality)
                .apply()
            if (!applyLocally) {
                if (castingLive || hasCastSession()) endCastSessionForPolicy()
                mirroringLanLive = true
                releaseLocalAudioQuietly()
                updateMirroredLiveState(channel, quality, targetPlaying)
            } else if (hasCastSession()) {
                val deviceName = castOutput?.state?.value?.connectedDevice?.name
                if (targetPlaying) {
                    // Resuming live radio reconnects to the live edge on Cast too.
                    startCastingLive(channel, quality, true, deviceName)
                } else {
                    castingLive = true
                    mirroringLanLive = false
                    releaseLocalAudioQuietly()
                    updateCastingLiveState(channel, quality, false, deviceName)
                    castOutput?.pause()
                }
            } else if (targetPlaying) {
                // Resuming live radio reconnects to the live edge.
                startLocalLive(channel, quality)
            } else {
                // Pausing live radio stops the stream but keeps the station/quality mirrored.
                pauseLocalLive(channel, quality)
            }
            onLocalChange?.invoke()
            return
        }
        val channelId = prefs.getString("last_channel", "medved") ?: "medved"
        val quality = prefs.getString("last_quality", "320") ?: "320"
        val channel = Channel.fallback.firstOrNull { it.id == channelId } ?: Channel.fallback.first()
        playLiveInternal(channel, quality, notifyLocal = true)
    }

    fun stop() {
        val current = _state.value
        val hadMedia = controller?.currentMediaItem != null || current.mediaId != null
        if (current.kind == PlaybackKind.EPISODE || current.kind == PlaybackKind.PREVIEW) {
            // Podcasts and previews are local-only. If a remote peer owns live
            // playback, return to its mirrored session instead of sending a stop
            // command that would interrupt the shared live stream.
            mirroringLanLive = false
            releaseLocalAudioQuietly()
            if (!restoreSavedRemoteMirrorIfNeeded()) {
                updateStoppedState()
            }
            if (hadMedia) onLocalChange?.invoke()
            return
        }
        val applyLocally = resolveLiveCommand(null, playing = false)
        if (!applyLocally) {
            // Active remote peer: mirror the stop command, never touch local ExoPlayer.
            if (castingLive || hasCastSession()) endCastSessionForPolicy()
            mirroringLanLive = true
            updateStoppedState()
            if (hadMedia || current.kind == PlaybackKind.LIVE) onLocalChange?.invoke()
            return
        }
        if (hasCastSession()) {
            castingLive = false
            castOutput?.stop()
        }
        mirroringLanLive = false
        releaseLocalAudioQuietly()
        updateStoppedState()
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
        castOutput?.setVolume(clamped)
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
            castOutput?.setVolume(restored)
            if (restored != current.volume) onVolumeChanged?.invoke(restored)
        } else {
            prefs.edit().putBoolean("muted", true).apply()
            _state.value = current.copy(muted = true)
            controller?.volume = 0f
            castOutput?.setVolume(0f)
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
            val effective = if (current.muted) 0f else clamped
            controller?.volume = effective
            castOutput?.setVolume(effective)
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
            castOutput?.setVolume(effective)
        }
    }

    /**
     * Quietly transfers live audio ownership after a local device selection:
     * - selecting self starts/reconnects a playing session, shows pause without
     *   connecting, or clears a stopped session;
     * - selecting a remote peer stops/clears local live audio while preserving
     *   the mirrored PlayerUiState.
     * Local podcast/preview playback stays local and is not interrupted.
     */
    fun applyLocalOwnershipSelection(isSelfActive: Boolean) {
        runOnMain {
            val initial = _state.value
            if (initial.kind == PlaybackKind.EPISODE || initial.kind == PlaybackKind.PREVIEW) {
                return@runOnMain
            }
            if (!isSelfActive) {
                if (castingLive || hasCastSession() || initial.isCasting) {
                    endCastSessionForPolicy()
                }
                val current = _state.value
                mirroringLanLive = true
                releaseLocalAudioQuietly()
                if (current.kind == PlaybackKind.LIVE) {
                    val channelId = normalizeStation(current.channelId)
                    if (channelId != null) {
                        val channel = Channel.fallback.firstOrNull { it.id == channelId }
                        if (channel != null) {
                            updateMirroredLiveState(channel, current.quality.orEmpty(), current.isPlaying)
                        } else {
                            updateStoppedState()
                        }
                    } else {
                        updateStoppedState()
                    }
                }
                return@runOnMain
            }
            val current = _state.value
            when (current.kind) {
                PlaybackKind.LIVE -> {
                    val channelId = normalizeStation(current.channelId)
                    if (channelId == null) {
                        mirroringLanLive = false
                        if (hasCastSession()) {
                            castingLive = false
                            castOutput?.stop()
                        }
                        releaseLocalAudioQuietly()
                        updateStoppedState()
                        return@runOnMain
                    }
                    val channel = Channel.fallback.firstOrNull { it.id == channelId } ?: return@runOnMain
                    val quality = normalizeQualityForStation(channelId, current.quality)
                    if (hasCastSession()) {
                        val deviceName = castOutput?.state?.value?.connectedDevice?.name
                        if (current.isPlaying) {
                            if (castingLive) return@runOnMain
                            startCastingLive(channel, quality, true, deviceName)
                        } else {
                            if (castingLive) return@runOnMain
                            startCastingLive(channel, quality, false, deviceName)
                        }
                        return@runOnMain
                    }
                    if (current.isPlaying) {
                        if (localLiveIsPlaying(channelId, quality)) return@runOnMain
                        startLocalLive(channel, quality)
                    } else {
                        if (!mirroringLanLive && !current.isPlaying) return@runOnMain
                        pauseLocalLive(channel, quality)
                    }
                }
                PlaybackKind.NONE -> {
                    mirroringLanLive = false
                    releaseLocalAudioQuietly()
                    updateStoppedState()
                }
                else -> Unit
            }
        }
    }

    /**
     * Quietly applies an accepted remote LAN session (no local-change hooks).
     * - activeIsSelf=false: mirror playback in UI, never keep/start local live audio;
     * - activeIsSelf=true: apply live playback to ExoPlayer (idempotently);
     * - station == null: stop and clear live media;
     * - playing == false: paused live item without prepare()/connecting;
     * - local podcast/preview ignores incoming live playback entirely.
     */
    fun applyRemoteSession(
        activeIsSelf: Boolean,
        station: String?,
        quality: String,
        playing: Boolean,
        ownershipChanged: Boolean,
    ) {
        runOnMain {
            val current = _state.value
            if (current.kind == PlaybackKind.EPISODE || current.kind == PlaybackKind.PREVIEW) {
                return@runOnMain
            }
            val normalizedStation = normalizeStation(station)
            val normalizedQuality = if (normalizedStation != null) {
                normalizeQualityForStation(normalizedStation, quality)
            } else {
                "320"
            }
            if (!activeIsSelf) {
                if (castingLive || hasCastSession() || current.isCasting) {
                    endCastSessionForPolicy()
                }
                val cur = _state.value
                val wasMirroring = mirroringLanLive
                mirroringLanLive = true
                releaseLocalAudioQuietly()
                if (normalizedStation == null) {
                    if (cur.kind != PlaybackKind.NONE || cur.mediaId != null) {
                        updateStoppedState()
                    }
                    return@runOnMain
                }
                val channel = Channel.fallback.firstOrNull { it.id == normalizedStation } ?: return@runOnMain
                prefs.edit()
                    .putString("last_channel", normalizedStation)
                    .putString("last_quality", normalizedQuality)
                    .apply()
                val sameMirror = wasMirroring &&
                    cur.kind == PlaybackKind.LIVE &&
                    cur.channelId == normalizedStation &&
                    normalizeQualityForStation(normalizedStation, cur.quality) == normalizedQuality &&
                    cur.mediaId == "live:$normalizedStation:$normalizedQuality" &&
                    cur.isPlaying == playing &&
                    cur.playWhenReady == playing
                if (!sameMirror) {
                    updateMirroredLiveState(channel, normalizedQuality, playing)
                }
                return@runOnMain
            }
            if (normalizedStation == null) {
                if (hasCastSession()) {
                    castingLive = false
                    mirroringLanLive = false
                    castOutput?.stop()
                    releaseLocalAudioQuietly()
                    updateStoppedState()
                    return@runOnMain
                }
                val sameStopped = current.kind == PlaybackKind.NONE &&
                    current.mediaId == null &&
                    controller?.currentMediaItem == null &&
                    !mirroringLanLive
                if (!ownershipChanged && sameStopped) return@runOnMain
                mirroringLanLive = false
                releaseLocalAudioQuietly()
                updateStoppedState()
                return@runOnMain
            }
            val channel = Channel.fallback.firstOrNull { it.id == normalizedStation } ?: return@runOnMain
            if (hasCastSession()) {
                val deviceName = castOutput?.state?.value?.connectedDevice?.name
                val sameCastLive = current.kind == PlaybackKind.LIVE &&
                    current.channelId == normalizedStation &&
                    normalizeQualityForStation(normalizedStation, current.quality) == normalizedQuality
                if (playing) {
                    if (!ownershipChanged && sameCastLive && current.isPlaying && castingLive) {
                        return@runOnMain
                    }
                    startCastingLive(channel, normalizedQuality, true, deviceName)
                } else {
                    if (!ownershipChanged && sameCastLive && !current.isPlaying && castingLive) {
                        return@runOnMain
                    }
                    if (sameCastLive && castingLive && current.isPlaying) {
                        updateCastingLiveState(channel, normalizedQuality, false, deviceName)
                        castOutput?.pause()
                    } else {
                        startCastingLive(channel, normalizedQuality, false, deviceName)
                    }
                }
                return@runOnMain
            }
            val sameLive = current.kind == PlaybackKind.LIVE &&
                current.channelId == normalizedStation &&
                normalizeQualityForStation(normalizedStation, current.quality) == normalizedQuality &&
                current.mediaId == "live:$normalizedStation:$normalizedQuality"
            if (playing) {
                if (!ownershipChanged && sameLive && current.isPlaying && !mirroringLanLive) {
                    return@runOnMain
                }
                startLocalLive(channel, normalizedQuality)
            } else {
                if (!ownershipChanged && sameLive && !current.isPlaying && !current.playWhenReady && !mirroringLanLive) {
                    return@runOnMain
                }
                pauseLocalLive(channel, normalizedQuality)
            }
        }
    }

    /** Backwards-compatible quiet owner playback apply (used by tests/integrations). */
    fun applyRemotePlayback(station: String?, quality: String, playing: Boolean) {
        applyRemoteSession(
            activeIsSelf = true,
            station = station,
            quality = quality,
            playing = playing,
            ownershipChanged = false,
        )
    }

    private fun updateState() {
        if (mirroringLanLive || castingLive || suppressListenerUpdates) return
        // ExoPlayer is never the source of truth for a live session owned by a peer.
        if (_state.value.kind == PlaybackKind.LIVE && !isLanAudioOwner()) return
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
            castDeviceName = current.castDeviceName,
            isCasting = current.isCasting,
        )
    }
}
