package ru.radiomedved.app

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import ru.radiomedved.app.audio.EqualizerRepository
import ru.radiomedved.app.cast.CastOutput
import ru.radiomedved.app.cast.CastOutputManager
import ru.radiomedved.app.data.AuthRepository
import ru.radiomedved.app.data.RadioApi
import ru.radiomedved.app.data.SiteRepository
import ru.radiomedved.app.playback.PlaybackController
import ru.radiomedved.app.sync.LanSyncManager
import ru.radiomedved.app.update.UpdateController
import ru.radiomedved.app.update.UpdateManager

class AppContainer(context: Context) {
    private val appContext = context.applicationContext
    val api = RadioApi(context)
    val equalizer = EqualizerRepository(context)
    val playback = PlaybackController(context, api)
    val auth = AuthRepository(context, api)
    val site = SiteRepository(api)
    val cast: CastOutput = CastOutputManager(appContext)

    /** Process-wide scope so playback and LAN sync stay alive in the background. */
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    /** Lazy: no network or Play Services work until the user checks for updates. */
    val update: UpdateController by lazy { UpdateManager(appContext, appScope) }
    val lanSync = LanSyncManager(appContext, playback, equalizer, appScope)

    init {
        playback.attachCastOutput(cast)
        cast.start()
        playback.onVolumeChanged = { value -> auth.saveVolume(value) }
        appScope.launch {
            auth.volumeFromServer.filterNotNull().collect { value ->
                playback.applyServerVolume(value)
            }
        }
        lanSync.start()
    }
}
