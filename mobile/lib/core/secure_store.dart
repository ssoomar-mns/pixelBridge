import 'package:flutter/services.dart';

/// Android Keystore-backed storage exposed by MainActivity.
class SecureStore {
  static const _channel = MethodChannel('pixelbridge/secure');
  Future<String?> read({required String key}) =>
      _channel.invokeMethod<String>('read', {'key': key});
  Future<void> write({required String key, required String value}) =>
      _channel.invokeMethod('write', {'key': key, 'value': value});
}
