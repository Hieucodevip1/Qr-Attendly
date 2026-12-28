package com.example.qrattend

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * On-device OCR only, with a bundled Latin recognition model. Input files
 * never leave the handset. Render one bounded page at a time; never persist
 * recognized text or log academic information. Flutter requires explicit review.
 */
internal class TimetableDocumentChannel(
    private val context: Context,
    messenger: BinaryMessenger
) {
    private val channel = MethodChannel(messenger, "qr_attendly/timetable_document")
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val running = AtomicBoolean(false)
    private val closed = AtomicBoolean(false)

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "recognize") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val bytes = call.argument<ByteArray>("bytes")
            val type = call.argument<String>("type")
            if (closed.get() || bytes == null || bytes.isEmpty() ||
                bytes.size > MAX_BYTES || type !in setOf("pdf", "jpg", "jpeg", "png")
            ) {
                result.error("DOCUMENT_INVALID", "Invalid document.", null)
                return@setMethodCallHandler
            }
            if (!running.compareAndSet(false, true)) {
                result.error("DOCUMENT_BUSY", "Document recognition is busy.", null)
                return@setMethodCallHandler
            }
            try {
                executor.execute {
                    try {
                        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                        try {
                            val pages = if (type == "pdf") recognizePdf(bytes, recognizer)
                                else listOf(recognizeImage(bytes, type!!, recognizer))
                            main.post { if (!closed.get()) result.success(pages) }
                        } finally {
                            recognizer.close()
                        }
                    } catch (_: Exception) {
                        main.post { if (!closed.get()) result.error("DOCUMENT_READ_FAILED", "Could not recognize document.", null) }
                    } catch (_: OutOfMemoryError) {
                        main.post { if (!closed.get()) result.error("DOCUMENT_TOO_LARGE", "Document is too large.", null) }
                    } finally {
                        running.set(false)
                    }
                }
            } catch (_: java.util.concurrent.RejectedExecutionException) {
                running.set(false)
                result.error("DOCUMENT_BUSY", "Document reader is unavailable.", null)
            }
        }
    }

    private fun recognizePdf(bytes: ByteArray, recognizer: TextRecognizer): List<List<Map<String, Any>>> {
        require(bytes.size >= 5 && bytes.copyOfRange(0, 5).contentEquals("%PDF-".toByteArray()))
        val file = File.createTempFile("timetable-", ".pdf", context.cacheDir)
        try {
            file.writeBytes(bytes)
            val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            val renderer = try { PdfRenderer(descriptor) } catch (e: Exception) {
                descriptor.close()
                throw e
            }
            renderer.use { pdf ->
                require(pdf.pageCount in 1..MAX_PAGES)
                val pages = ArrayList<List<Map<String, Any>>>(pdf.pageCount)
                for (index in 0 until pdf.pageCount) {
                    check(!closed.get())
                    val bitmap = pdf.openPage(index).use { page ->
                        val size = dimensions(page.width, page.height, upscale = true)
                        Bitmap.createBitmap(size.first, size.second, Bitmap.Config.ARGB_8888).apply {
                            eraseColor(Color.WHITE)
                            page.render(this, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        }
                    }
                    pages.add(recognize(bitmap, recognizer))
                }
                return pages
            }
        } finally {
            file.delete()
        }
    }

    private fun recognizeImage(bytes: ByteArray, type: String, recognizer: TextRecognizer): List<Map<String, Any>> {
        val jpeg = bytes.size >= 3 && (bytes[0].toInt() and 255) == 255 &&
            (bytes[1].toInt() and 255) == 216 && (bytes[2].toInt() and 255) == 255
        val png = bytes.size >= 8 && bytes.copyOfRange(0, 8).contentEquals(
            byteArrayOf(137.toByte(), 80, 78, 71, 13, 10, 26, 10))
        require(if (type == "png") png else jpeg)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        require(bounds.outWidth in 1..30000 && bounds.outHeight in 1..30000)
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / sample > MAX_SIDE ||
            (bounds.outWidth.toLong() / sample) * (bounds.outHeight.toLong() / sample) > MAX_PIXELS
        ) sample *= 2
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options))
        val bitmap = orient(decoded, bytes)
        if (decoded !== bitmap) decoded.recycle()
        return recognize(bitmap, recognizer)
    }

    private fun orient(bitmap: Bitmap, bytes: ByteArray): Bitmap {
        if (Build.VERSION.SDK_INT < 24) return bitmap
        val orientation = try {
            ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        } catch (_: Exception) { ExifInterface.ORIENTATION_NORMAL }
        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { m.setRotate(90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_90 -> m.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> { m.setRotate(-90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_270 -> m.setRotate(-90f)
            else -> return bitmap
        }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, m, true)
    }

    private fun dimensions(w: Int, h: Int, upscale: Boolean): Pair<Int, Int> {
        require(w > 0 && h > 0)
        val scale = min(if (upscale) 3.5 else 1.0, min(
            MAX_SIDE.toDouble() / max(w, h),
            sqrt(MAX_PIXELS.toDouble() / (w.toDouble() * h))
        ))
        return max(1, (w * scale).roundToInt()) to max(1, (h * scale).roundToInt())
    }

    private fun recognize(bitmap: Bitmap, recognizer: TextRecognizer): List<Map<String, Any>> {
        val task = recognizer.process(InputImage.fromBitmap(bitmap, 0))
        try {
            val text = Tasks.await(task, 25, TimeUnit.SECONDS)
            return text.textBlocks.flatMap { block ->
                block.lines.mapNotNull { line ->
                    val box = line.boundingBox ?: return@mapNotNull null
                    if (line.text.isBlank()) return@mapNotNull null
                    mapOf("text" to line.text, "left" to box.left, "top" to box.top,
                        "right" to box.right, "bottom" to box.bottom)
                }
            }.also { require(it.size <= 1200) }
        } finally {
            // A timed-out task may still hold the bitmap. Let that task release
            // it on completion rather than recycling an image being processed.
            if (task.isComplete) bitmap.recycle()
            else task.addOnCompleteListener { bitmap.recycle() }
        }
    }

    fun close() {
        if (closed.compareAndSet(false, true)) {
            channel.setMethodCallHandler(null)
            executor.shutdown()
        }
    }

    private companion object {
        const val MAX_BYTES = 8 * 1024 * 1024
        const val MAX_PAGES = 8
        const val MAX_SIDE = 3400
        const val MAX_PIXELS = 5_000_000L
    }
}
