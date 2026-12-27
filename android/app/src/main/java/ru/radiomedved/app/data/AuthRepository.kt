package ru.radiomedved.app.data

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

class AuthRepository(context: Context, private val api: RadioApi) {
    private val prefs = context.applicationContext.getSharedPreferences("rm_auth", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val _user = MutableStateFlow<User?>(null)
    val user: StateFlow<User?> = _user.asStateFlow()

    private val _favorites = MutableStateFlow<Set<Int>>(emptySet())
    val favorites: StateFlow<Set<Int>> = _favorites.asStateFlow()

    private val _likes = MutableStateFlow<Set<Int>>(emptySet())
    val likes: StateFlow<Set<Int>> = _likes.asStateFlow()

    private val _loading = MutableStateFlow(true)
    val loading: StateFlow<Boolean> = _loading.asStateFlow()

    private val _volumeFromServer = MutableStateFlow<Float?>(null)
    val volumeFromServer: StateFlow<Float?> = _volumeFromServer.asStateFlow()

    private var saveVolumeJob: Job? = null

    init {
        refreshSession()
    }

    fun refreshSession() {
        scope.launch {
            _loading.value = true
            try {
                val currentUser = api.me()
                _user.value = currentUser
                if (currentUser != null) {
                    loadState()
                } else {
                    _favorites.value = emptySet()
                    _likes.value = emptySet()
                }
            } catch (_: Throwable) {
                _user.value = null
                _favorites.value = emptySet()
                _likes.value = emptySet()
            } finally {
                _loading.value = false
            }
        }
    }

    private suspend fun loadState() {
        val state = runCatching { api.meState() }.getOrNull() ?: return
        _favorites.value = state.favorites
        _likes.value = state.likes
        state.volume?.let { _volumeFromServer.value = it }
    }

    private suspend fun applyLoggedIn(user: User) {
        _user.value = user
        runCatching { loadState() }
    }

    suspend fun sendAuthCode(email: String, website: String = ""): SendCodeResult =
        api.sendAuthCode(email, website)

    suspend fun verifyAuthCode(email: String, code: String, username: String?, gender: String?): AuthResult {
        val result = api.verifyAuthCode(email, code, username, gender)
        applyLoggedIn(result.user)
        return result
    }

    suspend fun register(email: String, password: String, username: String?, gender: String?, website: String = ""): AuthResult {
        val result = api.register(email, password, username, gender, website)
        applyLoggedIn(result.user)
        return result
    }

    suspend fun login(email: String, password: String): AuthResult {
        val result = api.login(email, password)
        applyLoggedIn(result.user)
        return result
    }

    fun logout() {
        scope.launch {
            runCatching { api.logout() }
            _user.value = null
            _favorites.value = emptySet()
            _likes.value = emptySet()
            _volumeFromServer.value = null
        }
    }

    suspend fun refreshUser() {
        runCatching { api.me() }.getOrNull()?.let { _user.value = it }
    }

    suspend fun toggleFavorite(trackId: Int): Boolean {
        if (_user.value == null) throw ApiException(401, "Войдите, чтобы добавлять треки в избранное")
        val favorited = api.toggleFavorite(trackId)
        _favorites.value = if (favorited) _favorites.value + trackId else _favorites.value - trackId
        return favorited
    }

    fun isFavorite(trackId: Int): Boolean = trackId in _favorites.value

    fun saveVolume(value: Float) {
        if (_user.value == null) return
        saveVolumeJob?.cancel()
        saveVolumeJob = scope.launch {
            delay(600)
            runCatching { api.saveVolume(value) }
        }
    }

    fun importWebViewSession() {
        api.syncWebViewCookies()
        refreshSession()
    }

    fun persistedEmail(): String = prefs.getString("last_email", "") ?: ""

    fun rememberEmail(email: String) {
        prefs.edit().putString("last_email", email).apply()
    }
}
