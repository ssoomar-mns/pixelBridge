import 'dart:convert';
import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Windows DPAPI-backed storage. Values can only be decrypted by the same
/// Windows user on the same machine.
class SecureStore {
  SharedPreferences? prefs;
  void attach(SharedPreferences value) => prefs = value;
  Future<String?> read({required String key}) async => null;
  Future<void> write({required String key, required String value}) async {}
}

// The implementation is selected by the Windows build through these methods.
// Kept as a small class so transport/auth code never handles plaintext files.
class WindowsSecureStore extends SecureStore {
  @override
  Future<String?> read({required String key}) async {
    final value = prefs?.getString('secure.$key');
    if (value == null) return null;
    final bytes = base64Url.decode(value);
    final input = calloc<CRYPT_INTEGER_BLOB>();
    final output = calloc<CRYPT_INTEGER_BLOB>();
    final data = calloc<Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    input.ref.cbData = bytes.length;
    input.ref.pbData = data;
    final ok = CryptUnprotectData(
        input, nullptr, nullptr, nullptr, nullptr, 0, output);
    String? result;
    if (ok != 0) {
      result = utf8.decode(output.ref.pbData.asTypedList(output.ref.cbData));
      LocalFree(output.ref.pbData.cast());
    }
    calloc.free(data);
    calloc.free(input);
    calloc.free(output);
    return result;
  }

  @override
  Future<void> write({required String key, required String value}) async {
    final bytes = utf8.encode(value);
    final input = calloc<CRYPT_INTEGER_BLOB>();
    final output = calloc<CRYPT_INTEGER_BLOB>();
    final data = calloc<Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    input.ref.cbData = bytes.length;
    input.ref.pbData = data;
    final ok =
        CryptProtectData(input, nullptr, nullptr, nullptr, nullptr, 0, output);
    if (ok != 0) {
      final encrypted =
          output.ref.pbData.asTypedList(output.ref.cbData).toList();
      await prefs?.setString('secure.$key', base64Url.encode(encrypted));
      LocalFree(output.ref.pbData.cast());
    }
    calloc.free(data);
    calloc.free(input);
    calloc.free(output);
  }
}
