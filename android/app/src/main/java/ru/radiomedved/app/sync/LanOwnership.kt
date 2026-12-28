package ru.radiomedved.app.sync

/** Resolved ownership of the shared live radio session for one device. */
enum class LanOwnership {
    SELF,
    REMOTE_ONLINE,
    UNASSIGNED,
    REMOTE_OFFLINE,
}

data class LanLocalLiveDecision(
    val activeDeviceId: String?,
    val applyLocally: Boolean,
    val autoAssignedSelf: Boolean,
)

data class LanDeviceSelectionDecision(
    val valid: Boolean,
    val changed: Boolean,
    val activeDeviceId: String?,
    val selfIsActive: Boolean,
)

/**
 * Pure ownership/transfer plan for an accepted remote state packet.
 *
 * [applyPlayback] and [stopLocalLive]/[applyLocalPlayback] only describe the
 * live radio engine. Volume/mute/equalizer are applied independently and always.
 */
data class LanRemoteSessionPlan(
    val applyActiveDeviceId: Boolean,
    val activeDeviceId: String?,
    val activeChanged: Boolean,
    val selfIsActive: Boolean,
    val applyPlayback: Boolean,
    val stopLocalLive: Boolean,
    val applyLocalPlayback: Boolean,
    val forceReconnect: Boolean,
    val playback: LanPlayback?,
)

enum class LanActiveDeviceState { NONE, SELF, REMOTE, UNAVAILABLE }

data class LanActiveDeviceInfo(
    val state: LanActiveDeviceState,
    val device: LanPeer? = null,
    val label: String,
)

/** Pure LAN Sync v2 active-playback-device rules (docs/LAN_SYNC.md). */
object LanOwnershipPolicy {
    fun resolve(
        activeDeviceId: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>,
    ): LanOwnership {
        val active = LanProtocol.normalizeActiveDeviceId(activeDeviceId)
        return when {
            active == null -> LanOwnership.UNASSIGNED
            active == selfDeviceId -> LanOwnership.SELF
            active in onlinePeerIds -> LanOwnership.REMOTE_ONLINE
            else -> LanOwnership.REMOTE_OFFLINE
        }
    }

    fun isAudioOwner(activeDeviceId: String?, selfDeviceId: String): Boolean =
        LanProtocol.normalizeActiveDeviceId(activeDeviceId) == selfDeviceId

    /**
     * Resolve a local live command before applying/sending it.
     *
     * - An online remote active device keeps ownership: the command is mirrored
     *   and must not touch local ExoPlayer audio ([applyLocally] == false).
     * - Otherwise a non-empty live result (station != null or playing) claims
     *   ownership for self. A stopped/empty result never auto-assigns an owner.
     */
    fun resolveLocalLiveCommand(
        activeDeviceId: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>,
        resultingStation: String?,
        resultingPlaying: Boolean,
    ): LanLocalLiveDecision {
        val active = LanProtocol.normalizeActiveDeviceId(activeDeviceId)
        val ownership = resolve(active, selfDeviceId, onlinePeerIds)
        if (ownership == LanOwnership.REMOTE_ONLINE) {
            return LanLocalLiveDecision(
                activeDeviceId = active,
                applyLocally = false,
                autoAssignedSelf = false,
            )
        }
        val nonEmpty = resultingStation != null || resultingPlaying
        return if (nonEmpty) {
            LanLocalLiveDecision(
                activeDeviceId = selfDeviceId,
                applyLocally = true,
                autoAssignedSelf = active != selfDeviceId,
            )
        } else {
            LanLocalLiveDecision(
                activeDeviceId = active,
                applyLocally = true,
                autoAssignedSelf = false,
            )
        }
    }

    fun resolveDeviceSelection(
        currentActiveDeviceId: String?,
        targetDeviceId: String,
        selfDeviceId: String,
        onlinePeerIds: Set<String>,
    ): LanDeviceSelectionDecision {
        val current = LanProtocol.normalizeActiveDeviceId(currentActiveDeviceId)
        val valid = targetDeviceId == selfDeviceId || targetDeviceId in onlinePeerIds
        if (!valid) {
            return LanDeviceSelectionDecision(
                valid = false,
                changed = false,
                activeDeviceId = current,
                selfIsActive = current == selfDeviceId,
            )
        }
        return LanDeviceSelectionDecision(
            valid = true,
            changed = targetDeviceId != current,
            activeDeviceId = targetDeviceId,
            selfIsActive = targetDeviceId == selfDeviceId,
        )
    }

    /**
     * Plan the quiet local effect of an accepted remote state packet.
     *
     * Rules:
     * - `playback == null` (remote podcast/preview) never changes active or live playback.
     * - When this device plays a local podcast/preview, incoming live playback/audio
     *   is ignored, while the shared active id still follows the accepted packet.
     * - Non-self active stops/releases local live audio and mirrors the session.
     * - Self active applies playback locally; repeated identical state is a no-op
     *   (forceReconnect only when ownership changed or playback differs).
     */
    fun planRemoteSession(
        packet: LanStatePacket,
        selfDeviceId: String,
        currentActiveDeviceId: String?,
        currentPlayback: LanPlayback?,
        localAllowsPlayback: Boolean,
    ): LanRemoteSessionPlan {
        val normalized = LanProtocol.normalizeState(packet)
        val playback = normalized.playback
        val currentActive = LanProtocol.normalizeActiveDeviceId(currentActiveDeviceId)
        if (playback == null) {
            return LanRemoteSessionPlan(
                applyActiveDeviceId = false,
                activeDeviceId = currentActive,
                activeChanged = false,
                selfIsActive = currentActive == selfDeviceId,
                applyPlayback = false,
                stopLocalLive = false,
                applyLocalPlayback = false,
                forceReconnect = false,
                playback = null,
            )
        }
        val nextActive = normalized.activeDeviceId
        val activeChanged = nextActive != currentActive
        val selfIsActive = nextActive == selfDeviceId
        if (!localAllowsPlayback) {
            return LanRemoteSessionPlan(
                applyActiveDeviceId = true,
                activeDeviceId = nextActive,
                activeChanged = activeChanged,
                selfIsActive = selfIsActive,
                applyPlayback = false,
                stopLocalLive = false,
                applyLocalPlayback = false,
                forceReconnect = false,
                playback = playback,
            )
        }
        if (!selfIsActive) {
            return LanRemoteSessionPlan(
                applyActiveDeviceId = true,
                activeDeviceId = nextActive,
                activeChanged = activeChanged,
                selfIsActive = false,
                applyPlayback = true,
                stopLocalLive = true,
                applyLocalPlayback = false,
                forceReconnect = false,
                playback = playback,
            )
        }
        val samePlayback = currentPlayback != null &&
            LanProtocol.normalizePlayback(currentPlayback) == playback
        val needsApply = activeChanged || !samePlayback
        return when {
            playback.station == null -> LanRemoteSessionPlan(
                applyActiveDeviceId = true,
                activeDeviceId = nextActive,
                activeChanged = activeChanged,
                selfIsActive = true,
                applyPlayback = true,
                stopLocalLive = false,
                applyLocalPlayback = needsApply,
                forceReconnect = false,
                playback = playback,
            )
            playback.playing -> LanRemoteSessionPlan(
                applyActiveDeviceId = true,
                activeDeviceId = nextActive,
                activeChanged = activeChanged,
                selfIsActive = true,
                applyPlayback = true,
                stopLocalLive = false,
                applyLocalPlayback = needsApply,
                forceReconnect = needsApply,
                playback = playback,
            )
            else -> LanRemoteSessionPlan(
                applyActiveDeviceId = true,
                activeDeviceId = nextActive,
                activeChanged = activeChanged,
                selfIsActive = true,
                applyPlayback = true,
                stopLocalLive = false,
                applyLocalPlayback = needsApply,
                forceReconnect = false,
                playback = playback,
            )
        }
    }

    fun activeDeviceInfo(
        activeDeviceId: String?,
        selfDeviceId: String,
        devices: List<LanPeer>,
    ): LanActiveDeviceInfo {
        val active = LanProtocol.normalizeActiveDeviceId(activeDeviceId)
            ?: return LanActiveDeviceInfo(
                state = LanActiveDeviceState.NONE,
                label = "Устройство не выбрано",
            )
        if (active == selfDeviceId) {
            return LanActiveDeviceInfo(
                state = LanActiveDeviceState.SELF,
                device = devices.firstOrNull { it.deviceId == selfDeviceId && it.isSelf },
                label = "Играет здесь",
            )
        }
        val peer = devices.firstOrNull { it.deviceId == active && !it.isSelf && it.online }
        return if (peer != null) {
            LanActiveDeviceInfo(
                state = LanActiveDeviceState.REMOTE,
                device = peer,
                label = "Играет на: ${peer.deviceName}",
            )
        } else {
            LanActiveDeviceInfo(
                state = LanActiveDeviceState.UNAVAILABLE,
                label = "Устройство недоступно",
            )
        }
    }
}
