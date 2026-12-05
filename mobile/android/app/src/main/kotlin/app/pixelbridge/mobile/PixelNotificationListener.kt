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
        private val ignoredPackages = setOf("android", "com.android.systemui", "app.pixelbridge.mobile")
    }

    override fun onNotificationPosted(notification: StatusBarNotification) {
        if (notification.packageName in ignoredPackages || notification.isOngoing) return
        val value = notification.notification
        if (value.flags and Notification.FLAG_GROUP_SUMMARY != 0) return

        val extras = value.extras
        val appName = try {
            packageManager.getApplicationLabel(
                packageManager.getApplicationInfo(notification.packageName, 0),
            ).toString()
        } catch (_: Exception) {
            notification.packageName
        }
        val payload = mapOf(
            "package" to notification.packageName,
            "appName" to appName,
            "title" to (extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""),
            "text" to (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty(),
            "postTime" to notification.postTime,
        )
        Log.i("PixelBridge", "Notification from ${notification.packageName}")
        main.post { sink?.success(payload) }
    }
}
