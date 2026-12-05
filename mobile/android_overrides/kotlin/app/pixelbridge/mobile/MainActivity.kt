package app.pixelbridge.mobile

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "pixelbridge/native").setMethodCallHandler { call, result ->
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            when (call.method) {
                "hasNotificationAccess" -> {
                    val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
                    result.success(flat.contains(ComponentName(this, PixelNotificationListener::class.java).flattenToString()))
                }
                "openNotificationAccessSettings" -> { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)); result.success(null) }
                "setClipboard" -> { cm.setPrimaryClip(ClipData.newPlainText("PixelBridge", call.argument<String>("text"))); result.success(null) }
                "getClipboard" -> result.success(cm.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString())
                else -> result.notImplemented()
            }
        }
        EventChannel(engine.dartExecutor.binaryMessenger, "pixelbridge/notifications").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) { PixelNotificationListener.sink = sink }
            override fun onCancel(args: Any?) { PixelNotificationListener.sink = null }
        })
    }
}
