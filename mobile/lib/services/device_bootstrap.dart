import 'package:device_info_plus/device_info_plus.dart';
import '../core/api.dart';

class DeviceBootstrap {
  static Future<String> fingerprint() async {
    final a = await DeviceInfoPlugin().androidInfo;
    return 'android:${a.id}:${a.model}';
  }

  /// Registers this phone on the account (or reuses the saved one).
  static Future<void> ensureRegistered(ApiClient api) async {
    final a = await DeviceInfoPlugin().androidInfo;
    await api.ensureDevice('${a.manufacturer} ${a.model}', a.model, 1);
  }
}
