package com.quizradar.app.core

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

sealed interface NfcSyncUiState {
    data object Idle : NfcSyncUiState

    data class Hosting(
        val payloadBytes: Int,
        val statusText: String = "Hold the other phone back-to-back to sync",
    ) : NfcSyncUiState

    data class Receiving(
        val statusText: String = "Tap the phone hosting Tap-to-Sync",
    ) : NfcSyncUiState

    data class Transferring(
        val phase: String,
        val completedSteps: Int,
        val totalSteps: Int,
    ) : NfcSyncUiState

    data class Completed(
        val summary: String,
    ) : NfcSyncUiState

    data class Error(
        val message: String,
    ) : NfcSyncUiState
}

/**
 * Process-scoped coordinator linking [QuizRadarHceService] and foreground Reader Mode
 * strictly to an explicitly opened Local Sync session (3-minute max TTL).
 */
object NfcSyncSessionManager {
    private const val SESSION_TIMEOUT_MINUTES = 3L

    private val lock = Any()
    private val timeoutExecutor = Executors.newSingleThreadScheduledExecutor()
    private var timeoutFuture: ScheduledFuture<*>? = null
    private var activeHostMachine: NfcSyncProtocol.NfcHostStateMachine? = null

    private val _uiState = MutableStateFlow<NfcSyncUiState>(NfcSyncUiState.Idle)
    val uiState: StateFlow<NfcSyncUiState> = _uiState.asStateFlow()

    fun startHosting(
        outboundCompressed: ByteArray,
        onPeerPayloadReceived: (ByteArray) -> Unit,
    ) {
        synchronized(lock) {
            cancelTimeoutLocked()
            activeHostMachine =
                NfcSyncProtocol.NfcHostStateMachine(
                    outboundCompressed = outboundCompressed,
                    onProgress = { progress ->
                        _uiState.value =
                            NfcSyncUiState.Transferring(
                                phase = progress.phase,
                                completedSteps = progress.completedSteps,
                                totalSteps = progress.totalSteps,
                            )
                    },
                    onPeerPayloadReceived = { peerBytes ->
                        synchronized(lock) {
                            cancelTimeoutLocked()
                            activeHostMachine = null
                        }
                        onPeerPayloadReceived(peerBytes)
                    },
                )
            _uiState.value = NfcSyncUiState.Hosting(payloadBytes = outboundCompressed.size)
            scheduleTimeoutLocked("NFC hosting session timed out after 3 minutes.")
        }
    }

    fun startReceiving() {
        synchronized(lock) {
            cancelTimeoutLocked()
            activeHostMachine = null
            _uiState.value = NfcSyncUiState.Receiving()
            scheduleTimeoutLocked("NFC reader session timed out after 3 minutes.")
        }
    }

    fun updateTransferProgress(progress: NfcSyncProtocol.TransferProgress) {
        _uiState.value =
            NfcSyncUiState.Transferring(
                phase = progress.phase,
                completedSteps = progress.completedSteps,
                totalSteps = progress.totalSteps,
            )
    }

    fun markCompleted(summary: String) {
        synchronized(lock) {
            cancelTimeoutLocked()
            activeHostMachine = null
            _uiState.value = NfcSyncUiState.Completed(summary)
        }
    }

    fun markError(message: String) {
        synchronized(lock) {
            cancelTimeoutLocked()
            activeHostMachine = null
            _uiState.value = NfcSyncUiState.Error(message)
        }
    }

    fun stop() {
        synchronized(lock) {
            cancelTimeoutLocked()
            activeHostMachine = null
            _uiState.value = NfcSyncUiState.Idle
        }
    }

    fun handleCommandApdu(apdu: ByteArray): ByteArray {
        val machine = synchronized(lock) { activeHostMachine }
        return if (machine == null) {
            NfcSyncProtocol.statusWordBytes(NfcSyncProtocol.SW_NOT_READY)
        } else {
            machine.handleCommandApdu(apdu)
        }
    }

    private fun scheduleTimeoutLocked(reason: String) {
        timeoutFuture =
            timeoutExecutor.schedule(
                {
                    synchronized(lock) {
                        activeHostMachine = null
                        val current = _uiState.value
                        if (current is NfcSyncUiState.Hosting ||
                            current is NfcSyncUiState.Receiving ||
                            current is NfcSyncUiState.Transferring
                        ) {
                            _uiState.value = NfcSyncUiState.Error(reason)
                        }
                    }
                },
                SESSION_TIMEOUT_MINUTES,
                TimeUnit.MINUTES,
            )
    }

    private fun cancelTimeoutLocked() {
        timeoutFuture?.cancel(false)
        timeoutFuture = null
    }
}
