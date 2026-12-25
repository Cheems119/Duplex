package dev.iperfgui.iperf_gui

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel

data class TaskNotice(
    val token: String,
    val status: String,
    val stop: String,
    val channelName: String,
    val progress: Int
)

// The existing Flutter engine owns the queue and the native worker. This
// service only accompanies a user-started task while its activity is alive.
class TaskService : Service() {
    companion object {
        private const val CHANNEL = "measurements"
        private const val ID = 49203
        private const val STOP = "stop"
        var events: MethodChannel? = null
        private var latest: TaskNotice? = null
        private var running: TaskService? = null
        private var starting = false
        private val pending = mutableListOf<MethodChannel.Result>()

        fun allowed(context: Context): Boolean {
            val manager = context.getSystemService(NotificationManager::class.java)
            return manager.areNotificationsEnabled() &&
                (Build.VERSION.SDK_INT < 26 ||
                    manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
        }

        private fun resolve(ok: Boolean) {
            starting = false
            pending.forEach { it.success(ok) }
            pending.clear()
        }

        fun update(context: Context, task: TaskNotice?, result: MethodChannel.Result?) {
            val intent = Intent(context, TaskService::class.java)
            if (task == null || !allowed(context)) {
                if (latest != null) {
                    latest = null
                    running = null
                    context.stopService(intent)
                    resolve(false)
                }
                result?.success(false)
                return
            }
            latest = task
            if (result != null) pending.add(result)
            val service = running
            if (service != null) {
                service.display(task)
            } else if (!starting) {
                starting = true
                try {
                    if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (_: Exception) {
                    latest = null
                    resolve(false)
                }
            }
        }
    }

    private var shown: TaskNotice? = null
    private var lastUpdate = 0L

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val task = latest
        if (task == null || events == null) {
            resolve(false)
            stopSelf()
        } else if (intent?.action == STOP) {
            if (intent.getStringExtra("token") == task.token) events?.invokeMethod(STOP, task.token)
        } else {
            running = this
            display(task)
        }
        return START_NOT_STICKY
    }

    private fun display(task: TaskNotice) {
        try {
            val now = SystemClock.elapsedRealtime()
            if (shown?.token == task.token && shown?.status == task.status && now - lastUpdate < 800) {
                resolve(true)
                return
            }
            val manager = getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26 && shown?.channelName != task.channelName) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL, task.channelName, NotificationManager.IMPORTANCE_LOW)
                )
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val open = PendingIntent.getActivity(this, ID, Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), flags)
            val stop = PendingIntent.getService(this, task.token.hashCode(),
                Intent(this, TaskService::class.java).setAction(STOP).putExtra("token", task.token), flags)
            @Suppress("DEPRECATION")
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
                else Notification.Builder(this)
            builder.setContentTitle(applicationInfo.loadLabel(packageManager))
                .setSmallIcon(R.drawable.ic_launcher_foreground)
                .setContentText(task.status)
                .setContentIntent(open)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setShowWhen(false)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .addAction(Notification.Action.Builder(null, task.stop, stop).build())
            if (task.progress >= -1) builder.setProgress(100, task.progress.coerceAtLeast(0), task.progress < 0)
            if (Build.VERSION.SDK_INT >= 31) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            if (shown == null) startForeground(ID, builder.build())
            else manager.notify(ID, builder.build())
            shown = task
            lastUpdate = now
            resolve(true)
        } catch (_: Exception) {
            running = null
            latest = null
            resolve(false)
            stopSelf()
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        latest?.let { events?.invokeMethod(STOP, it.token) }
        stopSelf()
    }

    override fun onDestroy() {
        if (running === this) {
            running = null
            latest?.let { events?.invokeMethod("lost", it.token) }
            latest = null
            resolve(false)
        }
        super.onDestroy()
    }
}
