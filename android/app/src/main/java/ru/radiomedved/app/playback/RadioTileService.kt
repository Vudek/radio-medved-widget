package ru.radiomedved.app.playback

import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import ru.radiomedved.app.R
import ru.radiomedved.app.RadioApp

/**
 * Android Quick Settings tile: shows live playback state and toggles the
 * current station right from the notification shade / system tray.
 */
class RadioTileService : TileService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var collectJob: Job? = null

    override fun onTileAdded() {
        super.onTileAdded()
        val container = (application as? RadioApp)?.container ?: return
        updateTile(container.playback.state.value)
    }

    override fun onStartListening() {
        super.onStartListening()
        val container = (application as? RadioApp)?.container ?: return
        updateTile(container.playback.state.value)
        collectJob?.cancel()
        collectJob = scope.launch {
            container.playback.state.collect { state -> updateTile(state) }
        }
    }

    override fun onStopListening() {
        collectJob?.cancel()
        collectJob = null
        super.onStopListening()
    }

    override fun onClick() {
        super.onClick()
        val container = (application as? RadioApp)?.container ?: return
        container.playback.togglePlayPause()
        updateTile(container.playback.state.value)
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private fun updateTile(state: PlayerUiState) {
        val tile = qsTile ?: return
        val active = state.isPlaying
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = if (active) "Эфир идёт" else "Радио"
        tile.icon = Icon.createWithResource(this, R.drawable.ic_stat_radio)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                active -> state.title.ifBlank { state.artist.ifBlank { "Прямой эфир" } }
                state.mediaId != null -> "Пауза"
                else -> "Включить эфир"
            }
            tile.contentDescription = if (active) "Остановить радио" else "Включить радио"
        }
        tile.updateTile()
    }
}
