package ru.radiomedved.app.update

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

const val ACTION_INSTALL_RESULT = "ru.radiomedved.app.action.INSTALL_RESULT"

/** In-process mailbox shared between the manifest receiver and UpdateManager. */
internal object UpdateInstallResults {
    private val _event = MutableStateFlow<UpdateInstallEvent?>(null)
    val event: StateFlow<UpdateInstallEvent?> = _event.asStateFlow()

    fun publish(value: UpdateInstallEvent) {
        _event.value = value
    }

    fun clear() {
        _event.value = null
    }
}

/**
 * Non-exported manifest receiver for PackageInstaller session callbacks.
 *
 * It forwards STATUS_PENDING_USER_ACTION confirmation intents itself and publishes
 * the result for the update manager to translate into UI state.
 */
class UpdateInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_INSTALL_RESULT) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val statusMessage = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) {
            UpdateInstallResults.publish(UpdateInstallEvent(status = status, statusMessage = statusMessage))
            return
        }
        val confirmation = confirmationIntent(intent)
        if (confirmation == null) {
            UpdateInstallResults.publish(UpdateInstallEvent(status = status, statusMessage = statusMessage, launchError = true))
            return
        }
        val launched = runCatching {
            confirmation.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(confirmation)
        }.isSuccess
        UpdateInstallResults.publish(
            UpdateInstallEvent(status = status, statusMessage = statusMessage, launchError = !launched),
        )
    }

    private fun confirmationIntent(intent: Intent): Intent? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_INTENT)
        }
}
