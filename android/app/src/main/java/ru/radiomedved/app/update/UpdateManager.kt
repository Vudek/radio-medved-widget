package ru.radiomedved.app.update

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import ru.radiomedved.app.BuildConfig
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * GitHub-release based updater for sideloaded/APK builds (no Play Services).
 *
 * Network work runs on IO while state transitions happen on the Main dispatcher.
 * Android cannot install silently, so installation is committed to PackageInstaller
 * and the system shows its own confirmation dialog to the user.
 */
class UpdateManager(context: Context, private val scope: CoroutineScope) : UpdateController {
    private val appContext = context.applicationContext
    private val currentVersionName = BuildConfig.VERSION_NAME
    private val currentVersionCode = BuildConfig.VERSION_CODE.toLong()
    private val packageName = BuildConfig.APPLICATION_ID
    private val userAgent = "RadioMedvedAndroid/${BuildConfig.VERSION_NAME}"

    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    private val _state = MutableStateFlow(
        UpdateUiState(phase = UpdatePhase.IDLE, currentVersion = currentVersionName),
    )
    override val state: StateFlow<UpdateUiState> = _state.asStateFlow()

    private var activeJob: Job? = null
    private var pendingRelease: AppRelease? = null

    init {
        scope.launch {
            UpdateInstallResults.event.filterNotNull().collect { event ->
                UpdateInstallResults.clear()
                handleInstallEvent(event)
            }
        }
    }

    override fun check() {
        val phase = _state.value.phase
        if (phase == UpdatePhase.CHECKING || phase == UpdatePhase.DOWNLOADING ||
            phase == UpdatePhase.READY_TO_INSTALL || phase == UpdatePhase.INSTALLING
        ) {
            return
        }
        val previous = activeJob
        previous?.cancel()
        _state.value = UpdateUiState(phase = UpdatePhase.CHECKING, currentVersion = currentVersionName)
        activeJob = scope.launch {
            previous?.join()
            currentCoroutineContext().ensureActive()
            try {
                applyReleaseDecision(fetchLatestRelease())
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (failure: UpdateFailure) {
                setError(failure.userMessage, failure.release, failure.releaseUrl)
            } catch (error: Exception) {
                currentCoroutineContext().ensureActive()
                setError(UpdatePolicy.checkNetworkError(), null, null)
            }
        }
    }

    override fun downloadAndInstall() {
        val snapshot = _state.value
        if (snapshot.phase == UpdatePhase.CHECKING || snapshot.phase == UpdatePhase.DOWNLOADING ||
            snapshot.phase == UpdatePhase.READY_TO_INSTALL || snapshot.phase == UpdatePhase.INSTALLING
        ) {
            return
        }
        val release = snapshot.release ?: return
        if (!UpdatePolicy.isNewerVersion(release.tagName, currentVersionName)) {
            _state.value = UpdateUiState(
                phase = UpdatePhase.UP_TO_DATE,
                currentVersion = currentVersionName,
                release = release,
                releaseUrl = release.releasePageUrl,
                message = UpdatePolicy.upToDateMessage(),
            )
            return
        }
        if (!canRequestPackageInstalls()) {
            val opened = openInstallPermissionSettings()
            val message = if (opened) UpdatePolicy.permissionMessage() else UpdatePolicy.permissionSettingsUnavailableMessage()
            setError(message, release, null)
            return
        }
        val previous = activeJob
        previous?.cancel()
        _state.value = UpdateUiState(
            phase = UpdatePhase.DOWNLOADING,
            currentVersion = currentVersionName,
            release = release,
            releaseUrl = release.releasePageUrl,
        )
        activeJob = scope.launch {
            previous?.join()
            currentCoroutineContext().ensureActive()
            try {
                downloadVerifyAndInstall(release)
            } catch (cancel: CancellationException) {
                cleanupUpdateFiles()
                throw cancel
            } catch (failure: UpdateFailure) {
                cleanupUpdateFiles()
                setError(failure.userMessage, failure.release ?: release, failure.releaseUrl)
            } catch (error: Exception) {
                currentCoroutineContext().ensureActive()
                cleanupUpdateFiles()
                setError(UpdatePolicy.apkDownloadError(), release, null)
            }
        }
    }

    override fun cancel() {
        val snapshot = _state.value
        if (snapshot.phase == UpdatePhase.INSTALLING) return
        activeJob?.cancel()
        when (snapshot.phase) {
            UpdatePhase.CHECKING -> {
                _state.value = UpdateUiState(phase = UpdatePhase.IDLE, currentVersion = currentVersionName)
            }
            UpdatePhase.DOWNLOADING, UpdatePhase.READY_TO_INSTALL -> {
                val release = snapshot.release
                _state.value = if (release != null) {
                    UpdateUiState(
                        phase = UpdatePhase.AVAILABLE,
                        currentVersion = currentVersionName,
                        release = release,
                        releaseUrl = release.releasePageUrl,
                    )
                } else {
                    UpdateUiState(phase = UpdatePhase.IDLE, currentVersion = currentVersionName)
                }
            }
            else -> Unit
        }
    }

    fun reset() {
        if (_state.value.phase == UpdatePhase.INSTALLING) return
        val previous = activeJob
        previous?.cancel()
        pendingRelease = null
        _state.value = UpdateUiState(phase = UpdatePhase.IDLE, currentVersion = currentVersionName)
        activeJob = scope.launch {
            previous?.join()
            currentCoroutineContext().ensureActive()
            cleanupUpdateFiles()
        }
    }

    private suspend fun applyReleaseDecision(release: AppRelease) {
        when (UpdatePolicy.decideRelease(release, currentVersionName)) {
            ReleaseDecision.UPDATE_AVAILABLE -> {
                pendingRelease = release
                _state.value = UpdateUiState(
                    phase = UpdatePhase.AVAILABLE,
                    currentVersion = currentVersionName,
                    release = release,
                    releaseUrl = release.releasePageUrl,
                )
            }
            ReleaseDecision.UP_TO_DATE -> {
                pendingRelease = null
                _state.value = UpdateUiState(
                    phase = UpdatePhase.UP_TO_DATE,
                    currentVersion = currentVersionName,
                    release = release,
                    releaseUrl = release.releasePageUrl,
                    message = UpdatePolicy.upToDateMessage(),
                )
            }
            ReleaseDecision.NOT_PUBLISHED -> {
                setError(UpdatePolicy.releaseNotPublishedMessage(), release, release.releasePageUrl)
            }
            ReleaseDecision.INVALID_VERSION -> {
                setError(UpdatePolicy.invalidVersionTagMessage(), release, release.releasePageUrl)
            }
        }
    }

    private suspend fun fetchLatestRelease(): AppRelease {
        val request = Request.Builder()
            .url(UPDATE_LATEST_RELEASE_API)
            .header("User-Agent", userAgent)
            .header("Accept", "application/vnd.github+json")
            .build()
        try {
            val response = withContext(Dispatchers.IO) { executeRequest(request) }
            val text = response.use { result ->
                if (!result.isSuccessful) {
                    throw UpdateFailure(UpdatePolicy.checkHttpError(result.code), null, null)
                }
                withContext(Dispatchers.IO) { result.body?.string().orEmpty() }
            }
            return UpdatePolicy.parseLatestRelease(text)
                ?: throw UpdateFailure(UpdatePolicy.invalidReleaseMessage(), null, null)
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (failure: UpdateFailure) {
            throw failure
        } catch (error: IOException) {
            currentCoroutineContext().ensureActive()
            throw UpdateFailure(UpdatePolicy.checkNetworkError(), null, null)
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            throw UpdateFailure(UpdatePolicy.invalidReleaseMessage(), null, null)
        }
    }

    private suspend fun downloadVerifyAndInstall(release: AppRelease) {
        val assets = UpdatePolicy.selectAssets(release.assets)
            ?: throw UpdateFailure(UpdatePolicy.missingAssetsMessage(), release, null)
        _state.value = UpdateUiState(
            phase = UpdatePhase.DOWNLOADING,
            currentVersion = currentVersionName,
            release = release,
            totalBytes = assets.apk.size,
            releaseUrl = release.releasePageUrl,
        )
        val checksumText = fetchChecksumFile(release, assets.checksums.downloadUrl)
        val expectedSha = UpdatePolicy.expectedSha256(checksumText, assets.apk.name)
            ?: throw UpdateFailure(UpdatePolicy.checksumFileInvalidMessage(), release, null)

        val directory = updatesDirectory()
        val finalFile = File(directory, UpdatePolicy.apkFileName(release))
        val partFile = File(directory, "${finalFile.name}.part")
        try {
            withContext(Dispatchers.IO) {
                directory.mkdirs()
                cleanOldUpdateFiles(directory)
                downloadApk(assets.apk.downloadUrl, assets.apk.size, partFile, release)
            }
            val actualSha = withContext(Dispatchers.IO) {
                partFile.inputStream().use { UpdatePolicy.sha256Hex(it) }
            }
            if (!actualSha.equals(expectedSha, ignoreCase = true)) {
                throw UpdateFailure(UpdatePolicy.checksumMismatchMessage(), release, null)
            }
            withContext(Dispatchers.IO) {
                if (finalFile.exists()) finalFile.delete()
                if (!partFile.renameTo(finalFile)) {
                    partFile.copyTo(finalFile, overwrite = true)
                    partFile.delete()
                }
            }
        } catch (cancel: CancellationException) {
            withContext(NonCancellable + Dispatchers.IO) {
                partFile.delete()
                finalFile.delete()
            }
            throw cancel
        } catch (failure: UpdateFailure) {
            withContext(NonCancellable + Dispatchers.IO) {
                partFile.delete()
                finalFile.delete()
            }
            throw failure
        } catch (error: IOException) {
            withContext(NonCancellable + Dispatchers.IO) {
                partFile.delete()
                finalFile.delete()
            }
            currentCoroutineContext().ensureActive()
            throw UpdateFailure(UpdatePolicy.apkDownloadError(), release, null)
        }

        val verification = withContext(Dispatchers.IO) {
            ApkVerifier.verify(appContext, finalFile, packageName, currentVersionCode)
        }
        if (verification != ApkVerificationResult.VALID) {
            withContext(Dispatchers.IO) { finalFile.delete() }
            val message = when (verification) {
                ApkVerificationResult.INVALID_APK -> UpdatePolicy.invalidApkMessage()
                ApkVerificationResult.WRONG_PACKAGE -> UpdatePolicy.wrongPackageMessage()
                ApkVerificationResult.NOT_NEWER -> UpdatePolicy.downgradeMessage()
                ApkVerificationResult.SIGNATURE_MISMATCH -> UpdatePolicy.signingMismatchMessage()
                ApkVerificationResult.VALID -> UpdatePolicy.invalidApkMessage()
            }
            throw UpdateFailure(message, release, null)
        }
        if (!canRequestPackageInstalls()) {
            withContext(Dispatchers.IO) { finalFile.delete() }
            val opened = openInstallPermissionSettings()
            val message = if (opened) UpdatePolicy.permissionMessage() else UpdatePolicy.permissionSettingsUnavailableMessage()
            throw UpdateFailure(message, release, null)
        }
        _state.value = UpdateUiState(
            phase = UpdatePhase.READY_TO_INSTALL,
            currentVersion = currentVersionName,
            release = release,
            bytesDownloaded = finalFile.length(),
            totalBytes = finalFile.length(),
            releaseUrl = release.releasePageUrl,
            message = UpdatePolicy.readyMessage(),
        )
        installApk(release, finalFile)
    }

    private suspend fun fetchChecksumFile(release: AppRelease, url: String): String {
        val request = Request.Builder()
            .url(url)
            .header("User-Agent", userAgent)
            .build()
        try {
            val response = withContext(Dispatchers.IO) { executeRequest(request) }
            return response.use { result ->
                if (!result.isSuccessful) {
                    throw UpdateFailure(UpdatePolicy.checksumDownloadError(), release, null)
                }
                withContext(Dispatchers.IO) {
                    val body = result.body ?: throw UpdateFailure(UpdatePolicy.checksumDownloadError(), release, null)
                    if (body.contentLength() > MAX_CHECKSUM_BYTES) {
                        throw UpdateFailure(UpdatePolicy.checksumFileInvalidMessage(), release, null)
                    }
                    val text = body.string()
                    if (text.length > MAX_CHECKSUM_CHARS) {
                        throw UpdateFailure(UpdatePolicy.checksumFileInvalidMessage(), release, null)
                    }
                    text
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (failure: UpdateFailure) {
            throw failure
        } catch (error: IOException) {
            currentCoroutineContext().ensureActive()
            throw UpdateFailure(UpdatePolicy.checksumDownloadError(), release, null)
        }
    }

    private suspend fun downloadApk(url: String, declaredSize: Long, file: File, release: AppRelease) {
        val request = Request.Builder()
            .url(url)
            .header("User-Agent", userAgent)
            .header("Accept", "application/octet-stream")
            .build()
        val response = executeRequest(request)
        try {
            if (!response.isSuccessful) {
                throw UpdateFailure(UpdatePolicy.apkDownloadHttpError(response.code), release, null)
            }
            val body = response.body ?: throw UpdateFailure(UpdatePolicy.apkDownloadError(), release, null)
            val total = body.contentLength().takeIf { it > 0L } ?: declaredSize
            withContext(Dispatchers.IO) {
                body.byteStream().use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var downloaded = 0L
                        var lastReport = 0L
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val read = input.read(buffer)
                            if (read < 0) break
                            if (read == 0) continue
                            output.write(buffer, 0, read)
                            downloaded += read
                            val now = SystemClock.elapsedRealtime()
                            if (now - lastReport >= PROGRESS_INTERVAL_MS || downloaded == total) {
                                lastReport = now
                                withContext(Dispatchers.Main.immediate) {
                                    reportProgress(downloaded, total)
                                }
                            }
                        }
                        output.flush()
                        withContext(Dispatchers.Main.immediate) { reportProgress(downloaded, total) }
                    }
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (failure: UpdateFailure) {
            throw failure
        } catch (error: IOException) {
            currentCoroutineContext().ensureActive()
            throw UpdateFailure(UpdatePolicy.apkDownloadError(), release, null)
        } finally {
            runCatching { response.close() }
        }
    }

    private fun reportProgress(downloaded: Long, total: Long) {
        val current = _state.value
        if (current.phase != UpdatePhase.DOWNLOADING) return
        _state.value = current.copy(bytesDownloaded = downloaded, totalBytes = total)
    }

    private suspend fun installApk(release: AppRelease, apkFile: File) {
        if (!canRequestPackageInstalls()) {
            val opened = openInstallPermissionSettings()
            val message = if (opened) UpdatePolicy.permissionMessage() else UpdatePolicy.permissionSettingsUnavailableMessage()
            throw UpdateFailure(message, release, null)
        }
        _state.value = UpdateUiState(
            phase = UpdatePhase.INSTALLING,
            currentVersion = currentVersionName,
            release = release,
            releaseUrl = release.releasePageUrl,
            message = UpdatePolicy.installingMessage(),
        )
        try {
            withContext(Dispatchers.IO) { commitInstallSession(apkFile) }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            throw UpdateFailure(UpdatePolicy.installSessionError(), release, null)
        }
        withContext(Dispatchers.IO) {
            apkFile.delete()
            cleanOldUpdateFiles(updatesDirectory())
        }
    }

    private fun commitInstallSession(apkFile: File) {
        val installer = appContext.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setSize(apkFile.length())
        }
        val sessionId = installer.createSession(params)
        var committed = false
        try {
            installer.openSession(sessionId).use { session ->
                session.openWrite("base.apk", 0L, apkFile.length()).use { output ->
                    apkFile.inputStream().use { input -> input.copyTo(output, 64 * 1024) }
                    session.fsync(output)
                }
                val pendingIntent = installResultPendingIntent()
                session.commit(pendingIntent.intentSender)
                committed = true
            }
        } catch (error: Exception) {
            if (!committed) runCatching { installer.abandonSession(sessionId) }
            throw error
        }
    }

    private fun installResultPendingIntent(): PendingIntent {
        val intent = Intent(appContext, UpdateInstallReceiver::class.java).setAction(ACTION_INSTALL_RESULT)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        return PendingIntent.getBroadcast(appContext, INSTALL_RESULT_REQUEST_CODE, intent, flags)
    }

    private fun handleInstallEvent(event: UpdateInstallEvent) {
        val snapshot = _state.value
        val release = pendingRelease ?: snapshot.release
        val releaseUrl = release?.releasePageUrl ?: UPDATE_RELEASE_PAGE_URL
        val current = snapshot.currentVersion.ifBlank { currentVersionName }
        when {
            event.launchError -> {
                setError(UpdatePolicy.installConfirmationError(), release, releaseUrl)
            }
            event.status == PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                if (snapshot.phase != UpdatePhase.INSTALLING) {
                    _state.value = UpdateUiState(
                        phase = UpdatePhase.INSTALLING,
                        currentVersion = current,
                        release = release,
                        releaseUrl = releaseUrl,
                        message = UpdatePolicy.installingMessage(),
                    )
                }
            }
            event.status == PackageInstaller.STATUS_SUCCESS -> {
                _state.value = UpdateUiState(
                    phase = UpdatePhase.INSTALLED,
                    currentVersion = current,
                    release = release,
                    releaseUrl = releaseUrl,
                    message = UpdatePolicy.installedMessage(release?.versionName),
                )
            }
            else -> {
                setError(UpdatePolicy.installFailedMessage(event.status, event.statusMessage), release, releaseUrl)
            }
        }
    }

    private fun setError(message: String, release: AppRelease?, releaseUrl: String?) {
        _state.value = UpdateUiState(
            phase = UpdatePhase.ERROR,
            currentVersion = currentVersionName,
            release = release,
            message = message,
            releaseUrl = releaseUrl?.takeIf { it.isNotBlank() } ?: release?.releasePageUrl ?: UPDATE_RELEASE_PAGE_URL,
        )
    }

    private fun canRequestPackageInstalls(): Boolean = runCatching {
        appContext.packageManager.canRequestPackageInstalls()
    }.getOrDefault(false)

    private fun openInstallPermissionSettings(): Boolean = runCatching {
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${appContext.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        appContext.startActivity(intent)
    }.isSuccess

    private fun updatesDirectory(): File = File(appContext.cacheDir, UPDATES_DIR_NAME)

    private fun cleanOldUpdateFiles(directory: File) {
        runCatching {
            directory.listFiles()?.forEach { file -> if (file.isFile) file.delete() }
        }
    }

    private suspend fun cleanupUpdateFiles() {
        withContext(NonCancellable + Dispatchers.IO) {
            cleanOldUpdateFiles(updatesDirectory())
        }
    }

    private suspend fun executeRequest(request: Request): Response = suspendCancellableCoroutine { continuation ->
        val call: Call = client.newCall(request)
        continuation.invokeOnCancellation { runCatching { call.cancel() } }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                if (!continuation.isCancelled) continuation.resumeWithException(e)
            }

            override fun onResponse(call: Call, response: Response) {
                if (continuation.isCancelled) response.close() else continuation.resume(response)
            }
        })
    }

    private class UpdateFailure(
        val userMessage: String,
        val release: AppRelease?,
        val releaseUrl: String?,
    ) : Exception(userMessage)

    private companion object {
        const val UPDATES_DIR_NAME = "updates"
        const val INSTALL_RESULT_REQUEST_CODE = 4101
        const val PROGRESS_INTERVAL_MS = 150L
        const val MAX_CHECKSUM_BYTES = 256L * 1024L
        const val MAX_CHECKSUM_CHARS = 256 * 1024
    }
}
