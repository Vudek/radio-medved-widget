package ru.radiomedved.app.update

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import java.io.InputStream
import java.security.MessageDigest
import java.util.Locale

/** Pure, JVM-testable helpers for the in-app GitHub release updater. */
object UpdatePolicy {
    private val CHECKSUM_LINE = Regex("""^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$""")
    private const val HEX_DIGITS = "0123456789abcdef"

    fun parseVersion(raw: String): AppVersion? = AppVersion.parse(raw)

    fun compareVersions(candidate: String, current: String): Int? {
        val a = parseVersion(candidate) ?: return null
        val b = parseVersion(current) ?: return null
        return a.compareTo(b)
    }

    /** True only when both versions parse and the candidate is strictly newer. */
    fun isNewerVersion(candidate: String, current: String): Boolean =
        (compareVersions(candidate, current) ?: 0) > 0

    fun decideRelease(release: AppRelease, currentVersion: String): ReleaseDecision {
        if (release.draft || release.prerelease) return ReleaseDecision.NOT_PUBLISHED
        val candidate = release.version ?: return ReleaseDecision.INVALID_VERSION
        val current = parseVersion(currentVersion) ?: return ReleaseDecision.INVALID_VERSION
        return if (candidate > current) ReleaseDecision.UPDATE_AVAILABLE else ReleaseDecision.UP_TO_DATE
    }

    fun parseLatestRelease(jsonText: String): AppRelease? {
        val root = runCatching { Json.parseToJsonElement(jsonText) }.getOrNull() as? JsonObject ?: return null
        val tagName = root.text("tag_name")?.trim().orEmpty()
        val htmlUrl = root.text("html_url")?.trim().orEmpty()
        if (tagName.isEmpty() || htmlUrl.isEmpty()) return null
        val assets = (root["assets"] as? JsonArray).orEmpty().mapNotNull { element ->
            val item = element as? JsonObject ?: return@mapNotNull null
            val name = item.text("name")?.trim().orEmpty()
            val url = item.text("browser_download_url")?.trim().orEmpty()
            if (name.isEmpty()) return@mapNotNull null
            ReleaseAsset(name = name, downloadUrl = url, size = item.long("size"))
        }
        return AppRelease(
            tagName = tagName,
            htmlUrl = htmlUrl,
            draft = root.flag("draft"),
            prerelease = root.flag("prerelease"),
            assets = assets,
        )
    }

    fun selectAssets(assets: List<ReleaseAsset>): ReleaseAssets? {
        val apk = assets.firstOrNull { it.name == UPDATE_APK_ASSET_NAME && isSafeDownloadUrl(it.downloadUrl) }
            ?: return null
        val checksums = assets.firstOrNull { it.name == UPDATE_CHECKSUM_ASSET_NAME && isSafeDownloadUrl(it.downloadUrl) }
            ?: return null
        return ReleaseAssets(apk = apk, checksums = checksums)
    }

    fun isSafeDownloadUrl(raw: String): Boolean {
        val value = raw.trim()
        return value.startsWith("https://", ignoreCase = true) && value.length > "https://".length
    }

    fun isValidSha256(raw: String): Boolean = raw.length == 64 && raw.all { it in HEX_DIGITS || it in "0123456789ABCDEF" }

    fun parseChecksums(text: String): Map<String, String> {
        val parsed = LinkedHashMap<String, String>()
        text.lineSequence().forEach { rawLine ->
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("#")) return@forEach
            val match = CHECKSUM_LINE.matchEntire(line) ?: return@forEach
            val hash = match.groupValues[1].lowercase(Locale.US)
            val name = match.groupValues[2].trim()
            if (name.isNotEmpty() && name !in parsed) parsed[name] = hash
        }
        return parsed
    }

    fun expectedSha256(checksumFileText: String, assetName: String): String? =
        parseChecksums(checksumFileText)[assetName]?.takeIf(::isValidSha256)

    fun sha256Hex(data: ByteArray): String = sha256Hex(data.inputStream())

    fun sha256Hex(input: InputStream): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(16 * 1024)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            if (read > 0) digest.update(buffer, 0, read)
        }
        return digest.digest().toHex()
    }

    fun verifySha256(data: ByteArray, expectedHex: String): Boolean {
        val expected = expectedHex.trim()
        if (!isValidSha256(expected)) return false
        return sha256Hex(data).equals(expected, ignoreCase = true)
    }

    fun apkFileName(release: AppRelease): String {
        val raw = release.version?.displayName ?: release.tagName.trim().removePrefix("v").removePrefix("V")
        val safe = raw.replace(Regex("[^0-9A-Za-z._-]"), "_")
            .trim('.')
            .take(64)
            .ifEmpty { "update" }
        return "radio-medved-$safe.apk"
    }

    fun availableTitle(versionName: String): String {
        val clean = versionName.trim().removePrefix("v").removePrefix("V")
        return if (clean.isEmpty()) "Доступно обновление" else "Доступно обновление v$clean"
    }

    fun currentVersionLabel(currentVersion: String): String =
        "Текущая версия: ${currentVersion.trim().ifEmpty { "—" }}"

    fun progressPercent(bytesDownloaded: Long, totalBytes: Long): Int? {
        if (totalBytes <= 0L) return null
        val clamped = bytesDownloaded.coerceIn(0L, totalBytes)
        return ((clamped.toDouble() / totalBytes.toDouble()) * 100.0).toInt().coerceIn(0, 100)
    }

    fun downloadProgressLabel(bytesDownloaded: Long, totalBytes: Long): String {
        val percent = progressPercent(bytesDownloaded, totalBytes)
        return if (percent != null) "Скачивание… $percent%" else "Скачивание…"
    }

    fun checkIdleHint(): String =
        "Проверьте, есть ли новая версия приложения. Загрузка идёт только с GitHub по вашему нажатию."

    fun updateExplanation(): String =
        "Android запросит подтверждение установки. APK проверяется по SHA-256 и подписи, после обновления приложение перезапустится."

    fun readyMessage(): String = "APK проверен. Запускаем установку…"

    fun installingMessage(): String = "Подтвердите установку в окне Android. После обновления приложение перезапустится."

    fun upToDateMessage(): String = "У вас установлена последняя версия."

    fun installedMessage(versionName: String?): String {
        val clean = versionName?.trim()?.removePrefix("v")?.removePrefix("V").orEmpty()
        return if (clean.isEmpty()) {
            "Обновление установлено. Приложение перезапустится."
        } else {
            "Обновление v$clean установлено. Приложение перезапустится."
        }
    }

    fun checkNetworkError(): String =
        "Не удалось проверить обновления: нет соединения с GitHub. Проверьте подключение к интернету и попробуйте ещё раз."

    fun checkHttpError(code: Int): String = when (code) {
        404 -> "На GitHub пока нет опубликованных релизов приложения."
        403, 429 -> "GitHub временно ограничил запросы. Попробуйте проверить обновления позже."
        else -> "Не удалось проверить обновления (HTTP $code). Попробуйте позже."
    }

    fun invalidReleaseMessage(): String =
        "GitHub вернул некорректные данные о релизе. Попробуйте позже."

    fun releaseNotPublishedMessage(): String =
        "Последний релиз ещё не опубликован. Попробуйте позже."

    fun invalidVersionTagMessage(): String =
        "Не удалось определить версию последнего релиза. Установите обновление вручную со страницы релиза."

    fun missingAssetsMessage(): String =
        "В последнем релизе нет APK или файла SHA256SUMS. Установите обновление вручную со страницы релиза."

    fun checksumDownloadError(): String =
        "Не удалось скачать файл контрольных сумм SHA256SUMS. Проверьте интернет и попробуйте ещё раз."

    fun checksumFileInvalidMessage(): String =
        "Файл SHA256SUMS повреждён или не содержит контрольную сумму APK. Установка отменена."

    fun checksumMismatchMessage(): String =
        "Контрольная сумма APK не совпадает с SHA256SUMS. Файл повреждён или подменён — установка отменена."

    fun apkDownloadError(): String =
        "Не удалось скачать APK. Проверьте интернет и попробуйте ещё раз."

    fun apkDownloadHttpError(code: Int): String =
        "Не удалось скачать APK (HTTP $code). Попробуйте позже."

    fun invalidApkMessage(): String =
        "Скачанный файл не является корректным APK Radio Medved. Установка отменена."

    fun wrongPackageMessage(): String =
        "APK относится к другому приложению — установка отменена."

    fun downgradeMessage(): String =
        "В релизе версия не новее установленной — обновление не требуется."

    fun signingMismatchMessage(): String =
        "APK подписан другим ключом и не может обновить установленное приложение. Удалите старую версию и установите APK вручную со страницы релиза."

    fun permissionMessage(): String =
        "Разрешите установку приложений из этого источника в настройках Android, затем вернитесь и повторите попытку."

    fun permissionSettingsUnavailableMessage(): String =
        "Не удалось открыть настройки разрешения установки. Разрешите установку приложений для Radio Medved в настройках Android вручную."

    fun installSessionError(): String =
        "Не удалось запустить установку обновления. Попробуйте ещё раз или установите APK вручную со страницы релиза."

    fun installConfirmationError(): String =
        "Не удалось открыть окно подтверждения установки. Попробуйте ещё раз или установите APK вручную со страницы релиза."

    fun installFailedMessage(statusCode: Int, statusDetail: String?): String = when (statusCode) {
        // PackageInstaller.STATUS_FAILURE_CONFLICT — differing signing certificate or package conflict.
        5 -> signingMismatchMessage()
        // PackageInstaller.STATUS_FAILURE_ABORTED — user cancelled the system install dialog.
        3 -> "Установка обновления отменена. При необходимости попробуйте ещё раз."
        // PackageInstaller.STATUS_FAILURE_BLOCKED — blocked by device policy / settings.
        2 -> "Система заблокировала установку обновления. Разрешите установку приложений из этого источника в настройках Android."
        else -> {
            val detail = statusDetail?.trim()?.takeIf { it.isNotEmpty() }?.take(160)
            if (detail == null) {
                "Не удалось установить обновление (код $statusCode). Попробуйте ещё раз или установите APK вручную со страницы релиза."
            } else {
                "Не удалось установить обновление (код $statusCode: $detail). Попробуйте ещё раз или установите APK вручную со страницы релиза."
            }
        }
    }

    private fun ByteArray.toHex(): String {
        val out = CharArray(size * 2)
        for (index in indices) {
            val value = this[index].toInt() and 0xFF
            out[index * 2] = HEX_DIGITS[value ushr 4]
            out[index * 2 + 1] = HEX_DIGITS[value and 0x0F]
        }
        return String(out)
    }

    private fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

    private fun JsonObject.flag(key: String): Boolean = (this[key] as? JsonPrimitive)?.booleanOrNull ?: false

    private fun JsonObject.long(key: String): Long = (this[key] as? JsonPrimitive)?.longOrNull ?: 0L
}
