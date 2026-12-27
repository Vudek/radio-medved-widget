package ru.radiomedved.app.data

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

class SiteRepository(private val api: RadioApi) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val _settings = MutableStateFlow(SiteSettings())
    val settings: StateFlow<SiteSettings> = _settings.asStateFlow()
    private val _channels = MutableStateFlow(Channel.fallback)
    val channels: StateFlow<List<Channel>> = _channels.asStateFlow()
    private val _error = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = _error.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        scope.launch {
            runCatching { _settings.value = api.settings() }
            runCatching {
                val loaded = api.channels()
                if (loaded.isNotEmpty()) _channels.value = loaded
            }.onFailure { _error.value = it.message }
        }
    }
}
