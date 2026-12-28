package ru.radiomedved.app.update

import kotlinx.coroutines.flow.StateFlow

const val UPDATE_LATEST_RELEASE_API = "https://api.github.com/repos/Vudek/radio-medved-widget/releases/latest"
const val UPDATE_RELEASE_PAGE_URL = "https://github.com/Vudek/radio-medved-widget/releases"
const val UPDATE_APK_ASSET_NAME = "radio-medved-android.apk"
const val UPDATE_CHECKSUM_ASSET_NAME = "SHA256SUMS"
const val UPDATE_PACKAGE_NAME = "ru.radiomedved.app"

enum class UpdatePhase {
    IDLE,
    CHECKING,
    AVAILABLE,
    DOWNLOADING,
    READY_TO_INSTALL,
    INSTALLING,
    INSTALLED,
    UP_TO_DATE,
    ERROR,
}

enum class ReleaseDecision {
    UPDATE_AVAILABLE,
    UP_TO_DATE,
    NOT_PUBLISHED,
    INVALID_VERSION,
}

/** Semantic-style version: numeric components plus optional pre-release suffix. */
data class AppVersion(
    val major: Int,
    val minor: Int,
    val patch: Int = 0,
    val build: Int = 0,
    val suffix: String? = null,
) : Comparable<AppVersion> {
    override fun compareTo(other: AppVersion): Int {
        val core = compareValuesBy(this, other, { it.major }, { it.minor }, { it.patch }, { it.build })
        if (core != 0) return core
        return comparePrerelease(suffix, other.suffix)
    }

    val displayName: String
        get() = buildString {
            append(major).append('.').append(minor).append('.').append(patch)
            if (build != 0) append('.').append(build)
            if (!suffix.isNullOrEmpty()) append('-').append(suffix)
        }

    companion object {
        private val VERSION_REGEX = Regex(
            """^[vV]?(\d{1,9})(?:\.(\d{1,9}))?(?:\.(\d{1,9}))?(?:\.(\d{1,9}))?(?:-([0-9A-Za-z][0-9A-Za-z.-]*))?(?:\+[0-9A-Za-z][0-9A-Za-z.-]*)?$""",
        )

        fun parse(raw: String): AppVersion? {
            val match = VERSION_REGEX.matchEntire(raw.trim()) ?: return null
            val groups = match.groupValues
            val major = groups[1].toIntOrNull() ?: return null
            val minor = groups[2].takeIf { it.isNotEmpty() }?.toIntOrNull() ?: 0
            val patch = groups[3].takeIf { it.isNotEmpty() }?.toIntOrNull() ?: 0
            val build = groups[4].takeIf { it.isNotEmpty() }?.toIntOrNull() ?: 0
            val suffix = groups[5].takeIf { it.isNotEmpty() }
            return AppVersion(major = major, minor = minor, patch = patch, build = build, suffix = suffix)
        }

        private fun comparePrerelease(first: String?, second: String?): Int {
            val a = first?.takeIf { it.isNotEmpty() }
            val b = second?.takeIf { it.isNotEmpty() }
            if (a == null && b == null) return 0
            if (a == null) return 1
            if (b == null) return -1
            val aParts = a.split('.')
            val bParts = b.split('.')
            for (index in 0 until maxOf(aParts.size, bParts.size)) {
                val aPart = aParts.getOrNull(index) ?: return -1
                val bPart = bParts.getOrNull(index) ?: return 1
                val aNumber = aPart.toLongOrNull()
                val bNumber = bPart.toLongOrNull()
                val compared = when {
                    aNumber != null && bNumber != null -> aNumber.compareTo(bNumber)
                    aNumber != null -> -1
                    bNumber != null -> 1
                    else -> aPart.lowercase().compareTo(bPart.lowercase())
                }
                if (compared != 0) return compared
            }
            return 0
        }
    }
}

data class ReleaseAsset(
    val name: String,
    val downloadUrl: String,
    val size: Long = 0L,
)

data class AppRelease(
    val tagName: String,
    val htmlUrl: String,
    val draft: Boolean = false,
    val prerelease: Boolean = false,
    val assets: List<ReleaseAsset> = emptyList(),
) {
    val version: AppVersion? get() = AppVersion.parse(tagName)

    val versionName: String
        get() = version?.displayName ?: tagName.trim().removePrefix("v").removePrefix("V")

    val releasePageUrl: String
        get() = htmlUrl.trim().ifEmpty { UPDATE_RELEASE_PAGE_URL }
}

data class ReleaseAssets(
    val apk: ReleaseAsset,
    val checksums: ReleaseAsset,
)

data class UpdateUiState(
    val phase: UpdatePhase = UpdatePhase.IDLE,
    val currentVersion: String = "",
    val release: AppRelease? = null,
    val bytesDownloaded: Long = 0L,
    val totalBytes: Long = 0L,
    val message: String? = null,
    val releaseUrl: String? = null,
)

/** Result of a PackageInstaller session broadcast, delivered by [UpdateInstallReceiver]. */
data class UpdateInstallEvent(
    val status: Int,
    val statusMessage: String? = null,
    val launchError: Boolean = false,
)

/** UI-facing contract of the in-app updater. */
interface UpdateController {
    val state: StateFlow<UpdateUiState>
    fun check()
    fun downloadAndInstall()
    fun cancel()
}
