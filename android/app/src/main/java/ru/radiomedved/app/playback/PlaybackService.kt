@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package ru.radiomedved.app.playback

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import ru.radiomedved.app.MainActivity
import ru.radiomedved.app.R
import ru.radiomedved.app.RadioApp
import ru.radiomedved.app.audio.EqualizerAudioProcessor
import ru.radiomedved.app.data.RadioApi
import ru.radiomedved.app.data.qualityStreamUrl

private const val MEDIA_NOTIFICATION_ID = 4107

class PlaybackService : MediaSessionService() {
    private lateinit var player: ExoPlayer
    private lateinit var metadataPlayer: MetadataPlayer
    private lateinit var session: MediaSession
    private lateinit var processor: EqualizerAudioProcessor
    private lateinit var api: RadioApi
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private var metadataJob: Job? = null
    private var retryJob: Job? = null
    private var currentLiveChannel: String? = null

    override fun onCreate() {
        super.onCreate()
        val app = application as RadioApp
        api = app.container.api
        processor = EqualizerAudioProcessor()

        serviceScope.launch {
            app.container.equalizer.state.collect { processor.updateSettings(it) }
        }

        val renderersFactory = object : DefaultRenderersFactory(this) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink {
                return DefaultAudioSink.Builder(context)
                    .setAudioProcessors(arrayOf(processor))
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .build()
            }
        }

        player = ExoPlayer.Builder(this, renderersFactory)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                    .build(),
                true,
            )
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()

        metadataPlayer = MetadataPlayer(player)

        val openAppIntent = Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        session = MediaSession.Builder(this, metadataPlayer)
            .setId("radio-medved")
            .setSessionActivity(pendingIntent)
            .build()

        val notificationProvider = DefaultMediaNotificationProvider.Builder(this)
            .setNotificationId(MEDIA_NOTIFICATION_ID)
            .setChannelName(R.string.notification_channel_name)
            .build()
        notificationProvider.setSmallIcon(R.drawable.ic_stat_radio)
        setMediaNotificationProvider(notificationProvider)

        player.addListener(object : Player.Listener {
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                retryJob?.cancel()
                metadataJob?.cancel()
                currentLiveChannel = null
                metadataPlayer.setOverrideMetadata(null)
                val mediaId = mediaItem?.mediaId.orEmpty()
                if (mediaId.startsWith("live:")) {
                    val channel = mediaId.removePrefix("live:").substringBefore(':')
                    if (channel.isNotBlank()) {
                        currentLiveChannel = channel
                        startMetadataPolling(channel)
                    }
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                val mediaId = player.currentMediaItem?.mediaId.orEmpty()
                if (mediaId.startsWith("live:") && player.playWhenReady) {
                    scheduleReconnect()
                }
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                val mediaId = player.currentMediaItem?.mediaId.orEmpty()
                if (playbackState == Player.STATE_ENDED && mediaId.startsWith("live:") && player.playWhenReady) {
                    scheduleReconnect()
                }
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                val mediaId = player.currentMediaItem?.mediaId.orEmpty()
                if (playWhenReady && player.playbackState == Player.STATE_IDLE && mediaId.startsWith("live:")) {
                    // Media button / notification "play" after live pause: reconnect fresh stream.
                    serviceScope.launch {
                        delay(50)
                        val item = player.currentMediaItem ?: return@launch
                        if (!player.playWhenReady || player.playbackState != Player.STATE_IDLE) return@launch
                        val id = item.mediaId
                        if (!id.startsWith("live:")) return@launch
                        val parts = id.split(':')
                        val channel = parts.getOrNull(1) ?: return@launch
                        val quality = parts.getOrNull(2) ?: "320"
                        val uri = qualityStreamUrl(channel, quality) + "?t=${System.currentTimeMillis()}"
                        player.setMediaItem(item.buildUpon().setUri(uri).build())
                        player.prepare()
                        player.play()
                    }
                }
            }
        })
    }

    private fun scheduleReconnect() {
        if (retryJob?.isActive == true) return
        retryJob = serviceScope.launch {
            delay(2_000)
            val mediaId = player.currentMediaItem?.mediaId.orEmpty()
            if (!mediaId.startsWith("live:") || !player.playWhenReady) return@launch
            runCatching {
                player.seekToDefaultPosition()
                player.prepare()
                player.play()
            }
        }
    }

    private fun startMetadataPolling(channelId: String) {
        metadataJob = serviceScope.launch {
            while (isActive && currentLiveChannel == channelId) {
                runCatching {
                    val now = api.nowPlaying(channelId)
                    val artwork = now.coverUrl?.let { api.fetchBytes(it) }
                    val stationName = if (channelId == "zoomer") "Zoomer Radio" else "Radio Medved"
                    val builder = MediaMetadata.Builder()
                        .setTitle(now.title)
                        .setArtist(now.artist)
                        .setAlbumTitle(stationName)
                        .setSubtitle("Прямой эфир · $stationName")
                        .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
                        .setIsPlayable(true)
                    if (now.coverUrl != null) builder.setArtworkUri(android.net.Uri.parse(now.coverUrl))
                    if (artwork != null) {
                        builder.setArtworkData(artwork, MediaMetadata.PICTURE_TYPE_FRONT_COVER)
                    }
                    metadataPlayer.setOverrideMetadata(builder.build())
                }
                delay(7_000)
            }
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!player.playWhenReady || player.playbackState == Player.STATE_IDLE) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        metadataJob?.cancel()
        retryJob?.cancel()
        serviceScope.cancel()
        session.release()
        player.release()
        super.onDestroy()
    }
}

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
private class MetadataPlayer(player: Player) : ForwardingPlayer(player) {
    @Volatile
    private var overrideMetadata: MediaMetadata? = null
    private val listeners = java.util.concurrent.CopyOnWriteArraySet<Player.Listener>()

    override fun addListener(listener: Player.Listener) {
        listeners.add(listener)
        super.addListener(listener)
    }

    override fun removeListener(listener: Player.Listener) {
        listeners.remove(listener)
        super.removeListener(listener)
    }

    override fun getMediaMetadata(): MediaMetadata =
        overrideMetadata ?: super.getMediaMetadata()

    override fun getCurrentMediaItem(): MediaItem? {
        val item = super.getCurrentMediaItem() ?: return null
        val metadata = overrideMetadata ?: return item
        return item.buildUpon().setMediaMetadata(metadata).build()
    }

    fun setOverrideMetadata(metadata: MediaMetadata?) {
        overrideMetadata = metadata
        val effective = getMediaMetadata()
        listeners.forEach { listener -> listener.onMediaMetadataChanged(effective) }
    }
}
