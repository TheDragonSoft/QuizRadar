package com.quizradar.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native Android offline OCR bridge powered by bundled Google ML Kit Latin
 * Text Recognition (API 30+ `ImageDecoder` for automatic EXIF orientation and
 * HEIC/WebP/PNG/JPEG decoding, native rotate-then-crop before scaling, 2-pass
 * preprocessing, normalized 2D word boxes, and structured error diagnostics).
 */
class AndroidOcrBridge(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.quizradar.app/ocr"
        private const val TAG = "QuizRadarOcr"
        private const val MAX_INPUT_BYTES = 15 * 1024 * 1024
        private const val MAX_DECODE_DIM = 3600
        private const val PASS1_MAX_DIM = 3200
        private const val PASS2_MAX_DIM = 3600
        private const val MIN_CROP_PX = 32
        private const val MIN_CROP_FRAC = 0.05
        private const val PASS_TIMEOUT_SEC = 14L
    }

    private data class CropSpec(val left: Double, val top: Double, val right: Double, val bottom: Double)
    private data class PassOutput(val rows: List<String>, val boxes: List<Map<String, Any>>)
    private data class WordBox(val x: Float, val y: Float, val w: Float, val h: Float, val cy: Float, val text: String)

    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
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
        if (disposed) {
            result.success(errorPayload("disposed"))
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty()) {
            result.success(errorPayload("invalid_input"))
            return
        }
        if (bytes.size > MAX_INPUT_BYTES) {
            result.success(errorPayload("too_large"))
            return
        }
        val quarterTurns = ((call.argument<Int>("quarterTurns") ?: 0) % 4 + 4) % 4
        val crop = parseCrop(call.argument<Map<*, *>>("crop"))

        try {
            executor.execute {
                val payload = try {
                    runMultiPass(bytes, quarterTurns, crop)
                } catch (e: TimeoutException) {
                    Log.w(TAG, "OCR timed out: ${e.javaClass.simpleName}")
                    errorPayload("timeout")
                } catch (e: OutOfMemoryError) {
                    Log.w(TAG, "OCR out of memory")
                    errorPayload("decode_failed")
                } catch (e: Throwable) {
                    Log.w(TAG, "OCR failed: ${e.javaClass.simpleName}")
                    errorPayload("ocr_failed")
                }
                mainHandler.post {
                    if (!disposed) {
                        result.success(payload)
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            result.success(errorPayload("disposed"))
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

    private fun errorPayload(code: String): Map<String, Any> = mapOf(
        "ok" to false,
        "errorCode" to code,
        "passes" to emptyList<List<String>>(),
        "boxPasses" to emptyList<List<Map<String, Any>>>(),
    )

    private fun parseCrop(raw: Map<*, *>?): CropSpec? {
        if (raw == null) return null
        val l = (raw["left"] as? Number)?.toDouble() ?: return null
        val t = (raw["top"] as? Number)?.toDouble() ?: return null
        val r = (raw["right"] as? Number)?.toDouble() ?: return null
        val b = (raw["bottom"] as? Number)?.toDouble() ?: return null
        val cl = l.coerceIn(0.0, 1.0 - MIN_CROP_FRAC)
        val ct = t.coerceIn(0.0, 1.0 - MIN_CROP_FRAC)
        val cr = r.coerceIn(cl + MIN_CROP_FRAC, 1.0)
        val cb = b.coerceIn(ct + MIN_CROP_FRAC, 1.0)
        if (cl <= 0.005 && ct <= 0.005 && cr >= 0.995 && cb >= 0.995) return null
        return CropSpec(cl, ct, cr, cb)
    }

    private fun runMultiPass(bytes: ByteArray, quarterTurns: Int, crop: CropSpec?): Map<String, Any> {
        val decoded = decodeBitmap(bytes) ?: return errorPayload("decode_failed")
        val prepared = try {
            applyTransform(decoded, quarterTurns, crop)
        } catch (t: Throwable) {
            decoded.recycle()
            throw t
        }
        if (prepared !== decoded) decoded.recycle()
        try {
            val isDark = detectDarkTheme(prepared)
            val baseScale = when {
                prepared.width < 1200 -> 3f
                prepared.width < 1800 -> 2f
                else -> 1f
            }

            val rowPasses = mutableListOf<List<String>>()
            val boxPasses = mutableListOf<List<Map<String, Any>>>()

            val p1 = runPass(prepared, baseScale, PASS1_MAX_DIM, invert = isDark, contrastGray = false)
            if (p1.rows.isNotEmpty() || p1.boxes.isNotEmpty()) {
                rowPasses.add(p1.rows)
                boxPasses.add(p1.boxes)
            }

            val hiScale = when {
                prepared.width < 1200 -> 4f
                prepared.width < 1800 -> 3f
                else -> 2f
            }
            val p2 = runPass(prepared, hiScale, PASS2_MAX_DIM, invert = isDark, contrastGray = true)
            if (p2.rows.isNotEmpty() || p2.boxes.isNotEmpty()) {
                rowPasses.add(p2.rows)
                boxPasses.add(p2.boxes)
            }

            return mapOf(
                "ok" to true,
                "passes" to rowPasses,
                "boxPasses" to boxPasses,
            )
        } finally {
            prepared.recycle()
        }
    }

    private fun decodeBitmap(bytes: ByteArray): Bitmap? {
        try {
            val source = ImageDecoder.createSource(ByteBuffer.wrap(bytes))
            return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val w = info.size.width
                val h = info.size.height
                val maxSide = max(w, h)
                if (maxSide > MAX_DECODE_DIM) {
                    val scale = MAX_DECODE_DIM.toFloat() / maxSide.toFloat()
                    decoder.setTargetSize(
                        max(1, (w * scale).roundToInt()),
                        max(1, (h * scale).roundToInt()),
                    )
                }
            }
        } catch (e: Throwable) {
            Log.w(TAG, "ImageDecoder fallback: ${e.javaClass.simpleName}")
        }
        return decodeBitmapFactoryFallback(bytes)
    }

    private fun decodeBitmapFactoryFallback(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        var w = bounds.outWidth
        var h = bounds.outHeight
        while (max(w, h) > MAX_DECODE_DIM) {
            sample *= 2; w /= 2; h /= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    }

    private fun applyTransform(src: Bitmap, quarterTurns: Int, crop: CropSpec?): Bitmap {
        var cur = src
        if (quarterTurns != 0) {
            val matrix = Matrix().apply { postRotate(quarterTurns * 90f) }
            val rotated = Bitmap.createBitmap(cur, 0, 0, cur.width, cur.height, matrix, true)
            cur = rotated
        }
        if (crop == null) return cur
        val x = (crop.left * cur.width).roundToInt().coerceIn(0, max(0, cur.width - 1))
        val y = (crop.top * cur.height).roundToInt().coerceIn(0, max(0, cur.height - 1))
        val r = (crop.right * cur.width).roundToInt().coerceIn(x + 1, cur.width)
        val b = (crop.bottom * cur.height).roundToInt().coerceIn(y + 1, cur.height)
        val cw = r - x
        val ch = b - y
        if (cw < MIN_CROP_PX || ch < MIN_CROP_PX) return cur
        val cropped = try {
            Bitmap.createBitmap(cur, x, y, cw, ch)
        } catch (t: Throwable) {
            if (cur !== src) cur.recycle()
            throw t
        }
        if (cur !== src) cur.recycle()
        return cropped
    }

    private fun detectDarkTheme(src: Bitmap): Boolean {
        val yStep = max(1, src.height / 40)
        val xStep = max(1, src.width / 40)
        var lumSum = 0.0
        var samples = 0
        var y = 0
        while (y < src.height) {
            var x = 0
            while (x < src.width) {
                val px = src.getPixel(x, y)
                lumSum += 0.299 * Color.red(px) + 0.587 * Color.green(px) + 0.114 * Color.blue(px)
                samples++
                x += xStep
            }
            y += yStep
        }
        return samples > 0 && (lumSum / samples) < 115.0
    }

    private fun runPass(
        src: Bitmap,
        requestedScale: Float,
        maxDim: Int,
        invert: Boolean,
        contrastGray: Boolean,
    ): PassOutput {
        val maxSrc = max(src.width, src.height).toFloat()
        val effectiveScale = min(requestedScale, maxDim / maxSrc).coerceAtLeast(1f)
        val outW = max(1, (src.width * effectiveScale).roundToInt())
        val outH = max(1, (src.height * effectiveScale).roundToInt())

        val dst = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        var timedOut = false
        try {
            val canvas = Canvas(dst)
            val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
            buildColorMatrix(invert, contrastGray)?.let {
                paint.colorFilter = ColorMatrixColorFilter(it)
            }
            canvas.drawBitmap(src, Rect(0, 0, src.width, src.height), Rect(0, 0, outW, outH), paint)

            val image = InputImage.fromBitmap(dst, 0)
            val visionText = Tasks.await(
                recognizerLazy.value.process(image),
                PASS_TIMEOUT_SEC,
                TimeUnit.SECONDS,
            )
            return extractPassOutput(visionText, outW.toFloat(), outH.toFloat(), effectiveScale)
        } catch (e: TimeoutException) {
            timedOut = true
            throw e
        } finally {
            if (!timedOut) {
                dst.recycle()
            }
        }
    }

    private fun buildColorMatrix(invert: Boolean, contrastGray: Boolean): ColorMatrix? {
        if (!invert && !contrastGray) return null
        if (contrastGray) {
            val gain = 1.6f
            val bias = -0.3f
            val sign = if (invert) -1f else 1f
            val r = sign * 0.299f * gain
            val g = sign * 0.587f * gain
            val b = sign * 0.114f * gain
            val off = (if (invert) (gain + bias) else bias) * 255f
            return ColorMatrix(
                floatArrayOf(
                    r, g, b, 0f, off,
                    r, g, b, 0f, off,
                    r, g, b, 0f, off,
                    0f, 0f, 0f, 1f, 0f,
                ),
            )
        }
        return ColorMatrix(
            floatArrayOf(
                -1f, 0f, 0f, 0f, 255f,
                0f, -1f, 0f, 0f, 255f,
                0f, 0f, -1f, 0f, 255f,
                0f, 0f, 0f, 1f, 0f,
            ),
        )
    }

    private fun extractPassOutput(
        visionText: Text,
        imgW: Float,
        imgH: Float,
        scale: Float,
    ): PassOutput {
        val words = mutableListOf<WordBox>()
        val normBoxes = mutableListOf<Map<String, Any>>()
        for (block in visionText.textBlocks) {
            for (line in block.lines) {
                for (el in line.elements) {
                    val box = el.boundingBox ?: continue
                    val txt = el.text.trim()
                    if (txt.isEmpty()) continue
                    val left = box.left.toFloat()
                    val top = box.top.toFloat()
                    val bw = box.width().toFloat()
                    val bh = box.height().toFloat()
                    words.add(WordBox(left, top, bw, bh, box.centerY().toFloat(), txt))
                    normBoxes.add(
                        mapOf(
                            "x" to (left / imgW).coerceIn(0f, 1f).toDouble(),
                            "y" to (top / imgH).coerceIn(0f, 1f).toDouble(),
                            "w" to (bw / imgW).coerceIn(0f, 1f).toDouble(),
                            "h" to (bh / imgH).coerceIn(0f, 1f).toDouble(),
                            "t" to txt,
                        ),
                    )
                }
            }
        }
        if (words.isEmpty()) return PassOutput(emptyList(), emptyList())

        val sortedHeights = words.map { it.h }.sorted()
        val medianH = sortedHeights[sortedHeights.size / 2]
        val yTol = max(6f * scale, medianH * 0.55f)

        words.sortWith(compareBy<WordBox> { it.cy }.thenBy { it.x })
        val rows = mutableListOf<String>()
        val current = mutableListOf<WordBox>()
        var anchorY = words.first().cy

        for (w in words) {
            if (current.isEmpty() || abs(w.cy - anchorY) <= yTol) {
                if (current.isEmpty()) anchorY = w.cy
                current.add(w)
            } else {
                rows.add(current.sortedBy { it.x }.joinToString(" ") { it.text })
                current.clear()
                anchorY = w.cy
                current.add(w)
            }
        }
        if (current.isNotEmpty()) {
            rows.add(current.sortedBy { it.x }.joinToString(" ") { it.text })
        }
        return PassOutput(rows, normBoxes)
    }
}
