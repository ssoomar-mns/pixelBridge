import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import '../core/api.dart';

/// Bridges the Kotlin NotificationListenerService and clipboard watcher to Dart.
class NativeBridge {
  static const _methods = MethodChannel('pixelbridge/native');
  static const _events = EventChannel('pixelbridge/notifications');
  static final _log = Logger('NativeBridge');

  static Future<bool> hasNotificationAccess() async =>
      await _methods.invokeMethod<bool>('hasNotificationAccess') ?? false;
  static Future<void> requestBluetoothPermissions() =>
      _methods.invokeMethod('requestBluetoothPermissions');
  static Future<bool> requestCameraPermission() async =>
      await _methods.invokeMethod<bool>('requestCameraPermission') ?? false;
  static Future<void> openNotificationAccessSettings() =>
      _methods.invokeMethod('openNotificationAccessSettings');
  static Future<void> openAppSettings() =>
      _methods.invokeMethod('openAppSettings');
  static Future<void> setClipboard(String text) =>
      _methods.invokeMethod('setClipboard', {'text': text});
  static Future<String?> getClipboard() =>
      _methods.invokeMethod<String>('getClipboard');
  static Future<List<Map<String, String>>> getContacts() async =>
      (await _methods.invokeMethod<List<dynamic>>('getContacts') ?? const [])
          .map((value) => Map<String, String>.from(
              Map<Object?, Object?>.from(value as Map)
                  .map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))))
          .toList();
  static Future<List<Map<String, dynamic>>> getCallLog() async =>
      (await _methods.invokeMethod<List<dynamic>>('getCallLog') ?? const [])
          .map((value) => Map<String, dynamic>.from(
              Map<Object?, Object?>.from(value as Map)))
          .toList();
  static Future<List<Map<String, dynamic>>> getMedia() async => (await _methods
              .invokeMethod<List<dynamic>>('getMedia') ??
          const [])
      .map((value) =>
          Map<String, dynamic>.from(Map<Object?, Object?>.from(value as Map)))
      .toList();
  static Future<List<Map<String, dynamic>>> getMessages() async =>
      (await _methods.invokeMethod<List<dynamic>>('getMessages') ?? const [])
          .map((value) => Map<String, dynamic>.from(
              Map<Object?, Object?>.from(value as Map)))
          .toList();

  static void forwardNotifications(ApiClient api) {
    _events.receiveBroadcastStream().listen((e) async {
      final m = Map<String, dynamic>.from(e as Map);
      try {
        if (m['kind'] == 'sms') {
          await api.pushIncomingSms(m);
          return;
        }
        await api.pushNotification({
          'appName': m['appName'] ?? m['package'],
          'title': m['title'] ?? '',
          'body': m['text'] ?? '',
          'postedAt': DateTime.fromMillisecondsSinceEpoch(m['postTime'] as int,
                  isUtc: true)
              .toIso8601String(),
        });
      } catch (err) {
        _log.warning('Failed to forward notification: $err');
      }
    });
  }
}
