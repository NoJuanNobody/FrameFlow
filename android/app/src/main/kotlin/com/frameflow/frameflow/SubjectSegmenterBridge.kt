package com.frameflow.frameflow

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Subject-segmented background blur using Google ML Kit Subject Segmentation.
 * Fails clearly if segmentation cannot run; never falls back to a center mask.
 */
class SubjectSegmenterBridge(private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "applyBackgroundBlur") {
            result.notImplemented()
            return
        }
        val inputPath = call.argument<String>("inputPath")
        val outputPath = call.argument<String>("outputPath")
        val blurRadius = (call.argument<Double>("blurRadius") ?: 18.0).roundToInt().coerceIn(3, 40)
        if (inputPath.isNullOrEmpty() || outputPath.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "inputPath and outputPath are required.", null)
            return
        }

        executor.execute {
            try {
                processVideo(inputPath, outputPath, blurRadius)
                mainHandler.post { result.success(outputPath) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error(
                        "SEGMENTATION_FAILED",
                        e.localizedMessage ?: "ML Kit subject segmentation failed.",
                        null
                    )
                }
            }
        }
    }

    private fun processVideo(inputPath: String, outputPath: String, blurRadius: Int) {
        val options = SubjectSegmenterOptions.Builder()
            .enableForegroundConfidenceMask()
            .build()
        val segmenter = SubjectSegmentation.getClient(options)

        val retriever = MediaMetadataRetriever()
        retriever.setDataSource(inputPath)
        val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
            ?: throw IllegalStateException("Could not read input video duration.")
        val rawWidth = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            ?: throw IllegalStateException("Could not read input video width.")
        val rawHeight = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            ?: throw IllegalStateException("Could not read input video height.")
        val width = rawWidth - (rawWidth % 2)
        val height = rawHeight - (rawHeight % 2)
        val fps = 30
        val frameIntervalUs = 1_000_000L / fps
        val totalFrames = max(1, ((durationMs * fps) / 1000L).toInt())

        val outFile = File(outputPath)
        if (outFile.exists()) outFile.delete()

        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            setInteger(MediaFormat.KEY_BIT_RATE, 12_000_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }

        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()

        val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var trackIndex = -1
        var muxerStarted = false
        val bufferInfo = MediaCodec.BufferInfo()

        try {
            for (frameIdx in 0 until totalFrames) {
                val timeUs = frameIdx * frameIntervalUs
                val rawFrame = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: continue
                val frame = if (rawFrame.width != width || rawFrame.height != height) {
                    Bitmap.createScaledBitmap(rawFrame, width, height, true)
                } else {
                    rawFrame
                }

                val segResult = Tasks.await(segmenter.process(InputImage.fromBitmap(frame, 0)))
                val confidenceMask = segResult.foregroundConfidenceMask
                    ?: throw IllegalStateException("ML Kit did not produce a subject confidence mask.")
                confidenceMask.rewind()

                val composited = compositeSubjectOverBlurredBackground(frame, confidenceMask, blurRadius)
                val yuv = bitmapToNv12(composited, width, height)

                val inputIndex = codec.dequeueInputBuffer(10_000)
                if (inputIndex >= 0) {
                    val inputBuffer = codec.getInputBuffer(inputIndex)!!
                    inputBuffer.clear()
                    inputBuffer.put(yuv)
                    codec.queueInputBuffer(inputIndex, 0, yuv.size, timeUs, 0)
                }

                drainEncoder(codec, muxer, bufferInfo, false) { idx ->
                    trackIndex = idx
                    muxerStarted = true
                }
            }

            val eosIndex = codec.dequeueInputBuffer(10_000)
            if (eosIndex >= 0) {
                codec.queueInputBuffer(
                    eosIndex,
                    0,
                    0,
                    totalFrames * frameIntervalUs,
                    MediaCodec.BUFFER_FLAG_END_OF_STREAM
                )
            }
            drainEncoder(codec, muxer, bufferInfo, true) { idx ->
                trackIndex = idx
                muxerStarted = true
            }
        } finally {
            retriever.release()
            segmenter.close()
            try { codec.stop() } catch (_: Exception) {}
            codec.release()
            if (muxerStarted) {
                try { muxer.stop() } catch (_: Exception) {}
            }
            muxer.release()
        }
    }

    private fun drainEncoder(
        codec: MediaCodec,
        muxer: MediaMuxer,
        info: MediaCodec.BufferInfo,
        endOfStream: Boolean,
        onTrackAdded: (Int) -> Unit
    ) {
        var trackIndex = -1
        while (true) {
            val outIndex = codec.dequeueOutputBuffer(info, 10_000)
            if (outIndex == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!endOfStream) break
            } else if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                trackIndex = muxer.addTrack(codec.outputFormat)
                muxer.start()
                onTrackAdded(trackIndex)
            } else if (outIndex >= 0) {
                val outBuf = codec.getOutputBuffer(outIndex)!!
                if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                    info.size = 0
                }
                if (info.size > 0 && trackIndex >= 0) {
                    outBuf.position(info.offset)
                    outBuf.limit(info.offset + info.size)
                    muxer.writeSampleData(trackIndex, outBuf, info)
                }
                codec.releaseOutputBuffer(outIndex, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        }
    }

    private fun compositeSubjectOverBlurredBackground(
        source: Bitmap,
        mask: java.nio.FloatBuffer,
        radius: Int
    ): Bitmap {
        val w = source.width
        val h = source.height
        val pixels = IntArray(w * h)
        source.getPixels(pixels, 0, w, 0, 0, w, h)
        val blurred = fastBoxBlur(pixels, w, h, radius)
        val out = IntArray(w * h)
        for (i in pixels.indices) {
            val alpha = mask.get(i).coerceIn(0f, 1f)
            val inv = 1f - alpha
            val fg = pixels[i]
            val bg = blurred[i]
            val r = (Color.red(fg) * alpha + Color.red(bg) * inv).roundToInt().coerceIn(0, 255)
            val g = (Color.green(fg) * alpha + Color.green(bg) * inv).roundToInt().coerceIn(0, 255)
            val b = (Color.blue(fg) * alpha + Color.blue(bg) * inv).roundToInt().coerceIn(0, 255)
            out[i] = Color.rgb(r, g, b)
        }
        return Bitmap.createBitmap(out, w, h, Bitmap.Config.ARGB_8888)
    }

    private fun fastBoxBlur(src: IntArray, w: Int, h: Int, radius: Int): IntArray {
        val temp = IntArray(src.size)
        val dst = IntArray(src.size)
        val window = radius * 2 + 1
        for (y in 0 until h) {
            var rSum = 0; var gSum = 0; var bSum = 0
            val row = y * w
            for (x in -radius..radius) {
                val c = src[row + x.coerceIn(0, w - 1)]
                rSum += Color.red(c); gSum += Color.green(c); bSum += Color.blue(c)
            }
            for (x in 0 until w) {
                temp[row + x] = Color.rgb(rSum / window, gSum / window, bSum / window)
                val add = src[row + min(w - 1, x + radius + 1)]
                val sub = src[row + max(0, x - radius)]
                rSum += Color.red(add) - Color.red(sub)
                gSum += Color.green(add) - Color.green(sub)
                bSum += Color.blue(add) - Color.blue(sub)
            }
        }
        for (x in 0 until w) {
            var rSum = 0; var gSum = 0; var bSum = 0
            for (y in -radius..radius) {
                val c = temp[y.coerceIn(0, h - 1) * w + x]
                rSum += Color.red(c); gSum += Color.green(c); bSum += Color.blue(c)
            }
            for (y in 0 until h) {
                dst[y * w + x] = Color.rgb(rSum / window, gSum / window, bSum / window)
                val add = temp[min(h - 1, y + radius + 1) * w + x]
                val sub = temp[max(0, y - radius) * w + x]
                rSum += Color.red(add) - Color.red(sub)
                gSum += Color.green(add) - Color.green(sub)
                bSum += Color.blue(add) - Color.blue(sub)
            }
        }
        return dst
    }

    private fun bitmapToNv12(bitmap: Bitmap, w: Int, h: Int): ByteArray {
        val argb = IntArray(w * h)
        bitmap.getPixels(argb, 0, w, 0, 0, w, h)
        val yuv = ByteArray(w * h * 3 / 2)
        var yIndex = 0
        var uvIndex = w * h
        for (j in 0 until h) {
            for (i in 0 until w) {
                val c = argb[j * w + i]
                val r = Color.red(c)
                val g = Color.green(c)
                val b = Color.blue(c)
                val y = (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16).coerceIn(0, 255)
                yuv[yIndex++] = y.toByte()
                if (j % 2 == 0 && i % 2 == 0) {
                    val u = (((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128).coerceIn(0, 255)
                    val v = (((112 * r - 94 * g - 18 * b + 128) shr 8) + 128).coerceIn(0, 255)
                    yuv[uvIndex++] = u.toByte()
                    yuv[uvIndex++] = v.toByte()
                }
            }
        }
        return yuv
    }
}
