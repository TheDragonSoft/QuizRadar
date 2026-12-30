package com.quizradar.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native Android offline OCR bridge powered by bundled Google ML Kit Latin
 * Text Recognition. Runs a 2-pass preprocessing pipeline matching Windows OCR
 * (auto-detect dark screenshots, 3x upscale + invert, plus 4x grayscale
 * contrast stretch) off the main thread and returns row-grouped text lines.
 */
class AndroidOcrBridge(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.quizradar.app/ocr"
        private const val MAX_INPUT_BYTES = 15 * 1024 * 1024
        private const val MAX_DECODE_DIM = 2200
        private const val PASS1_MAX_DIM = 2800
        private const val PASS2_MAX_DIM = 3200
        private const val THEME_SAMPLE_SIZE = 32
        private const val CONTRAST_GAIN = 1.6f
        private const val CONTRAST_BIAS = -0.3f

        private val INVERT_MATRIX = floatArrayOf(
            -1f, 0f, 0f, 0f, 255f,
            0f, -1f, 0f, 0f, 255f,
            0f, 0f, -1f, 0f, 255f,
            0f, 0f, 0f, 1f, 0f,
        )

        private val GRAY_CONTRAST_MATRIX = floatArrayOf(
            0.299f * CONTRAST_GAIN, 0.587f * CONTRAST_GAIN, 0.114f * CONTRAST_GAIN, 0f, CONTRAST_BIAS * 255f,
            0.299f * CONTRAST_GAIN, 0.587f * CONTRAST_GAIN, 0.114f * CONTRAST_GAIN, 0f, CONTRAST_BIAS * 255f,
            0.299f * CONTRAST_GAIN, 0.587f * CONTRAST_GAIN, 0.114f * CONTRAST_GAIN, 0f, CONTRAST_BIAS * 255f,
            0f, 0f, 0f, 1f, 0f,
        )

        private val GRAY_INVERT_CONTRAST_MATRIX = floatArrayOf(
            -0.299f * CONTRAST_GAIN, -0.587f * CONTRAST_GAIN, -0.114f * CONTRAST_GAIN, 0f, (CONTRAST_GAIN + CONTRAST_BIAS) * 255f,
            -0.299f * CONTRAST_GAIN, -0.587f * CONTRAST_GAIN, -0.114f * CONTRAST_GAIN, 0f, (CONTRAST_GAIN + CONTRAST_BIAS) * 255f,
            -0.299f * CONTRAST_GAIN, -0.587f * CONTRAST_GAIN, -0.114f * CONTRAST_GAIN, 0f, (CONTRAST_GAIN + CONTRAST_BIAS) * 255f,
            0f, 0f, 0f, 1f, 0f,
        )
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val passPaint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
    private val srcRect = Rect()
    private val dstRect = Rect()
    @Volatile
    private var disposed = false
    private val recognizerLazy = lazy {
        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    }

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "extractMultiPass") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty() || bytes.size > MAX_INPUT_BYTES || disposed) {
            result.success(mapOf("passes" to emptyList<List<String>>()))
            return
        }
        try {
            executor.execute {
                val passes = try {
                    runMultiPass(bytes)
                } catch (_: Throwable) {
                    emptyList()
                }
                mainHandler.post {
                    if (!disposed) {
                        result.success(mapOf("passes" to passes))
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            result.success(mapOf("passes" to emptyList<List<String>>()))
        }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        executor.shutdownNow()
        if (recognizerLazy.isInitialized()) {
            try {
                recognizerLazy.value.close()
            } catch (_: Throwable) {
            }
        }
    }

    private fun runMultiPass(bytes: ByteArray): List<List<String>> {
        val src = decodeCappedBitmap(bytes) ?: return emptyList()
        try {
            val isDark = detectDarkTheme(src)
            val baseScale = when {
                src.width < 1200 -> 3f
                src.width < 1800 -> 2f
                else -> 1f
            }

            val passes = mutableListOf<List<String>>()
            val p1 = runPass(src, baseScale, PASS1_MAX_DIM, invert = isDark, contrastGray = false)
            if (p1.isNotEmpty()) passes.add(p1)

            if (isDark || src.width < 1400) {
                val hiScale = when {
                    src.width < 1200 -> 4f
                    src.width < 1800 -> 3f
                    else -> 2f
                }
                val p2 = runPass(src, hiScale, PASS2_MAX_DIM, invert = isDark, contrastGray = true)
                if (p2.isNotEmpty()) passes.add(p2)
            }
            return passes
        } finally {
            src.recycle()
        }
    }

    private fun decodeCappedBitmap(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        var w = bounds.outWidth
        var h = bounds.outHeight
        while (max(w, h) > MAX_DECODE_DIM) {
            sample *= 2
            w /= 2
            h /= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    }

    private fun detectDarkTheme(src: Bitmap): Boolean {
        if (src.width <= 0 || src.height <= 0) return false
        val thumb = Bitmap.createScaledBitmap(src, THEME_SAMPLE_SIZE, THEME_SAMPLE_SIZE, false)
        return try {
            val pixels = IntArray(THEME_SAMPLE_SIZE * THEME_SAMPLE_SIZE)
            thumb.getPixels(pixels, 0, THEME_SAMPLE_SIZE, 0, 0, THEME_SAMPLE_SIZE, THEME_SAMPLE_SIZE)
            val startRow = (THEME_SAMPLE_SIZE * 0.45).toInt().coerceIn(0, THEME_SAMPLE_SIZE - 1)
            val startIdx = startRow * THEME_SAMPLE_SIZE
            var lumSum = 0.0
            for (i in startIdx until pixels.size) {
                val px = pixels[i]
                lumSum += 0.299 * Color.red(px) + 0.587 * Color.green(px) + 0.114 * Color.blue(px)
            }
            val samples = pixels.size - startIdx
            samples > 0 && (lumSum / samples) < 115.0
        } finally {
            if (thumb !== src) {
                thumb.recycle()
            }
        }
    }

    private fun runPass(
        src: Bitmap,
        requestedScale: Float,
        maxDim: Int,
        invert: Boolean,
        contrastGray: Boolean,
    ): List<String> {
        val maxSrc = max(src.width, src.height).toFloat()
        val effectiveScale = min(requestedScale, maxDim / maxSrc).coerceAtLeast(1f)
        val outW = max(1, (src.width * effectiveScale).roundToInt())
        val outH = max(1, (src.height * effectiveScale).roundToInt())

        val dst = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(dst)
            passPaint.colorFilter = colorMatrixFor(invert, contrastGray)?.let {
                ColorMatrixColorFilter(it)
            }
            srcRect.set(0, 0, src.width, src.height)
            dstRect.set(0, 0, outW, outH)
            canvas.drawBitmap(src, srcRect, dstRect, passPaint)
            passPaint.colorFilter = null

            val image = InputImage.fromBitmap(dst, 0)
            val visionText = Tasks.await(recognizerLazy.value.process(image), 15, TimeUnit.SECONDS)
            return groupElementsIntoRows(visionText, effectiveScale)
        } finally {
            passPaint.colorFilter = null
            dst.recycle()
        }
    }

    private fun colorMatrixFor(invert: Boolean, contrastGray: Boolean): FloatArray? {
        return when {
            contrastGray && invert -> GRAY_INVERT_CONTRAST_MATRIX
            contrastGray -> GRAY_CONTRAST_MATRIX
            invert -> INVERT_MATRIX
            else -> null
        }
    }

    private data class WordBox(val x: Float, val y: Float, val h: Float, val text: String)

    private fun groupElementsIntoRows(
        visionText: com.google.mlkit.vision.text.Text,
        scale: Float,
    ): List<String> {
        val words = mutableListOf<WordBox>()
        for (block in visionText.textBlocks) {
            for (line in block.lines) {
                for (el in line.elements) {
                    val box = el.boundingBox ?: continue
                    val txt = el.text.trim()
                    if (txt.isEmpty()) continue
                    words.add(
                        WordBox(
                            x = box.left.toFloat(),
                            y = box.centerY().toFloat(),
                            h = box.height().toFloat(),
                            text = txt,
                        ),
                    )
                }
            }
        }
        if (words.isEmpty()) return emptyList()

        val sortedHeights = words.map { it.h }.sorted()
        val medianH = sortedHeights[sortedHeights.size / 2]
        val yTol = max(6f * scale, medianH * 0.55f)

        words.sortWith(compareBy<WordBox> { it.y }.thenBy { it.x })
        val rows = mutableListOf<String>()
        val current = mutableListOf<WordBox>()
        var anchorY = words.first().y

        for (w in words) {
            if (current.isEmpty() || abs(w.y - anchorY) <= yTol) {
                if (current.isEmpty()) anchorY = w.y
                current.add(w)
            } else {
                rows.add(current.sortedBy { it.x }.joinToString(" ") { it.text })
                current.clear()
                anchorY = w.y
                current.add(w)
            }
        }
        if (current.isNotEmpty()) {
            rows.add(current.sortedBy { it.x }.joinToString(" ") { it.text })
        }
        return rows
    }
}
