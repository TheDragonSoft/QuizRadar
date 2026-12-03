package com.quizradar.app.core

import android.nfc.Tag
import android.nfc.tech.IsoDep

/**
 * Hardware IsoDep driver that executes [NfcSyncProtocol.NfcReaderExchange]
 * on an Android NFC [Tag] discovered via foreground Reader Mode.
 */
object NfcSyncReader {
    private const val ISO_DEP_TIMEOUT_MS = 5_000

    fun exchangeWithTag(
        tag: Tag,
        localCompressedPayload: ByteArray?,
        onProgress: (NfcSyncProtocol.TransferProgress) -> Unit,
    ): NfcSyncProtocol.NfcExchangeOutput {
        val isoDep =
            IsoDep.get(tag)
                ?: throw IllegalStateException("This device does not appear to be running QuizRadar NFC Sync.")
        isoDep.connect()
        isoDep.timeout = ISO_DEP_TIMEOUT_MS
        return try {
            NfcSyncProtocol.NfcReaderExchange.run(
                transceive = isoDep::transceive,
                localCompressedPayload = localCompressedPayload,
                onProgress = onProgress,
            )
        } finally {
            try {
                isoDep.close()
            } catch (_: Exception) {
            }
        }
    }
}
