package com.frameflow.frameflow

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var cameraBridge: CameraCaptureBridge? = null
    private var segmenterBridge: SubjectSegmenterBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "begin" -> {
                        requestNotificationPermission()
                        startEncode("Creating versions", 0)
                        result.success(null)
                    }
                    "progress" -> {
                        val fraction = call.argument<Double>("fraction") ?: 0.0
                        val label = call.argument<String>("label") ?: "Creating versions"
                        val percent = (fraction * 100).toInt().coerceIn(0, 100)
                        startEncode(label, percent)
                        result.success(null)
                    }
                    "end" -> {
                        stopService(Intent(this, EncodeForegroundService::class.java))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        val camera = CameraCaptureBridge(this).also { cameraBridge = it }
        MethodChannel(messenger, CAMERA_CHANNEL)
            .setMethodCallHandler { call, result -> camera.handle(call, result) }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            CAMERA_PREVIEW_VIEW,
            camera.createPreviewFactory()
        )

        val segmenter = SubjectSegmenterBridge(applicationContext).also { segmenterBridge = it }
        MethodChannel(messenger, SEGMENTATION_CHANNEL)
            .setMethodCallHandler { call, result -> segmenter.handle(call, result) }
    }

    override fun onDestroy() {
        cameraBridge?.closeCamera()
        super.onDestroy()
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < 33) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4101)
    }

    private fun startEncode(text: String, progress: Int) {
        val intent = Intent(this, EncodeForegroundService::class.java)
            .putExtra(EncodeForegroundService.EXTRA_TEXT, text)
            .putExtra(EncodeForegroundService.EXTRA_PROGRESS, progress)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    companion object {
        private const val CHANNEL = "com.frameflow/background"
        private const val CAMERA_CHANNEL = "com.frameflow/camera"
        private const val CAMERA_PREVIEW_VIEW = "com.frameflow/camera_preview"
        private const val SEGMENTATION_CHANNEL = "com.frameflow/segmentation"
    }
}
