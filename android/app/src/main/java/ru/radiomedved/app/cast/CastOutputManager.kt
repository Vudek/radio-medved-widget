package ru.radiomedved.app.cast

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadOptions
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.SessionManager
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.media.RemoteMediaClient
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.images.WebImage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Google Cast output manager (default media receiver CC1AD845).
 *
 * CastContext initialization is lazy/graceful: missing Google Play Services or SDK
 * initialization failures move [CastUiState.availability] to UNAVAILABLE/ERROR
 * with a user-readable explanation and never crash the app.
 */
class CastOutputManager(context: Context) : CastOutput {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())

    private val _state = MutableStateFlow(CastUiState())
    override val state: StateFlow<CastUiState> = _state.asStateFlow()

    private val _devices = MutableStateFlow<List<CastDeviceInfo>>(emptyList())
    override val devices: StateFlow<List<CastDeviceInfo>> = _devices.asStateFlow()

    private val _connectedDevice = MutableStateFlow<CastDeviceInfo?>(null)
    override val connectedDevice: StateFlow<CastDeviceInfo?> = _connectedDevice.asStateFlow()

    private var castContext: CastContext? = null
    private var sessionManager: SessionManager? = null
    private var mediaRouter: MediaRouter? = null
    private var routeSelector: MediaRouteSelector? = null
    private var initializationFailed = false
    private var requestedVolume: Float = 1f
    private var volumeConfigured = false

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else mainHandler.post(block)
    }

    private fun updateCastState(transform: (CastUiState) -> CastUiState) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { updateCastState(transform) }
            return
        }
        val current = _state.value
        val next = transform(current)
        if (next == current) return
        _state.value = next
        _devices.value = next.devices
        _connectedDevice.value = next.connectedDevice
    }

    override fun start() {
        onMain { ensureInitialized() }
    }

    override fun refresh() {
        onMain {
            if (!ensureInitialized()) return@onMain
            updateCastState { it.copy(error = null) }
            refreshRoutesInternal()
        }
    }

    private fun ensureInitialized(): Boolean {
        if (castContext != null) return true
        if (initializationFailed) return false
        val playServicesStatus = runCatching {
            GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(appContext)
        }.getOrDefault(ConnectionResult.SERVICE_MISSING)
        if (playServicesStatus != ConnectionResult.SUCCESS) {
            initializationFailed = true
            updateCastState {
                it.copy(
                    availability = CastAvailability.UNAVAILABLE,
                    error = "Сервисы Google Play недоступны — трансляция на Chromecast не поддерживается на этом устройстве.",
                )
            }
            return false
        }
        val context = runCatching { CastContext.getSharedInstance(appContext) }.getOrNull()
        if (context == null) {
            initializationFailed = true
            updateCastState {
                it.copy(
                    availability = CastAvailability.ERROR,
                    error = "Не удалось инициализировать Chromecast. Проверьте сервисы Google Play.",
                )
            }
            return false
        }
        val manager = runCatching { context.sessionManager }.getOrNull()
        val router = runCatching { MediaRouter.getInstance(appContext) }.getOrNull()
        val selector = runCatching {
            MediaRouteSelector.Builder()
                .addControlCategory(CastMediaControlIntent.categoryForCast(CAST_RECEIVER_APP_ID))
                .build()
        }.getOrNull()
        if (manager == null || router == null || selector == null) {
            initializationFailed = true
            updateCastState {
                it.copy(
                    availability = CastAvailability.ERROR,
                    error = "Не удалось инициализировать Chromecast. Проверьте сервисы Google Play.",
                )
            }
            return false
        }
        castContext = context
        sessionManager = manager
        mediaRouter = router
        routeSelector = selector
        runCatching { manager.addSessionManagerListener(sessionListener, CastSession::class.java) }
        runCatching {
            router.addCallback(selector, routerCallback, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY)
        }
        val current = runCatching { manager.currentCastSession }.getOrNull()
        val connected = if (current != null && runCatching { current.isConnected }.getOrDefault(false)) {
            castDeviceInfo(current)
        } else {
            null
        }
        updateCastState {
            it.copy(
                availability = CastAvailability.READY,
                connectedDevice = connected,
                connectingDeviceId = null,
                error = null,
            )
        }
        refreshRoutesInternal()
        return true
    }

    private fun refreshRoutesInternal() {
        val router = mediaRouter ?: return
        val selector = routeSelector ?: return
        val routes = runCatching { router.routes }.getOrNull().orEmpty()
        val discovered = routes.mapNotNull { route ->
            runCatching {
                if (route.isDefault || !route.matchesSelector(selector)) return@runCatching null
                val name = runCatching { route.name }.getOrNull()?.trim()
                    ?.takeIf { it.isNotEmpty() } ?: "Chromecast"
                val description = CastPolicy.deviceDescription(
                    runCatching { route.description }.getOrNull(),
                )
                CastDeviceInfo(id = route.id, name = name, description = description)
            }.getOrNull()
        }.distinctBy { it.id }.sortedBy { it.name.lowercase() }
        updateCastState { it.copy(devices = discovered) }
    }

    override fun connect(deviceId: String) {
        onMain {
            if (!ensureInitialized()) return@onMain
            val router = mediaRouter ?: return@onMain
            val targetId = deviceId.trim()
            val route = runCatching {
                router.routes.firstOrNull { it.id == targetId }
            }.getOrNull()
            if (route == null) {
                updateCastState {
                    it.copy(
                        connectingDeviceId = null,
                        error = "Устройство Chromecast не найдено. Обновите список.",
                    )
                }
                return@onMain
            }
            updateCastState { it.copy(connectingDeviceId = targetId, error = null) }
            val selected = runCatching {
                router.selectRoute(route)
                true
            }.getOrElse {
                runCatching {
                    route.select()
                    true
                }.getOrDefault(false)
            }
            if (!selected) {
                updateCastState {
                    it.copy(
                        connectingDeviceId = null,
                        error = "Не удалось подключиться к Chromecast.",
                    )
                }
            }
        }
    }

    override fun disconnect() {
        onMain {
            val state = _state.value
            val manager = sessionManager
            val router = mediaRouter
            val hasSession = state.connectedDevice != null ||
                state.connectingDeviceId != null ||
                runCatching { manager?.currentCastSession != null }.getOrDefault(false)
            updateCastState { it.copy(connectedDevice = null, connectingDeviceId = null) }
            if (!hasSession) return@onMain
            runCatching { manager?.endCurrentSession(true) }
            runCatching { router?.let { it.selectRoute(it.defaultRoute) } }
            refreshRoutesInternal()
        }
    }

    override fun loadLive(
        url: String,
        title: String,
        artist: String,
        artworkUrl: String?,
        autoplay: Boolean,
    ) {
        onMain {
            withRemoteClient { client ->
                val mediaInfo = buildMediaInfo(url, title, artist, artworkUrl)
                val options = MediaLoadOptions.Builder()
                    .setAutoplay(autoplay)
                    .setPlayPosition(0L)
                    .build()
                client.load(mediaInfo, options)
                updateCastState { it.copy(error = null) }
            }
        }
    }

    override fun play() {
        onMain {
            withRemoteClient { client -> client.play() }
        }
    }

    override fun pause() {
        onMain {
            withRemoteClient { client -> client.pause() }
        }
    }

    override fun stop() {
        onMain {
            withRemoteClient { client -> client.stop() }
        }
    }

    override fun setVolume(volume: Float) {
        onMain {
            val clamped = if (volume.isFinite()) volume.coerceIn(0f, 1f) else 0f
            requestedVolume = clamped
            volumeConfigured = true
            val session = currentSession() ?: return@onMain
            val mute = clamped <= 0.001f
            runCatching { if (session.isMute != mute) session.setMute(mute) }
            runCatching { session.setVolume(clamped.toDouble()) }
        }
    }

    override fun reportError(message: String) {
        onMain {
            updateCastState { it.copy(error = message) }
        }
    }

    override fun release() {
        onMain {
            runCatching { mediaRouter?.removeCallback(routerCallback) }
            runCatching {
                sessionManager?.removeSessionManagerListener(sessionListener, CastSession::class.java)
            }
            mediaRouter = null
            sessionManager = null
            castContext = null
            routeSelector = null
        }
    }

    private fun buildMediaInfo(
        url: String,
        title: String,
        artist: String,
        artworkUrl: String?,
    ): MediaInfo {
        val metadata = MediaMetadata(MediaMetadata.MEDIA_TYPE_MUSIC_TRACK).apply {
            putString(MediaMetadata.KEY_TITLE, title)
            putString(MediaMetadata.KEY_ARTIST, artist)
            putString(MediaMetadata.KEY_SUBTITLE, "Прямой эфир")
            CastPolicy.artworkUrl(artworkUrl)?.let { safeUrl ->
                runCatching { addImage(WebImage(Uri.parse(safeUrl))) }
            }
        }
        return MediaInfo.Builder(url)
            .setStreamType(MediaInfo.STREAM_TYPE_LIVE)
            .setContentType(CastPolicy.contentType())
            .setMetadata(metadata)
            .build()
    }

    private fun currentSession(): CastSession? =
        runCatching {
            sessionManager?.currentCastSession?.takeIf { it.isConnected }
        }.getOrNull()

    private fun withRemoteClient(action: (RemoteMediaClient) -> Unit) {
        val client = runCatching { currentSession()?.remoteMediaClient }.getOrNull()
        if (client == null) {
            updateCastState { it.copy(error = "Нет активного сеанса Chromecast.") }
            return
        }
        runCatching { action(client) }.onFailure {
            updateCastState { it.copy(error = "Не удалось управлять Chromecast.") }
        }
    }

    private fun castDeviceInfo(session: CastSession): CastDeviceInfo {
        val castDevice = runCatching { session.castDevice }.getOrNull()
        val name = runCatching { castDevice?.friendlyName }.getOrNull()?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: runCatching { castDevice?.deviceId }.getOrNull()?.trim()?.takeIf { it.isNotEmpty() }
            ?: "Chromecast"
        val id = runCatching { castDevice?.deviceId }.getOrNull()?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: runCatching { session.sessionId }.getOrNull()?.trim()?.takeIf { it.isNotEmpty() }
            ?: name
        val description = runCatching { castDevice?.modelName }.getOrNull()?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: "Google Cast"
        return CastDeviceInfo(id = id, name = name, description = description)
    }

    private fun handleSessionConnected(session: CastSession) {
        val device = castDeviceInfo(session)
        updateCastState {
            it.copy(
                availability = CastAvailability.READY,
                connectedDevice = device,
                connectingDeviceId = null,
                error = null,
            )
        }
        if (volumeConfigured) {
            runCatching {
                val active = session.takeIf { it.isConnected } ?: return@runCatching
                val mute = requestedVolume <= 0.001f
                if (active.isMute != mute) active.setMute(mute)
                active.setVolume(requestedVolume.toDouble())
            }
        }
        refreshRoutesInternal()
    }

    private val sessionListener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarted(session: CastSession, sessionId: String) {
            onMain { handleSessionConnected(session) }
        }

        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) {
            onMain { handleSessionConnected(session) }
        }

        override fun onSessionEnded(session: CastSession, error: Int) {
            onMain {
                updateCastState {
                    it.copy(
                        connectedDevice = null,
                        connectingDeviceId = null,
                        error = CastPolicy.sessionEndedMessage(error) ?: it.error,
                    )
                }
                refreshRoutesInternal()
            }
        }

        override fun onSessionEnding(session: CastSession) = Unit

        override fun onSessionStartFailed(session: CastSession, error: Int) {
            onMain {
                updateCastState {
                    it.copy(
                        connectedDevice = null,
                        connectingDeviceId = null,
                        error = CastPolicy.startFailedMessage(error),
                    )
                }
            }
        }

        override fun onSessionResumeFailed(session: CastSession, error: Int) {
            onMain {
                updateCastState {
                    it.copy(
                        connectedDevice = null,
                        connectingDeviceId = null,
                        error = CastPolicy.startFailedMessage(error),
                    )
                }
            }
        }

        override fun onSessionStarting(session: CastSession) = Unit

        override fun onSessionResuming(session: CastSession, sessionId: String) = Unit

        override fun onSessionSuspended(session: CastSession, reason: Int) = Unit
    }

    private val routerCallback = object : MediaRouter.Callback() {
        override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutesInternal()
        }

        override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutesInternal()
        }

        override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutesInternal()
        }

        override fun onRouteSelected(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutesInternal()
        }

        override fun onRouteUnselected(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutesInternal()
        }
    }
}
