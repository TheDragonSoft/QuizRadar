package com.quizradar.app.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class NfcSyncProtocolTest {
    @Test
    fun bidirectionalMultiChunkExchangeTransfersBothPayloadsWithMonotonicProgress() {
        val hostPayload = ByteArray(12_345) { idx -> ((idx * 31 + 7) and 0xFF).toByte() }
        val readerPayload = ByteArray(6_789) { idx -> ((idx * 17 + 3) and 0xFF).toByte() }

        var hostReceivedPeerBytes: ByteArray? = null
        val hostProgress = mutableListOf<NfcSyncProtocol.TransferProgress>()
        val host =
            NfcSyncProtocol.NfcHostStateMachine(
                outboundCompressed = hostPayload,
                onProgress = { hostProgress.add(it) },
                onPeerPayloadReceived = { hostReceivedPeerBytes = it },
            )

        val readerProgress = mutableListOf<NfcSyncProtocol.TransferProgress>()
        val result =
            NfcSyncProtocol.NfcReaderExchange.run(
                transceive = host::handleCommandApdu,
                localCompressedPayload = readerPayload,
                onProgress = { readerProgress.add(it) },
            )

        assertArrayEquals(hostPayload, result.peerCompressedPayload)
        assertTrue(result.pushAccepted)
        assertArrayEquals(readerPayload, hostReceivedPeerBytes)

        assertTrue(hostProgress.isNotEmpty())
        assertTrue(readerProgress.isNotEmpty())
        val pullSteps = readerProgress.filter { it.phase == "Receiving schedule" }.map { it.completedSteps }
        assertEquals((1..NfcSyncProtocol.chunkCountForSize(hostPayload.size)).toList(), pullSteps)
        val pushSteps = readerProgress.filter { it.phase == "Sending schedule back" }.map { it.completedSteps }
        assertEquals((1..NfcSyncProtocol.chunkCountForSize(readerPayload.size)).toList(), pushSteps)
    }

    @Test
    fun inactiveHostReturnsNotReady6985_andReaderReportsClearMessage() {
        NfcSyncSessionManager.stop()
        val selectResponse = NfcSyncSessionManager.handleCommandApdu(NfcSyncProtocol.buildSelectAidApdu())
        assertEquals(NfcSyncProtocol.SW_NOT_READY, NfcSyncProtocol.extractStatusWord(selectResponse))

        val error =
            assertThrows(IllegalStateException::class.java) {
                NfcSyncProtocol.NfcReaderExchange.run(
                    transceive = NfcSyncSessionManager::handleCommandApdu,
                    localCompressedPayload = byteArrayOf(1, 2, 3),
                )
            }
        assertTrue(error.message.orEmpty().contains("not actively hosting"))
    }

    @Test
    fun corruptedInboundChunkFailsCrc32VerificationCleanly() {
        val hostPayload = ByteArray(512) { 0x2A }
        val readerPayload = ByteArray(500) { idx -> (idx and 0xFF).toByte() }
        var hostCommitted = false
        val host =
            NfcSyncProtocol.NfcHostStateMachine(
                outboundCompressed = hostPayload,
                onPeerPayloadReceived = { hostCommitted = true },
            )

        val error =
            assertThrows(IllegalStateException::class.java) {
                NfcSyncProtocol.NfcReaderExchange.run(
                    transceive = { apdu ->
                        // Flip one byte in PUSH_CHUNK index 0 on the wire
                        if (apdu.size > 10 &&
                            (apdu[0].toInt() and 0xFF) == 0x80 &&
                            (apdu[1].toInt() and 0xFF) == 0xD0 &&
                            apdu[2].toInt() == 0 &&
                            apdu[3].toInt() == 0
                        ) {
                            val tampered = apdu.copyOf()
                            tampered[5] = (tampered[5].toInt() xor 0xFF).toByte()
                            host.handleCommandApdu(tampered)
                        } else {
                            host.handleCommandApdu(apdu)
                        }
                    },
                    localCompressedPayload = readerPayload,
                )
            }
        assertTrue(error.message.orEmpty().contains("checksum verification"))
        assertTrue(!hostCommitted)
    }

    @Test
    fun rejectsOversizedPayloadsAbove512Kb() {
        val oversized = ByteArray(NfcSyncProtocol.MAX_NFC_COMPRESSED_BYTES + 1) { 1 }
        assertThrows(IllegalArgumentException::class.java) {
            NfcSyncProtocol.NfcHostStateMachine(outboundCompressed = oversized)
        }

        val smallHost = NfcSyncProtocol.NfcHostStateMachine(outboundCompressed = byteArrayOf(1, 2, 3, 4))
        assertThrows(IllegalStateException::class.java) {
            NfcSyncProtocol.NfcReaderExchange.run(
                transceive = smallHost::handleCommandApdu,
                localCompressedPayload = oversized,
            )
        }
    }
}
