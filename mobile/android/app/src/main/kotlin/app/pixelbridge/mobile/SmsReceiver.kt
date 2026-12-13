package app.pixelbridge.mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import io.flutter.plugin.common.EventChannel

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        for (message in messages) {
            sink?.success(mapOf(
                "kind" to "sms",
                "address" to (message.originatingAddress ?: "Unknown"),
                "body" to (message.messageBody ?: ""),
                "date" to message.timestampMillis,
                "threadId" to 0
            ))
        }
    }

    companion object {
        var sink: EventChannel.EventSink? = null
    }
}
