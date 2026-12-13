package app.pixelbridge.mobile

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ContentValues
import android.provider.Settings
import android.provider.ContactsContract
import android.provider.MediaStore
import android.media.AudioManager
import android.telephony.SmsManager
import android.provider.Telephony
import android.app.NotificationManager
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.media.ImageReader
import android.hardware.display.DisplayManager
import android.view.Surface
import android.os.Handler
import android.os.Looper
import android.net.wifi.WifiManager
import android.net.Uri
import android.util.Base64
import android.graphics.Bitmap
import android.view.KeyEvent
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.spec.GCMParameterSpec
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var mediaProjection: MediaProjection? = null
    private var pendingCapture: MethodChannel.Result? = null
    private var mediaUploadUri: Uri? = null
    private var mediaUploadStream: java.io.OutputStream? = null
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "pixelbridge/secure").setMethodCallHandler { call, result ->
            try {
                val alias = "pixelbridge.secure.v1"
                val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                if (!store.containsAlias(alias)) {
                    val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                    generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
                    generator.generateKey()
                }
                val key = (store.getEntry(alias, null) as KeyStore.SecretKeyEntry).secretKey
                val prefs = getSharedPreferences("pixelbridge_secure", Context.MODE_PRIVATE)
                when (call.method) {
                    "write" -> { val cipher = Cipher.getInstance("AES/GCM/NoPadding"); cipher.init(Cipher.ENCRYPT_MODE, key); val encrypted = cipher.iv + cipher.doFinal(call.argument<String>("value").orEmpty().toByteArray(Charsets.UTF_8)); prefs.edit().putString(call.argument<String>("key"), Base64.encodeToString(encrypted, Base64.NO_WRAP)).apply(); result.success(null) }
                    "read" -> { val encoded = prefs.getString(call.argument<String>("key"), null); if (encoded == null) result.success(null) else { val bytes = Base64.decode(encoded, Base64.NO_WRAP); val cipher = Cipher.getInstance("AES/GCM/NoPadding"); cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes.copyOfRange(0, 12))); result.success(String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), Charsets.UTF_8)) } }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) { result.error("SECURE_STORE", error.message, null) }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "pixelbridge/native").setMethodCallHandler { call, result ->
            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            when (call.method) {
                "requestBluetoothPermissions" -> {
                    if (android.os.Build.VERSION.SDK_INT >= 31) {
                        val needed = arrayOf(
                            android.Manifest.permission.BLUETOOTH_SCAN,
                            android.Manifest.permission.BLUETOOTH_CONNECT,
                            android.Manifest.permission.BLUETOOTH_ADVERTISE,
                        ).filter {
                            checkSelfPermission(it) != android.content.pm.PackageManager.PERMISSION_GRANTED
                        }
                        if (needed.isNotEmpty()) requestPermissions(needed.toTypedArray(), 48)
                    }
                    result.success(true)
                }
                "requestCameraPermission" -> {
                    val granted = checkSelfPermission(android.Manifest.permission.CAMERA) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    if (!granted) requestPermissions(arrayOf(android.Manifest.permission.CAMERA), 49)
                    result.success(granted)
                }
                "hasNotificationAccess" -> {
                    val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
                    result.success(enabled.contains(ComponentName(this, PixelNotificationListener::class.java).flattenToString()))
                }
                "openNotificationAccessSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(null)
                }
                "openAppSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "setClipboard" -> {
                    clipboard.setPrimaryClip(ClipData.newPlainText("PixelBridge", call.argument<String>("text")))
                    result.success(null)
                }
                "getClipboard" -> result.success(clipboard.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString())
                "getContacts" -> {
                    if (checkSelfPermission(android.Manifest.permission.READ_CONTACTS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(android.Manifest.permission.READ_CONTACTS), 44)
                        result.success(emptyList<Map<String, String>>())
                    } else {
                        val contacts = mutableListOf<Map<String, String>>()
                        contentResolver.query(ContactsContract.CommonDataKinds.Phone.CONTENT_URI, arrayOf(
                            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                            ContactsContract.CommonDataKinds.Phone.NUMBER,
                        ), null, null, ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " ASC")?.use { cursor ->
                            val nameIndex = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                            val numberIndex = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                            while (cursor.moveToNext()) contacts.add(mapOf("name" to (cursor.getString(nameIndex) ?: ""), "number" to (cursor.getString(numberIndex) ?: "")))
                        }
                        result.success(contacts)
                    }
                }
                "getCallLog" -> {
                    // Call-log access is intentionally unavailable in the Play build.
                    // READ_CALL_LOG is a restricted permission and would require the app
                    // to be the default Phone handler or an approved exception.
                    result.success(emptyList<Map<String, Any>>())
                }
                "getMedia" -> {
                    // Ask for every media permission that is available on this Android
                    // version. Do not short-circuit the snapshot: Downloads/Documents
                    // can still be queried while the user is granting photo access.
                    if (android.os.Build.VERSION.SDK_INT >= 33) {
                        val needed = arrayOf(
                            android.Manifest.permission.READ_MEDIA_IMAGES,
                            android.Manifest.permission.READ_MEDIA_VIDEO,
                            android.Manifest.permission.READ_MEDIA_AUDIO,
                        ).filter { checkSelfPermission(it) != android.content.pm.PackageManager.PERMISSION_GRANTED }
                        if (needed.isNotEmpty()) requestPermissions(needed.toTypedArray(), 46)
                    }
                    val media = mutableListOf<Map<String, Any>>()
                    val projection = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DATE_ADDED, MediaStore.MediaColumns.MIME_TYPE)
                    val canReadImages = android.os.Build.VERSION.SDK_INT < 33 || checkSelfPermission(android.Manifest.permission.READ_MEDIA_IMAGES) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    if (canReadImages) runCatching { contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, projection, null, null, MediaStore.MediaColumns.DATE_ADDED + " DESC") }.getOrNull()?.use { cursor ->
                        val name = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME); val size = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE); val date = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED); val mime = cursor.getColumnIndex(MediaStore.MediaColumns.MIME_TYPE); var count = 0
                        while (cursor.moveToNext() && count++ < 200) {
                            val row = mutableMapOf<String, Any>("kind" to "photo", "name" to (cursor.getString(name) ?: "Photo"), "size" to cursor.getLong(size), "date" to cursor.getLong(date) * 1000, "mime" to (cursor.getString(mime) ?: "image/*"), "media_id" to MediaStore.Images.Media.EXTERNAL_CONTENT_URI.buildUpon().appendPath(cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)).toString()).build().toString())
                            if (count <= 40) runCatching {
                                val id = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID))
                                val thumb = MediaStore.Images.Thumbnails.getThumbnail(contentResolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
                                if (thumb != null) { val bytes = ByteArrayOutputStream(); thumb.compress(Bitmap.CompressFormat.JPEG, 65, bytes); row["thumbnail"] = Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP); thumb.recycle() }
                            }
                            media.add(row)
                        }
                    }
                    runCatching { contentResolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI, projection, null, null, MediaStore.MediaColumns.DATE_ADDED + " DESC") }.getOrNull()?.use { cursor ->
                        val name = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME); val size = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE); val date = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED); val mime = cursor.getColumnIndex(MediaStore.MediaColumns.MIME_TYPE); var count = 0
                        while (cursor.moveToNext() && count++ < 200) media.add(mapOf("kind" to "file", "name" to (cursor.getString(name) ?: "File"), "size" to cursor.getLong(size), "date" to cursor.getLong(date) * 1000, "mime" to (cursor.getString(mime) ?: "application/octet-stream"), "media_id" to MediaStore.Downloads.EXTERNAL_CONTENT_URI.buildUpon().appendPath(cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)).toString()).build().toString()))
                    }
                    runCatching { contentResolver.query(MediaStore.Files.getContentUri("external"), projection, "${MediaStore.MediaColumns.MIME_TYPE} IS NOT NULL AND ${MediaStore.MediaColumns.MIME_TYPE} NOT LIKE ? AND ${MediaStore.MediaColumns.MIME_TYPE} NOT LIKE ?", arrayOf("image/%", "audio/%"), MediaStore.MediaColumns.DATE_ADDED + " DESC") }.getOrNull()?.use { cursor ->
                        val name = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME); val size = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE); val date = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED); val mime = cursor.getColumnIndex(MediaStore.MediaColumns.MIME_TYPE); var count = 0
                        while (cursor.moveToNext() && count++ < 300) media.add(mapOf("kind" to "file", "name" to (cursor.getString(name) ?: "File"), "size" to cursor.getLong(size), "date" to cursor.getLong(date) * 1000, "mime" to (cursor.getString(mime) ?: "application/octet-stream"), "media_id" to MediaStore.Files.getContentUri("external").buildUpon().appendPath(cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)).toString()).build().toString()))
                    }
                    result.success(media)
                }
                "readMediaChunk" -> {
                    val mediaId = call.argument<String>("mediaId").orEmpty()
                    val offset = call.argument<Int>("offset") ?: 0
                    val length = (call.argument<Int>("length") ?: 32 * 1024).coerceIn(1, 64 * 1024)
                    try {
                        val input = contentResolver.openInputStream(Uri.parse(mediaId))
                            ?: throw IllegalStateException("Unable to open media on phone")
                        input.use { stream ->
                            var skipped = 0
                            while (skipped < offset) {
                                val step = stream.skip((offset - skipped).toLong()).toInt()
                                if (step <= 0) break
                                skipped += step
                            }
                            val buffer = ByteArray(32 * 1024)
                            val count = stream.read(buffer, 0, length.coerceAtMost(buffer.size))
                            result.success(if (count <= 0) "" else Base64.encodeToString(buffer.copyOf(count), Base64.NO_WRAP))
                        }
                    } catch (error: Exception) { result.error("MEDIA_READ", error.message, null) }
                }
                "startMediaWrite" -> {
                    val kind = call.argument<String>("kind") ?: "file"
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, call.argument<String>("name") ?: "PixelBridge file")
                        put(MediaStore.MediaColumns.MIME_TYPE, call.argument<String>("mime") ?: "application/octet-stream")
                        if (android.os.Build.VERSION.SDK_INT >= 29) put(MediaStore.MediaColumns.RELATIVE_PATH, when (kind) {
                            "photo" -> "Pictures/PixelBridge"
                            "music" -> "Music/PixelBridge"
                            else -> "Download/PixelBridge"
                        })
                    }
                    val collection = when (kind) {
                        "photo" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                        "music" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                        else -> MediaStore.Downloads.EXTERNAL_CONTENT_URI
                    }
                    mediaUploadUri = contentResolver.insert(collection, values)
                    mediaUploadStream = mediaUploadUri?.let { contentResolver.openOutputStream(it) }
                    result.success(mediaUploadUri != null && mediaUploadStream != null)
                }
                "writeMediaChunk" -> {
                    val encoded = call.argument<String>("data") ?: ""
                    mediaUploadStream?.write(Base64.decode(encoded, Base64.NO_WRAP))
                    result.success(true)
                }
                "finishMediaWrite" -> {
                    mediaUploadStream?.close()
                    mediaUploadStream = null
                    mediaUploadUri = null
                    result.success(true)
                }
                "getMessages" -> {
                    val needed = arrayOf(
                        android.Manifest.permission.READ_SMS,
                        android.Manifest.permission.RECEIVE_SMS,
                        android.Manifest.permission.SEND_SMS,
                    ).filter { checkSelfPermission(it) != android.content.pm.PackageManager.PERMISSION_GRANTED }
                    if (needed.isNotEmpty()) {
                        requestPermissions(needed.toTypedArray(), 50)
                        result.success(emptyList<Map<String, Any>>())
                    } else {
                        val messages = mutableListOf<Map<String, Any>>()
                        contentResolver.query(
                            Telephony.Sms.CONTENT_URI,
                            arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE, Telephony.Sms.THREAD_ID),
                            null, null, Telephony.Sms.DATE + " DESC")?.use { cursor ->
                            val address = cursor.getColumnIndex(Telephony.Sms.ADDRESS)
                            val body = cursor.getColumnIndex(Telephony.Sms.BODY)
                            val date = cursor.getColumnIndex(Telephony.Sms.DATE)
                            val type = cursor.getColumnIndex(Telephony.Sms.TYPE)
                            val thread = cursor.getColumnIndex(Telephony.Sms.THREAD_ID)
                            var count = 0
                            while (cursor.moveToNext() && count++ < 500) messages.add(mapOf(
                                "address" to (cursor.getString(address) ?: ""),
                                "body" to (cursor.getString(body) ?: ""),
                                "date" to cursor.getLong(date),
                                "type" to cursor.getInt(type),
                                "threadId" to cursor.getLong(thread)))
                        }
                        result.success(messages)
                    }
                }
                "sendSms" -> {
                    if (checkSelfPermission(android.Manifest.permission.SEND_SMS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(android.Manifest.permission.SEND_SMS), 50)
                        result.success(false)
                    } else {
                        val recipient = call.argument<String>("recipient").orEmpty().trim()
                        val body = call.argument<String>("body").orEmpty()
                        if (recipient.isEmpty() || body.isEmpty()) result.success(false)
                        else {
                            SmsManager.getDefault().sendMultipartTextMessage(
                                recipient, null, SmsManager.getDefault().divideMessage(body), null, null)
                            result.success(true)
                        }
                    }
                }
                "setRingerMode" -> {
                    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    audio.ringerMode = when (call.argument<String>("mode")) { "silent" -> AudioManager.RINGER_MODE_SILENT; "vibrate" -> AudioManager.RINGER_MODE_VIBRATE; else -> AudioManager.RINGER_MODE_NORMAL }
                    result.success(true)
                }
                "setVolume" -> {
                    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val max = audio.getStreamMaxVolume(AudioManager.STREAM_RING); val level = (call.argument<Int>("level") ?: 50).coerceIn(0, 100)
                    audio.setStreamVolume(AudioManager.STREAM_RING, (max * level / 100.0).roundToInt(), 0); result.success(true)
                }
                "setDnd" -> {
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    if (!manager.isNotificationPolicyAccessGranted) { startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)); result.success(false) }
                    else { manager.setInterruptionFilter(if (call.argument<Boolean>("enabled") == true) NotificationManager.INTERRUPTION_FILTER_NONE else NotificationManager.INTERRUPTION_FILTER_ALL); result.success(true) }
                }
                "mediaControl" -> {
                    val action = when (call.argument<String>("action")) {
                        "play", "pause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
                        "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
                        "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
                        else -> -1
                    }
                    if (action == -1) result.success(false) else {
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, action))
                        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, action))
                        result.success(true)
                    }
                }
                "getWifi" -> {
                    val wifi = getSystemService(Context.WIFI_SERVICE) as WifiManager
                    val rawSsid = wifi.connectionInfo?.ssid ?: ""
                    result.success(mapOf("enabled" to wifi.isWifiEnabled, "ssid" to if (rawSsid.isBlank() || rawSsid.contains("unknown", true) || rawSsid == "<unknown ssid>") (if (wifi.isWifiEnabled) "Wi‑Fi connected" else "Wi‑Fi off") else rawSsid.trim('"')))
                }
                "captureScreen" -> {
                    if (mediaProjection == null) {
                        pendingCapture = result
                        val manager = getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                        startActivityForResult(manager.createScreenCaptureIntent(), 61)
                    } else captureProjection(result)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(engine.dartExecutor.binaryMessenger, "pixelbridge/notifications")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                    PixelNotificationListener.sink = sink
                    SmsReceiver.sink = sink
                }

                override fun onCancel(arguments: Any?) {
                    PixelNotificationListener.sink = null
                    SmsReceiver.sink = null
                }
            })
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 61) return
        val pending = pendingCapture
        pendingCapture = null
        if (resultCode != RESULT_OK || data == null) {
            pending?.success(null)
            return
        }
        val manager = getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        mediaProjection = manager.getMediaProjection(resultCode, data)
        if (pending != null) captureProjection(pending)
    }

    private fun captureProjection(result: MethodChannel.Result) {
        val projection = mediaProjection ?: run { result.success(null); return }
        val metrics = resources.displayMetrics
        val width = metrics.widthPixels.coerceAtLeast(1)
        val height = metrics.heightPixels.coerceAtLeast(1)
        val reader = ImageReader.newInstance(width, height, android.graphics.PixelFormat.RGBA_8888, 2)
        val display = projection.createVirtualDisplay("PixelBridgeCapture", width, height, metrics.densityDpi, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, reader.surface, null, Handler(Looper.getMainLooper())) ?: run {
            reader.close()
            result.success(null)
            return
        }
        var delivered = false
        reader.setOnImageAvailableListener({ source ->
            if (delivered) return@setOnImageAvailableListener
            val image = source.acquireLatestImage() ?: return@setOnImageAvailableListener
            delivered = true
            try {
                val plane = image.planes[0]
                val pixelStride = plane.pixelStride
                val rowStride = plane.rowStride
                val rowPadding = rowStride - pixelStride * width
                val bitmap = Bitmap.createBitmap(width + rowPadding / pixelStride, height, Bitmap.Config.ARGB_8888)
                bitmap.copyPixelsFromBuffer(plane.buffer)
                val cropped = Bitmap.createBitmap(bitmap, 0, 0, width, height)
                val bytes = ByteArrayOutputStream()
                cropped.compress(Bitmap.CompressFormat.JPEG, 75, bytes)
                result.success(Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP))
                bitmap.recycle(); cropped.recycle()
            } catch (error: Exception) { result.error("CAPTURE", error.message, null) }
            image.close(); display.release(); reader.close()
        }, Handler(Looper.getMainLooper()))
    }
}
