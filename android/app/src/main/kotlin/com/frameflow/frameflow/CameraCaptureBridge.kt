package com.frameflow.frameflow

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraConstrainedHighSpeedCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.MediaMetadataRetriever
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Range
import android.util.Size
import android.view.Surface
import android.view.TextureView
import android.view.View
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File

/**
 * Camera2 high-speed capture bridge supporting 720p@240, 1080p@120/240, and 4K@60.
 */
class CameraCaptureBridge(private val activity: Activity) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var backgroundThread: HandlerThread? = null
    private var backgroundHandler: Handler? = null

    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var mediaRecorder: MediaRecorder? = null
    private var previewTextureView: TextureView? = null
    private var outputFile: File? = null
    private var isRecording = false

    private var configuredWidth = 1920
    private var configuredHeight = 1080
    private var configuredFps = 240

    fun createPreviewFactory(): PlatformViewFactory {
        return object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                val textureView = TextureView(context)
                previewTextureView = textureView
                textureView.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                    override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
                        if (hasCameraPermission() && cameraDevice == null) {
                            openCameraAndPreview(configuredWidth, configuredHeight, configuredFps, null)
                        }
                    }
                    override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {}
                    override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean = true
                    override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {}
                }
                return object : PlatformView {
                    override fun getView(): View = textureView
                    override fun dispose() {
                        if (previewTextureView === textureView) {
                            previewTextureView = null
                        }
                    }
                }
            }
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "configure" -> {
                val width = call.argument<Int>("width") ?: 1920
                val height = call.argument<Int>("height") ?: 1080
                val fps = call.argument<Int>("fps") ?: 240
                configure(width, height, fps, result)
            }
            "supportedFormats" -> {
                result.success(querySupportedFormats())
            }
            "start" -> {
                val width = call.argument<Int>("width") ?: configuredWidth
                val height = call.argument<Int>("height") ?: configuredHeight
                val fps = call.argument<Int>("fps") ?: configuredFps
                startRecording(width, height, fps, result)
            }
            "finish" -> {
                stopRecording(result)
            }
            "dispose" -> {
                closeCamera()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun hasCameraPermission(): Boolean {
        return ActivityCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun hasAudioPermission(): Boolean {
        return ActivityCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermissions() {
        val perms = mutableListOf<String>()
        if (!hasCameraPermission()) perms.add(Manifest.permission.CAMERA)
        if (!hasAudioPermission()) perms.add(Manifest.permission.RECORD_AUDIO)
        if (perms.isNotEmpty()) {
            ActivityCompat.requestPermissions(activity, perms.toTypedArray(), 4102)
        }
    }

    private fun startBackgroundThread() {
        if (backgroundThread != null) return
        backgroundThread = HandlerThread("FrameFlowCamera").also { it.start() }
        backgroundHandler = Handler(backgroundThread!!.looper)
    }

    private fun backCameraId(): String? {
        val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        for (id in manager.cameraIdList) {
            val chars = manager.getCameraCharacteristics(id)
            val facing = chars.get(CameraCharacteristics.LENS_FACING)
            if (facing == CameraCharacteristics.LENS_FACING_BACK) return id
        }
        return manager.cameraIdList.firstOrNull()
    }

    private fun querySupportedFormats(): List<String> {
        val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val cameraId = backCameraId() ?: return emptyList()
        val chars = manager.getCameraCharacteristics(cameraId)
        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return emptyList()
        val supported = mutableListOf<String>()

        fun supportsHighSpeed(w: Int, h: Int, fps: Int): Boolean {
            val size = Size(w, h)
            if (map.highSpeedVideoSizes?.contains(size) != true) return false
            val ranges = map.getHighSpeedVideoFpsRangesFor(size) ?: return false
            return ranges.any { it.upper >= fps }
        }

        if (supportsHighSpeed(1280, 720, 240)) supported.add("720p240")
        if (supportsHighSpeed(1920, 1080, 120)) supported.add("1080p120")
        if (supportsHighSpeed(1920, 1080, 240)) supported.add("1080p240")

        val videoSizes = map.getOutputSizes(MediaRecorder::class.java)
        val fpsRanges = chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
        if (videoSizes?.any { it.width == 3840 && it.height == 2160 } == true &&
            fpsRanges?.any { it.upper >= 60 } == true
        ) {
            supported.add("4k60")
        }
        return supported
    }

    private fun configure(width: Int, height: Int, fps: Int, result: MethodChannel.Result) {
        if (!hasCameraPermission()) {
            requestPermissions()
            result.error("CAMERA_DENIED", "Camera permission is required.", null)
            return
        }
        configuredWidth = width
        configuredHeight = height
        configuredFps = fps
        openCameraAndPreview(width, height, fps, result)
    }

    @SuppressLint("MissingPermission")
    private fun openCameraAndPreview(
        width: Int,
        height: Int,
        fps: Int,
        result: MethodChannel.Result?
    ) {
        startBackgroundThread()
        val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val cameraId = backCameraId()
        if (cameraId == null) {
            result?.error("NO_CAMERA", "No camera device available.", null)
            return
        }
        if (cameraDevice != null) {
            startPreviewSession(width, height, fps)
            result?.success(null)
            return
        }
        manager.openCamera(
            cameraId,
            object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    cameraDevice = camera
                    startPreviewSession(width, height, fps)
                    mainHandler.post { result?.success(null) }
                }
                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    cameraDevice = null
                }
                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    cameraDevice = null
                    mainHandler.post {
                        result?.error("CAMERA_ERROR", "Camera open error ($error).", null)
                    }
                }
            },
            backgroundHandler
        )
    }

    private fun startPreviewSession(width: Int, height: Int, fps: Int) {
        val device = cameraDevice ?: return
        val texture = previewTextureView?.surfaceTexture ?: return
        texture.setDefaultBufferSize(width, height)
        val previewSurface = Surface(texture)
        captureSession?.close()
        captureSession = null
        @Suppress("DEPRECATION")
        device.createCaptureSession(
            listOf(previewSurface),
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    captureSession = session
                    val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                        addTarget(previewSurface)
                    }
                    session.setRepeatingRequest(builder.build(), null, backgroundHandler)
                }
                override fun onConfigureFailed(session: CameraCaptureSession) {}
            },
            backgroundHandler
        )
    }

    private fun startRecording(width: Int, height: Int, fps: Int, result: MethodChannel.Result) {
        if (!hasCameraPermission()) {
            requestPermissions()
            result.error("CAMERA_DENIED", "Camera permission is required.", null)
            return
        }
        configuredWidth = width
        configuredHeight = height
        configuredFps = fps

        val beginRecord: () -> Unit = {
            try {
                val device = cameraDevice
                    ?: throw IllegalStateException("Camera is not opened.")
                val captureDir = File(activity.cacheDir, "frameflow-capture").apply { mkdirs() }
                val file = File(captureDir, "master_${System.currentTimeMillis()}.mp4")
                outputFile = file

                val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    MediaRecorder(activity)
                } else {
                    @Suppress("DEPRECATION")
                    MediaRecorder()
                }
                val highSpeed = fps >= 120
                if (!highSpeed && hasAudioPermission()) {
                    recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
                }
                recorder.setVideoSource(MediaRecorder.VideoSource.SURFACE)
                recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                recorder.setOutputFile(file.absolutePath)
                recorder.setVideoEncodingBitRate(if (width >= 3840) 40_000_000 else 20_000_000)
                recorder.setVideoFrameRate(fps)
                recorder.setCaptureRate(fps.toDouble())
                recorder.setVideoSize(width, height)
                recorder.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
                if (!highSpeed && hasAudioPermission()) {
                    recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                    recorder.setAudioSamplingRate(48000)
                    recorder.setAudioEncodingBitRate(160000)
                }
                recorder.prepare()
                mediaRecorder = recorder

                val surfaces = mutableListOf<Surface>()
                val previewTexture = previewTextureView?.surfaceTexture
                val previewSurface = if (previewTexture != null) {
                    previewTexture.setDefaultBufferSize(width, height)
                    Surface(previewTexture).also { surfaces.add(it) }
                } else {
                    null
                }
                val recordSurface = recorder.surface
                surfaces.add(recordSurface)

                captureSession?.close()
                captureSession = null

                val callback = object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        captureSession = session
                        try {
                            val reqBuilder = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                                if (previewSurface != null) addTarget(previewSurface)
                                addTarget(recordSurface)
                                set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, Range(fps, fps))
                            }
                            if (highSpeed && session is CameraConstrainedHighSpeedCaptureSession) {
                                val burst = session.createHighSpeedRequestList(reqBuilder.build())
                                session.setRepeatingBurst(burst, null, backgroundHandler)
                            } else {
                                session.setRepeatingRequest(reqBuilder.build(), null, backgroundHandler)
                            }
                            recorder.start()
                            isRecording = true
                            mainHandler.post { result.success(null) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.error("CAMERA_START_ERROR", e.localizedMessage, null)
                            }
                        }
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        mainHandler.post {
                            result.error(
                                "CAMERA_CONFIG_ERROR",
                                "Failed to configure ${width}x${height} at $fps fps.",
                                null
                            )
                        }
                    }
                }

                @Suppress("DEPRECATION")
                if (highSpeed) {
                    device.createConstrainedHighSpeedCaptureSession(surfaces, callback, backgroundHandler)
                } else {
                    device.createCaptureSession(surfaces, callback, backgroundHandler)
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("CAMERA_START_ERROR", e.localizedMessage, null)
                }
            }
        }

        if (cameraDevice == null) {
            startBackgroundThread()
            val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraId = backCameraId()
            if (cameraId == null) {
                result.error("NO_CAMERA", "No camera device available.", null)
                return
            }
            @SuppressLint("MissingPermission")
            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        cameraDevice = camera
                        beginRecord()
                    }
                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        cameraDevice = null
                    }
                    override fun onError(camera: CameraDevice, error: Int) {
                        camera.close()
                        cameraDevice = null
                        mainHandler.post {
                            result.error("CAMERA_ERROR", "Camera open error ($error).", null)
                        }
                    }
                },
                backgroundHandler
            )
        } else {
            beginRecord()
        }
    }

    private fun stopRecording(result: MethodChannel.Result) {
        if (!isRecording) {
            result.success(null)
            return
        }
        isRecording = false
        try {
            captureSession?.stopRepeating()
            captureSession?.abortCaptures()
        } catch (_: Exception) {}

        try {
            mediaRecorder?.stop()
            mediaRecorder?.reset()
            mediaRecorder?.release()
        } catch (e: Exception) {
            mediaRecorder = null
            result.error("CAMERA_STOP_ERROR", e.localizedMessage, null)
            return
        }
        mediaRecorder = null

        val file = outputFile
        if (file == null || !file.exists()) {
            result.success(null)
            return
        }

        var durationMs = 0
        var measuredWidth = configuredWidth
        var measuredHeight = configuredHeight
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.absolutePath)
            durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull() ?: 0
            measuredWidth = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: configuredWidth
            measuredHeight = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: configuredHeight
        } catch (_: Exception) {
        } finally {
            retriever.release()
        }

        startPreviewSession(configuredWidth, configuredHeight, configuredFps)
        result.success(
            mapOf(
                "path" to file.absolutePath,
                "sourceFps" to configuredFps,
                "width" to measuredWidth,
                "height" to measuredHeight,
                "durationMs" to durationMs
            )
        )
    }

    fun closeCamera() {
        isRecording = false
        captureSession?.close()
        captureSession = null
        cameraDevice?.close()
        cameraDevice = null
        mediaRecorder?.release()
        mediaRecorder = null
        backgroundThread?.quitSafely()
        backgroundThread = null
        backgroundHandler = null
    }
}
