package com.quizradar.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Handles Android Share Sheet (`ACTION_SEND` for image MIME types) intents
 * cleanly across both cold starts (`consumeInitialShare`) and warm starts
 * (`onSharedImage` push), with a hard 15 MB memory cap and magic-byte/MIME
 * validation.
 */
class ShareIntentBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.quizradar.app/share"
        private const val MAX_BYTES = 15 * 1024 * 1024
        private const val INITIAL_BUFFER_BYTES = 8192
        private val ALLOWED_MIMES = setOf("image/png", "image/jpeg", "image/webp")
        private val UNSAFE_FILENAME_REGEX = Regex("""[\\/:*?"<>|]""")
    }

    private data class SharedFileMeta(
        val displayName: String?,
        val sizeBytes: Long?,
    )

    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()

    @Volatile
    private var disposed = false
    private var dartReady = false
    private var pendingPayload: Map<String, Any>? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "consumeInitialShare" -> {
                dartReady = true
                val payload = pendingPayload
                pendingPayload = null
                result.success(payload)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Inspects [intent] for `ACTION_SEND` image shares. Returns true if it was
     * a share intent and clears the consumed extra/action so `onResume` never
     * replays it.
     */
    fun handleIntent(intent: Intent?): Boolean {
        if (intent == null || intent.action != Intent.ACTION_SEND) return false
        val uri = extractStreamUri(intent)
        // Clear immediately so configuration changes or onResume never replay it.
        intent.action = Intent.ACTION_MAIN
        intent.removeExtra(Intent.EXTRA_STREAM)

        if (uri == null) {
            deliver(mapOf("error" to "read_failed"))
            return true
        }
        if (disposed) return true

        try {
            executor.execute {
                val payload = readSharedImage(uri)
                mainHandler.post {
                    if (!disposed) deliver(payload)
                }
            }
        } catch (_: RejectedExecutionException) {
        }
        return true
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        executor.shutdownNow()
    }

    private fun deliver(payload: Map<String, Any>) {
        if (dartReady) {
            channel.invokeMethod("onSharedImage", payload)
        } else {
            pendingPayload = payload
        }
    }

    @Suppress("DEPRECATION")
    private fun extractStreamUri(intent: Intent): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
    }

    private fun readSharedImage(uri: Uri): Map<String, Any> {
        return try {
            val resolver = context.contentResolver
            val meta = queryFileMeta(uri)
            val knownSize = meta.sizeBytes
            if (knownSize != null && knownSize > MAX_BYTES) {
                return mapOf("error" to "too_large")
            }

            val stream = resolver.openInputStream(uri)
                ?: return mapOf("error" to "read_failed")

            val initialCapacity = if (knownSize != null) {
                knownSize.toInt().coerceIn(INITIAL_BUFFER_BYTES, MAX_BYTES)
            } else {
                INITIAL_BUFFER_BYTES
            }
            val out = ByteArrayOutputStream(initialCapacity)
            stream.use { input ->
                val buf = ByteArray(16 * 1024)
                var total = 0
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    total += n
                    if (total > MAX_BYTES) {
                        return mapOf("error" to "too_large")
                    }
                    out.write(buf, 0, n)
                }
            }
            val bytes = out.toByteArray()
            if (bytes.isEmpty()) return mapOf("error" to "read_failed")

            val sniffedMime = sniffImageMime(bytes)
            if (sniffedMime == null || sniffedMime !in ALLOWED_MIMES) {
                return mapOf("error" to "unsupported_mime")
            }

            val filename = resolveSafeFilename(meta.displayName, sniffedMime)
            mapOf(
                "bytes" to bytes,
                "mimeType" to sniffedMime,
                "filename" to filename,
            )
        } catch (_: SecurityException) {
            mapOf("error" to "read_failed")
        } catch (_: Throwable) {
            mapOf("error" to "read_failed")
        }
    }

    private fun queryFileMeta(uri: Uri): SharedFileMeta {
        try {
            context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    val rawName = if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        cursor.getString(nameIdx)?.trim()
                    } else {
                        null
                    }
                    val size = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        cursor.getLong(sizeIdx).takeIf { it >= 0L }
                    } else {
                        null
                    }
                    return SharedFileMeta(displayName = rawName, sizeBytes = size)
                }
            }
        } catch (_: Throwable) {
        }
        return SharedFileMeta(displayName = null, sizeBytes = null)
    }

    private fun sniffImageMime(bytes: ByteArray): String? {
        if (bytes.size >= 8 &&
            bytes[0] == 0x89.toByte() &&
            bytes[1] == 0x50.toByte() &&
            bytes[2] == 0x4E.toByte() &&
            bytes[3] == 0x47.toByte()
        ) {
            return "image/png"
        }
        if (bytes.size >= 3 &&
            bytes[0] == 0xFF.toByte() &&
            bytes[1] == 0xD8.toByte() &&
            bytes[2] == 0xFF.toByte()
        ) {
            return "image/jpeg"
        }
        if (bytes.size >= 12 &&
            bytes[0] == 'R'.code.toByte() &&
            bytes[1] == 'I'.code.toByte() &&
            bytes[2] == 'F'.code.toByte() &&
            bytes[3] == 'F'.code.toByte() &&
            bytes[8] == 'W'.code.toByte() &&
            bytes[9] == 'E'.code.toByte() &&
            bytes[10] == 'B'.code.toByte() &&
            bytes[11] == 'P'.code.toByte()
        ) {
            return "image/webp"
        }
        return null
    }

    private fun resolveSafeFilename(rawDisplayName: String?, mimeType: String): String {
        val fallbackExt = when (mimeType) {
            "image/png" -> "png"
            "image/webp" -> "webp"
            else -> "jpg"
        }
        val raw = rawDisplayName?.trim().orEmpty()
        if (raw.isNotEmpty()) {
            val clean = raw.replace(UNSAFE_FILENAME_REGEX, "_").take(80)
            if (clean.isNotEmpty()) return clean
        }
        return "shared_timetable.$fallbackExt"
    }
}
