package ru.radiomedved.app.update

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import java.io.File

internal enum class ApkVerificationResult {
    VALID,
    INVALID_APK,
    WRONG_PACKAGE,
    NOT_NEWER,
    SIGNATURE_MISMATCH,
}

/** Validates a downloaded APK archive before starting a PackageInstaller session. */
internal object ApkVerifier {
    fun verify(
        context: Context,
        apkFile: File,
        packageName: String,
        currentVersionCode: Long,
    ): ApkVerificationResult {
        val manager = context.packageManager
        val flags = signatureFlags()
        val archive = archiveInfo(manager, apkFile.absolutePath, flags) ?: return ApkVerificationResult.INVALID_APK
        if (archive.packageName != packageName) return ApkVerificationResult.WRONG_PACKAGE
        if (versionCodeOf(archive) <= currentVersionCode) return ApkVerificationResult.NOT_NEWER

        val archiveDigests = signingDigests(archive)
        if (archiveDigests.isEmpty()) return ApkVerificationResult.INVALID_APK
        val installed = runCatching { installedInfo(manager, packageName, flags) }.getOrNull()
            ?: return ApkVerificationResult.SIGNATURE_MISMATCH
        val installedDigests = signingDigests(installed)
        if (installedDigests.isEmpty() || installedDigests != archiveDigests) {
            return ApkVerificationResult.SIGNATURE_MISMATCH
        }
        return ApkVerificationResult.VALID
    }

    private fun signatureFlags(): Int = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        PackageManager.GET_SIGNING_CERTIFICATES
    } else {
        @Suppress("DEPRECATION")
        PackageManager.GET_SIGNATURES
    }

    private fun archiveInfo(manager: PackageManager, path: String, flags: Int): PackageInfo? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            manager.getPackageArchiveInfo(path, PackageManager.PackageInfoFlags.of(flags.toLong()))
        } else {
            @Suppress("DEPRECATION")
            manager.getPackageArchiveInfo(path, flags)
        }

    private fun installedInfo(manager: PackageManager, packageName: String, flags: Int): PackageInfo =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            manager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(flags.toLong()))
        } else {
            @Suppress("DEPRECATION")
            manager.getPackageInfo(packageName, flags)
        }

    private fun versionCodeOf(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }

    private fun signingDigests(info: PackageInfo): Set<String> {
        val signatures: Array<Signature> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners ?: emptyArray()
        } else {
            @Suppress("DEPRECATION")
            info.signatures ?: emptyArray()
        }
        return signatures.map { UpdatePolicy.sha256Hex(it.toByteArray()) }.toSet()
    }
}
