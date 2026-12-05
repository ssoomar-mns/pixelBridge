package app.pixelbridge.mobile

import android.app.Notification
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import io.flutter.plugin.common.EventChannel

class PixelNotificationListener : NotificationListenerService() {
    companion object {
        @Volatile var sink: EventChannel.EventSink? = null
        private val main = Handler(Looper.getMainLooper())
        private val ignored = setOf("android", "com.android.systemui", "app.pixelbridge.mobile")
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName in ignored || sbn.isOngoing) return
        val n = sbn.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val extras = n.extras
        val appName = try { packageManager.getApplicationLabel(packageManager.getApplicationInfo(sbn.packageName, 0)).toString() } catch (e: Exception) { sbn.packageName }
        val payload = mapOf(
            "package" to sbn.packageName,
            "appName" to appName,
            "title" to (extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""),
            "text" to (extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty(),
            "postTime" to sbn.postTime,
        )
        Log.i("PixelBridge", "Notification from ${sbn.packageName}")
        main.post { sink?.success(payload) }
    }
}
