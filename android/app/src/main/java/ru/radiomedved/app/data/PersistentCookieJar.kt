package ru.radiomedved.app.data

import android.content.Context
import android.webkit.CookieManager
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import org.json.JSONArray
import org.json.JSONObject

/** Cookie jar persisted in SharedPreferences so the site session survives restarts. */
class PersistentCookieJar(context: Context) : CookieJar {
    private val prefs = context.getSharedPreferences("rm_cookies", Context.MODE_PRIVATE)
    private val cookies = mutableListOf<Cookie>()

    init {
        load()
    }

    @Synchronized
    override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
        cookies.forEach { upsert(it) }
        persist()
    }

    @Synchronized
    override fun loadForRequest(url: HttpUrl): List<Cookie> {
        val now = System.currentTimeMillis()
        cookies.removeAll { it.expiresAt < now }
        return cookies.filter { it.matches(url) }
    }

    /** Imports cookies after an in-app WebView VK login. */
    @Synchronized
    fun syncFromWebView(url: HttpUrl) {
        val manager = CookieManager.getInstance()
        val raw = manager.getCookie(url.toString()).orEmpty()
        if (raw.isBlank()) return
        var changed = false
        raw.split(';').forEach { part ->
            val cookie = Cookie.parse(url, part.trim()) ?: return@forEach
            upsert(cookie)
            changed = true
        }
        if (changed) persist()
    }

    @Synchronized
    fun clear() {
        cookies.clear()
        prefs.edit().remove("cookies").apply()
    }

    private fun upsert(cookie: Cookie) {
        cookies.removeAll {
            it.name == cookie.name && it.domain == cookie.domain && it.path == cookie.path
        }
        cookies.add(cookie)
    }

    private fun load() {
        val raw = prefs.getString("cookies", null) ?: return
        runCatching {
            val array = JSONArray(raw)
            for (i in 0 until array.length()) {
                val obj = array.getJSONObject(i)
                val builder = Cookie.Builder()
                    .name(obj.getString("name"))
                    .value(obj.getString("value"))
                    .path(obj.optString("path", "/"))
                    .expiresAt(obj.optLong("expiresAt", Long.MAX_VALUE))
                val domain = obj.getString("domain")
                if (obj.optBoolean("hostOnly", false)) {
                    builder.hostOnlyDomain(domain)
                } else {
                    builder.domain(domain)
                }
                if (obj.optBoolean("secure", false)) builder.secure()
                if (obj.optBoolean("httpOnly", false)) builder.httpOnly()
                cookies.add(builder.build())
            }
        }.onFailure { cookies.clear() }
    }

    private fun persist() {
        val array = JSONArray()
        cookies.forEach { cookie ->
            array.put(
                JSONObject()
                    .put("name", cookie.name)
                    .put("value", cookie.value)
                    .put("domain", cookie.domain)
                    .put("path", cookie.path)
                    .put("expiresAt", cookie.expiresAt)
                    .put("secure", cookie.secure)
                    .put("httpOnly", cookie.httpOnly)
                    .put("hostOnly", cookie.hostOnly),
            )
        }
        prefs.edit().putString("cookies", array.toString()).apply()
    }
}
