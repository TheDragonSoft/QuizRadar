package com.quizradar.app.core

import android.nfc.cardemulation.HostApduService
import android.os.Bundle

/**
 * ISO-DEP Host Card Emulation service for QuizRadar offline tap-to-sync.
 *
 * Passive and closed by default: delegates directly to [NfcSyncSessionManager],
 * returning `69 85` (conditions not satisfied) unless the user has explicitly
 * opened NFC Tap-to-Sync hosting.
 */
class QuizRadarHceService : HostApduService() {
    override fun processCommandApdu(
        commandApdu: ByteArray?,
        extras: Bundle?,
    ): ByteArray {
        if (commandApdu == null || commandApdu.isEmpty()) {
            return NfcSyncProtocol.statusWordBytes(NfcSyncProtocol.SW_WRONG_LENGTH)
        }
        return NfcSyncSessionManager.handleCommandApdu(commandApdu)
    }

    override fun onDeactivated(reason: Int) {
        // Session stays open until timeout, transfer completion, or user close.
    }
}
