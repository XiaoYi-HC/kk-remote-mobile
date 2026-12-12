package com.kk.remote

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/**
 * 远程会话前台服务：保持 Android 端会话在后台稳定运行。
 *
 * 除前台通知外还持有 PARTIAL_WAKE_LOCK 与 WiFi 高性能锁，避免息屏/后台时
 * CPU 休眠或 WiFi 降频导致音视频通路中断；麦克风开启时声明 microphone 类型，
 * 保证切后台后仍能采集语音（Android 11+ 要求）。
 */
class RemoteForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        acquireLocks()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val withMicrophone = intent?.getBooleanExtra(EXTRA_MICROPHONE, false) ?: false
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val text = if (withMicrophone) "远程会话进行中 · 麦克风已开启" else "远程会话进行中"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle(getString(R.string.app_name))
            .setContentText(text)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        var started = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && withMicrophone &&
                checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
            ) {
                types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            try {
                startForeground(NOTIFICATION_ID, notification, types)
                started = true
            } catch (error: Exception) {
                // 个别 ROM 对类型组合有额外限制，退化为普通前台服务，至少保住进程。
                Log.w(TAG, "startForeground with types failed", error)
            }
        }
        if (!started) {
            startForeground(NOTIFICATION_ID, notification)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        releaseLocks()
        @Suppress("DEPRECATION")
        stopForeground(true)
        super.onDestroy()
    }

    private fun acquireLocks() {
        if (wakeLock == null) {
            val power = getSystemService(POWER_SERVICE) as? PowerManager
            wakeLock = power?.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "KKRemote:remoteSession"
            )?.apply {
                setReferenceCounted(false)
                try {
                    acquire()
                } catch (error: Exception) {
                    Log.w(TAG, "acquire wakeLock failed", error)
                }
            }
        }
        if (wifiLock == null) {
            val wifi = applicationContext.getSystemService(WIFI_SERVICE) as? WifiManager
            if (wifi != null) {
                @Suppress("DEPRECATION")
                val mode = WifiManager.WIFI_MODE_FULL_HIGH_PERF
                wifiLock = wifi.createWifiLock(mode, "KKRemote:remoteSession").apply {
                    setReferenceCounted(false)
                    try {
                        acquire()
                    } catch (error: Exception) {
                        Log.w(TAG, "acquire wifiLock failed", error)
                    }
                }
            }
        }
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
        try {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        } catch (_: Exception) {
        }
        wifiLock = null
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "远程会话",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "保持远程控制会话稳定运行"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val EXTRA_MICROPHONE = "microphone"
        private const val TAG = "RemoteForegroundService"
        private const val CHANNEL_ID = "kk_remote_session"
        private const val NOTIFICATION_ID = 1201
    }
}
