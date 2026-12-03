package com.quizradar.app.core

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

/**
 * Pure-Kotlin ISO 7816-4 bidirectional chunked APDU protocol for offline NFC
 * Tap-to-Sync (Host Card Emulation + Foreground Reader Mode).
 *
 * Exchanges only raw-DEFLATE compressed `BackupPayload` JSON bytes (zero tokens
 * or OAuth credentials). Kept free of Android framework classes so the full
 * state machine runs cleanly in JVM unit tests.
 */
object NfcSyncProtocol {
    const val AID_HEX = "F05155495A524144415201"
    val AID_BYTES: ByteArray = hexToBytes(AID_HEX)

    const val CHUNK_SIZE = 220
    const val MAX_NFC_COMPRESSED_BYTES = 512 * 1024

    const val SW_OK = 0x9000
    const val SW_NOT_READY = 0x6985
    const val SW_WRONG_LENGTH = 0x6700
    const val SW_BAD_PARAM = 0x6A86
    const val SW_INS_NOT_SUPPORTED = 0x6D00
    const val SW_CHECKSUM_ERR = 0x6F01

    private const val CLA_ISO = 0x00
    private const val CLA_QUIZRADAR = 0x80
    private const val INS_SELECT = 0xA4
    private const val INS_READ_CHUNK = 0xB0
    private const val INS_PUSH_CHUNK = 0xD0
    private const val INS_BEGIN_PUSH = 0xD1
    private const val INS_COMMIT_PUSH = 0xD2

    private val HEADER_MAGIC = byteArrayOf('Q'.code.toByte(), 'Z'.code.toByte(), 'N'.code.toByte(), '1'.code.toByte())

    data class TransferProgress(
        val phase: String,
        val completedSteps: Int,
        val totalSteps: Int,
    )

    data class NfcExchangeOutput(
        val peerCompressedPayload: ByteArray,
        val pushAccepted: Boolean,
    )

    fun statusWordBytes(sw: Int): ByteArray = byteArrayOf(((sw ushr 8) and 0xFF).toByte(), (sw and 0xFF).toByte())

    fun extractStatusWord(response: ByteArray): Int {
        if (response.size < 2) return -1
        val hi = response[response.size - 2].toInt() and 0xFF
        val lo = response[response.size - 1].toInt() and 0xFF
        return (hi shl 8) or lo
    }

    fun responseData(response: ByteArray): ByteArray = if (response.size <= 2) ByteArray(0) else response.copyOfRange(0, response.size - 2)

    fun crc32(bytes: ByteArray): Long {
        val crc = CRC32()
        crc.update(bytes)
        return crc.value
    }

    fun chunkCountForSize(
        totalBytes: Int,
        chunkSize: Int = CHUNK_SIZE,
    ): Int {
        if (totalBytes <= 0 || chunkSize <= 0) return 0
        return (totalBytes + chunkSize - 1) / chunkSize
    }

    fun buildSelectAidApdu(): ByteArray =
        ByteArray(5 + AID_BYTES.size + 1).apply {
            this[0] = CLA_ISO.toByte()
            this[1] = INS_SELECT.toByte()
            this[2] = 0x04
            this[3] = 0x00
            this[4] = AID_BYTES.size.toByte()
            System.arraycopy(AID_BYTES, 0, this, 5, AID_BYTES.size)
            this[5 + AID_BYTES.size] = 0x00
        }

    fun buildReadChunkApdu(chunkIndex: Int): ByteArray =
        byteArrayOf(
            CLA_QUIZRADAR.toByte(),
            INS_READ_CHUNK.toByte(),
            ((chunkIndex ushr 8) and 0xFF).toByte(),
            (chunkIndex and 0xFF).toByte(),
            0x00,
        )

    fun buildBeginPushApdu(
        totalBytes: Int,
        expectedCrc32: Long,
    ): ByteArray {
        val payload =
            ByteBuffer
                .allocate(8)
                .order(ByteOrder.BIG_ENDIAN)
                .putInt(totalBytes)
                .putInt(expectedCrc32.toInt())
                .array()
        return byteArrayOf(
            CLA_QUIZRADAR.toByte(),
            INS_BEGIN_PUSH.toByte(),
            0x00,
            0x00,
            payload.size.toByte(),
        ) + payload
    }

    fun buildPushChunkApdu(
        chunkIndex: Int,
        chunkData: ByteArray,
    ): ByteArray {
        require(chunkData.size in 1..250) { "Invalid APDU chunk length: ${chunkData.size}" }
        return byteArrayOf(
            CLA_QUIZRADAR.toByte(),
            INS_PUSH_CHUNK.toByte(),
            ((chunkIndex ushr 8) and 0xFF).toByte(),
            (chunkIndex and 0xFF).toByte(),
            chunkData.size.toByte(),
        ) + chunkData
    }

    fun buildCommitPushApdu(): ByteArray =
        byteArrayOf(
            CLA_QUIZRADAR.toByte(),
            INS_COMMIT_PUSH.toByte(),
            0x00,
            0x00,
            0x00,
        )

    private fun hexToBytes(hex: String): ByteArray {
        require(hex.length % 2 == 0) { "Hex length must be even" }
        return ByteArray(hex.length / 2) { idx ->
            hex.substring(idx * 2, idx * 2 + 2).toInt(16).toByte()
        }
    }

    /**
     * Stateful responder used by [QuizRadarHceService] when active.
     */
    class NfcHostStateMachine(
        private val outboundCompressed: ByteArray,
        private val onProgress: (TransferProgress) -> Unit = {},
        private val onPeerPayloadReceived: (ByteArray) -> Unit = {},
    ) {
        init {
            require(outboundCompressed.isNotEmpty() && outboundCompressed.size <= MAX_NFC_COMPRESSED_BYTES) {
                "Outbound NFC sync payload size (${outboundCompressed.size}) out of range."
            }
        }

        private val outboundCrc = crc32(outboundCompressed)
        private val outboundChunks = chunkCountForSize(outboundCompressed.size)

        init {
            require(outboundChunks in 1..0xFFFF) { "Outbound NFC chunk count out of APDU bounds." }
        }

        private var inboundBuffer: ByteArray? = null
        private var inboundExpectedCrc: Long = 0L
        private var inboundReceivedChunks: BooleanArray = BooleanArray(0)
        private var pushCommitted = false

        @Synchronized
        fun handleCommandApdu(apdu: ByteArray): ByteArray {
            if (apdu.size < 4) return statusWordBytes(SW_WRONG_LENGTH)
            val cla = apdu[0].toInt() and 0xFF
            val ins = apdu[1].toInt() and 0xFF
            val p1 = apdu[2].toInt() and 0xFF
            val p2 = apdu[3].toInt() and 0xFF

            if (cla == CLA_ISO && ins == INS_SELECT) {
                if (p1 != 0x04 || p2 != 0x00 || apdu.size < 5) {
                    return statusWordBytes(SW_BAD_PARAM)
                }
                val lc = apdu[4].toInt() and 0xFF
                if (apdu.size < 5 + lc) return statusWordBytes(SW_WRONG_LENGTH)
                val requestedAid = apdu.copyOfRange(5, 5 + lc)
                if (!requestedAid.contentEquals(AID_BYTES)) {
                    return statusWordBytes(SW_BAD_PARAM)
                }
                val metadata =
                    ByteBuffer
                        .allocate(14)
                        .order(ByteOrder.BIG_ENDIAN)
                        .put(HEADER_MAGIC)
                        .putInt(outboundCompressed.size)
                        .putInt(outboundCrc.toInt())
                        .putShort(CHUNK_SIZE.toShort())
                        .array()
                onProgress(TransferProgress(phase = "Sending schedule", completedSteps = 0, totalSteps = outboundChunks))
                return metadata + statusWordBytes(SW_OK)
            }

            if (cla != CLA_QUIZRADAR) {
                return statusWordBytes(SW_INS_NOT_SUPPORTED)
            }

            return when (ins) {
                INS_READ_CHUNK -> handleReadChunk((p1 shl 8) or p2)
                INS_BEGIN_PUSH -> handleBeginPush(apdu)
                INS_PUSH_CHUNK -> handlePushChunk((p1 shl 8) or p2, apdu)
                INS_COMMIT_PUSH -> handleCommitPush()
                else -> statusWordBytes(SW_INS_NOT_SUPPORTED)
            }
        }

        private fun handleReadChunk(chunkIndex: Int): ByteArray {
            if (chunkIndex < 0 || chunkIndex >= outboundChunks) {
                return statusWordBytes(SW_BAD_PARAM)
            }
            val start = chunkIndex * CHUNK_SIZE
            val end = minOf(start + CHUNK_SIZE, outboundCompressed.size)
            val slice = outboundCompressed.copyOfRange(start, end)
            onProgress(
                TransferProgress(
                    phase = "Sending schedule",
                    completedSteps = chunkIndex + 1,
                    totalSteps = outboundChunks,
                ),
            )
            return slice + statusWordBytes(SW_OK)
        }

        private fun handleBeginPush(apdu: ByteArray): ByteArray {
            if (apdu.size < 5) return statusWordBytes(SW_WRONG_LENGTH)
            val lc = apdu[4].toInt() and 0xFF
            if (lc != 8 || apdu.size < 5 + 8) return statusWordBytes(SW_WRONG_LENGTH)
            val buf = ByteBuffer.wrap(apdu, 5, 8).order(ByteOrder.BIG_ENDIAN)
            val totalBytes = buf.getInt()
            val expectedCrc = buf.getInt().toLong() and 0xFFFFFFFFL
            if (totalBytes <= 0 || totalBytes > MAX_NFC_COMPRESSED_BYTES) {
                return statusWordBytes(SW_BAD_PARAM)
            }
            val chunkTotal = chunkCountForSize(totalBytes)
            if (chunkTotal !in 1..0xFFFF) {
                return statusWordBytes(SW_BAD_PARAM)
            }
            inboundBuffer = ByteArray(totalBytes)
            inboundExpectedCrc = expectedCrc
            inboundReceivedChunks = BooleanArray(chunkTotal)
            pushCommitted = false
            onProgress(TransferProgress(phase = "Receiving peer data", completedSteps = 0, totalSteps = chunkTotal))
            return statusWordBytes(SW_OK)
        }

        private fun handlePushChunk(
            chunkIndex: Int,
            apdu: ByteArray,
        ): ByteArray {
            val target = inboundBuffer ?: return statusWordBytes(SW_NOT_READY)
            if (apdu.size < 5) return statusWordBytes(SW_WRONG_LENGTH)
            val lc = apdu[4].toInt() and 0xFF
            if (lc == 0 || apdu.size < 5 + lc) return statusWordBytes(SW_WRONG_LENGTH)
            val start = chunkIndex * CHUNK_SIZE
            if (chunkIndex < 0 || chunkIndex >= inboundReceivedChunks.size || start >= target.size) {
                return statusWordBytes(SW_BAD_PARAM)
            }
            val expectedLen = minOf(CHUNK_SIZE, target.size - start)
            if (lc != expectedLen) return statusWordBytes(SW_WRONG_LENGTH)
            System.arraycopy(apdu, 5, target, start, lc)
            inboundReceivedChunks[chunkIndex] = true
            val receivedCount = inboundReceivedChunks.count { it }
            onProgress(
                TransferProgress(
                    phase = "Receiving peer data",
                    completedSteps = receivedCount,
                    totalSteps = inboundReceivedChunks.size,
                ),
            )
            return statusWordBytes(SW_OK)
        }

        private fun handleCommitPush(): ByteArray {
            val target = inboundBuffer ?: return statusWordBytes(SW_NOT_READY)
            if (!inboundReceivedChunks.all { it }) {
                return statusWordBytes(SW_BAD_PARAM)
            }
            val actualCrc = crc32(target)
            if (actualCrc != inboundExpectedCrc) {
                return statusWordBytes(SW_CHECKSUM_ERR)
            }
            if (!pushCommitted) {
                pushCommitted = true
                onPeerPayloadReceived(target.copyOf())
            }
            return statusWordBytes(SW_OK)
        }
    }

    /**
     * Foreground Reader exchange driver: selects QuizRadar AID, pulls host payload,
     * verifies CRC-32, then pushes receiver payload back so both devices merge.
     */
    object NfcReaderExchange {
        fun run(
            transceive: (ByteArray) -> ByteArray,
            localCompressedPayload: ByteArray?,
            onProgress: (TransferProgress) -> Unit = {},
        ): NfcExchangeOutput {
            val selectResp = transceive(buildSelectAidApdu())
            val selectSw = extractStatusWord(selectResp)
            if (selectSw == SW_NOT_READY) {
                throw IllegalStateException("Other phone is not actively hosting NFC Tap-to-Sync right now.")
            }
            if (selectSw != SW_OK) {
                throw IllegalStateException("NFC handshake rejected (status 0x${selectSw.toString(16)}).")
            }
            val meta = responseData(selectResp)
            if (meta.size < 14 || !meta.copyOfRange(0, 4).contentEquals(HEADER_MAGIC)) {
                throw IllegalStateException("Not a valid QuizRadar NFC sync session.")
            }
            val headerBuf = ByteBuffer.wrap(meta, 4, 10).order(ByteOrder.BIG_ENDIAN)
            val peerTotalBytes = headerBuf.getInt()
            val peerExpectedCrc = headerBuf.getInt().toLong() and 0xFFFFFFFFL
            val peerChunkSize = headerBuf.getShort().toInt() and 0xFFFF
            if (peerTotalBytes <= 0 || peerTotalBytes > MAX_NFC_COMPRESSED_BYTES || peerChunkSize !in 1..CHUNK_SIZE) {
                throw IllegalStateException("Unsupported NFC payload size ($peerTotalBytes bytes).")
            }

            val pullChunks = chunkCountForSize(peerTotalBytes, peerChunkSize)
            if (pullChunks !in 1..0xFFFF) {
                throw IllegalStateException("Unsupported NFC chunk count ($pullChunks).")
            }
            val received = ByteArray(peerTotalBytes)
            for (idx in 0 until pullChunks) {
                val resp = transceive(buildReadChunkApdu(idx))
                val sw = extractStatusWord(resp)
                if (sw != SW_OK) {
                    throw IllegalStateException("NFC read aborted at chunk $idx (0x${sw.toString(16)}).")
                }
                val chunk = responseData(resp)
                val offset = idx * peerChunkSize
                val expectedLen = minOf(peerChunkSize, peerTotalBytes - offset)
                if (chunk.size != expectedLen) {
                    throw IllegalStateException("NFC chunk $idx size mismatch (${chunk.size} vs $expectedLen).")
                }
                System.arraycopy(chunk, 0, received, offset, chunk.size)
                onProgress(
                    TransferProgress(
                        phase = "Receiving schedule",
                        completedSteps = idx + 1,
                        totalSteps = pullChunks,
                    ),
                )
            }

            val actualCrc = crc32(received)
            if (actualCrc != peerExpectedCrc) {
                throw IllegalStateException("NFC checksum mismatch while receiving data — keep phones steady and retry.")
            }

            var pushAccepted = false
            if (localCompressedPayload != null && localCompressedPayload.isNotEmpty()) {
                if (localCompressedPayload.size > MAX_NFC_COMPRESSED_BYTES) {
                    throw IllegalStateException("Local compressed sync payload exceeds 512 KB NFC limit.")
                }
                val localCrc = crc32(localCompressedPayload)
                val beginResp = transceive(buildBeginPushApdu(localCompressedPayload.size, localCrc))
                val beginSw = extractStatusWord(beginResp)
                if (beginSw != SW_OK) {
                    throw IllegalStateException("Host declined incoming NFC push (0x${beginSw.toString(16)}).")
                }

                val pushChunks = chunkCountForSize(localCompressedPayload.size, CHUNK_SIZE)
                for (idx in 0 until pushChunks) {
                    val offset = idx * CHUNK_SIZE
                    val end = minOf(offset + CHUNK_SIZE, localCompressedPayload.size)
                    val slice = localCompressedPayload.copyOfRange(offset, end)
                    val pushResp = transceive(buildPushChunkApdu(idx, slice))
                    val pushSw = extractStatusWord(pushResp)
                    if (pushSw != SW_OK) {
                        throw IllegalStateException("NFC send failed at chunk $idx (0x${pushSw.toString(16)}).")
                    }
                    onProgress(
                        TransferProgress(
                            phase = "Sending schedule back",
                            completedSteps = idx + 1,
                            totalSteps = pushChunks,
                        ),
                    )
                }

                val commitResp = transceive(buildCommitPushApdu())
                val commitSw = extractStatusWord(commitResp)
                if (commitSw != SW_OK) {
                    throw IllegalStateException("Host failed checksum verification (0x${commitSw.toString(16)}).")
                }
                pushAccepted = true
            }

            return NfcExchangeOutput(
                peerCompressedPayload = received,
                pushAccepted = pushAccepted,
            )
        }
    }
}
