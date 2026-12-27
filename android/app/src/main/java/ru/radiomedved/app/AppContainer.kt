package ru.radiomedved.app

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import ru.radiomedved.app.audio.EqualizerRepository
import ru.radiomedved.app.data.AuthRepository
import ru.radiomedved.app.data.RadioApi
import ru.radiomedved.app.data.SiteRepository
import ru.radiomedved.app.playback.PlaybackController

class AppContainer(context: Context) {
    val api = RadioApi(context)
    val equalizer = EqualizerRepository(context)
    val playback = PlaybackController(context, api)
    val auth = AuthRepository(context, api)
    val site = SiteRepository(api)

    init {
        playback.onVolumeChanged = { value -> auth.saveVolume(value) }
        CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).launch {
            auth.volumeFromServer.filterNotNull().collect { value ->
                playback.applyServerVolume(value)
            }
        }
    }
}
