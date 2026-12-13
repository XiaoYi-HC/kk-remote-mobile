package com.kk.remote

import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.content.ContentValues
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.MediaStore
import android.provider.Settings
import android.util.Rational
import android.util.Log
import android.view.InputDevice
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.kk.remote/platform"
    private var methodChannel: MethodChannel? = null

    // 画中画小窗按远程画面真实比例显示，并支持切后台自动进入。
    private var pipAspectWidth = 9
    private var pipAspectHeight = 16
    private var pipAutoEnter = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> {
                        val feature = call.argument<String>("feature") ?: ""
                        val supported = when (feature) {
                            "pip" -> Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                            "gamepad" -> true
                            "foreground" -> true
                            "backgroundAudio" -> true
                            else -> false
                        }
                        result.success(supported)
                    }
                    "enterPictureInPicture" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                result.success(enterPictureInPictureMode(buildPipParams()))
                            } catch (error: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "setPipAspect" -> {
                        val width = call.argument<Int>("width") ?: 0
                        val height = call.argument<Int>("height") ?: 0
                        if (width > 0 && height > 0) {
                            pipAspectWidth = width
                            pipAspectHeight = height
                            applyPipParams()
                        }
                        result.success(true)
                    }
                    "setPipAutoEnter" -> {
                        pipAutoEnter = call.argument<Boolean>("enabled") ?: false
                        applyPipParams()
                        result.success(true)
                    }
                    "configureBackgroundAudio" -> result.success(true)
                    "exitPictureInPicture" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode) {
                            finishAndRemoveTask()
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    // 媒体投影与屏幕录制需要原生 MediaProjection 授权流程，当前仅保留完整调用路径。
                    "startCast", "startScreenRecording" -> result.success(false)
                    "stopCast", "stopScreenRecording" -> result.success(null)
                    "listGamepads" -> result.success(listGamepads())
                    "vibrate" -> {
                        val duration = (call.argument<Int>("durationMs") ?: 30).toLong()
                        val vibrator = getSystemService(VIBRATOR_SERVICE) as? Vibrator
                        if (vibrator == null || !vibrator.hasVibrator()) {
                            result.success(false)
                        } else {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                vibrator.vibrate(
                                    VibrationEffect.createOneShot(
                                        duration,
                                        VibrationEffect.DEFAULT_AMPLITUDE
                                    )
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                vibrator.vibrate(duration)
                            }
                            result.success(true)
                        }
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    }
                    "startForegroundService" -> {
                        val intent = Intent(this, RemoteForegroundService::class.java)
                        intent.putExtra("microphone", call.argument<Boolean>("microphone") ?: false)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    }
                    "stopForegroundService" -> {
                        stopService(Intent(this, RemoteForegroundService::class.java))
                        result.success(true)
                    }
                    "startScreenShareService" -> {
                        try {
                            val intent = Intent(this, ScreenShareService::class.java)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (error: Exception) {
                            Log.e("MainActivity", "startScreenShareService failed", error)
                            result.error(
                                "foreground_service_failed",
                                error.message ?: "无法启动屏幕共享服务",
                                null
                            )
                        }
                    }
                    "stopScreenShareService" -> {
                        stopService(Intent(this, ScreenShareService::class.java))
                        result.success(true)
                    }
                    "canUseFullScreenIntent" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                            manager.canUseFullScreenIntent()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }
                    "saveImageToGallery" -> saveImageToGallery(call.argument<String>("path"), result)
                    "installApk" -> result.success(installApk(call.argument<String>("path")))
                    "getInitialLink" -> result.success(intent?.dataString)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.dataString?.let { link ->
            methodChannel?.invokeMethod("onDeepLink", link)
        }
    }

    private fun buildPipParams(): PictureInPictureParams {
        val ratio = if (pipAspectWidth > 0 && pipAspectHeight > 0) {
            Rational(pipAspectWidth, pipAspectHeight)
        } else {
            Rational(9, 16)
        }
        val builder = PictureInPictureParams.Builder().setAspectRatio(ratio)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+ 支持系统在用户回到桌面时自动进入画中画，比手动调用更稳定。
            builder.setAutoEnterEnabled(pipAutoEnter)
            builder.setSeamlessResizeEnabled(false)
        }
        return builder.build()
    }

    /** 参数变化时刷新，确保下次进入小窗使用最新比例与自动进入策略。 */
    private fun applyPipParams() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            setPictureInPictureParams(buildPipParams())
        } catch (error: Exception) {
            Log.w("MainActivity", "applyPipParams failed", error)
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 8~11 没有 setAutoEnterEnabled，用返回桌面回调手动进入画中画。
        if (pipAutoEnter &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
            !isInPictureInPictureMode
        ) {
            try {
                enterPictureInPictureMode(buildPipParams())
            } catch (error: Exception) {
                Log.w("MainActivity", "enterPictureInPictureMode failed", error)
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        // 通知 Flutter：小窗/全屏切换，用于隐藏工具栏或恢复全屏共享画面。
        methodChannel?.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }

    private fun saveImageToGallery(path: String?, result: MethodChannel.Result) {
        if (path.isNullOrEmpty() || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(false)
            return
        }
        Thread {
            var success = false
            try {
                val bitmap = BitmapFactory.decodeFile(path)
                if (bitmap != null) {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, File(path).name)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                        put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/KKRemote")
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    if (uri != null) {
                        contentResolver.openOutputStream(uri)?.use { output ->
                            success = bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
                        }
                        values.clear()
                        values.put(MediaStore.Images.Media.IS_PENDING, 0)
                        contentResolver.update(uri, values, null, null)
                        success = true
                    }
                    bitmap.recycle()
                }
            } catch (_: Exception) {
                success = false
            }
            runOnUiThread { result.success(success) }
        }.start()
    }

    /** 调起系统安装器安装下载好的 APK；未授予安装未知应用权限时跳到授权页。 */
    private fun installApk(path: String?): Boolean {
        if (path.isNullOrEmpty()) return false
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName")
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (error: Exception) {
                Log.w("MainActivity", "open unknown sources settings failed", error)
            }
            return false
        }
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (error: Exception) {
            Log.e("MainActivity", "installApk failed", error)
            false
        }
    }

    private fun listGamepads(): List<Map<String, Any>> {
        val devices = mutableListOf<Map<String, Any>>()
        for (id in InputDevice.getDeviceIds()) {
            val device = InputDevice.getDevice(id) ?: continue
            val sources = device.sources
            val isGamepad = (sources and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
                (sources and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
            if (isGamepad) {
                devices.add(
                    mapOf(
                        "id" to device.id,
                        "name" to device.name,
                        "descriptor" to device.descriptor,
                        "type" to "gamepad"
                    )
                )
            }
        }
        return devices
    }
}
