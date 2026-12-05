import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

class SecureChannel {
  static final _aes = AesGcm.with256bits();
  static SecretKey _key(String token) =>
      SecretKey(sha256.convert(utf8.encode(token)).bytes);
  static Future<String> seal(Map<String, dynamic> message, String token) async {
    final box = await _aes.encrypt(utf8.encode(jsonEncode(message)),
        secretKey: _key(token));
    final bytes = <int>[...box.nonce, ...box.cipherText, ...box.mac.bytes];
    return 'PB2:${base64Url.encode(bytes)}';
  }

  static Future<Map<String, dynamic>?> open(String value, String token) async {
    if (!value.startsWith('PB2:')) return null;
    try {
      final bytes = base64Url.decode(value.substring(4));
      final box = SecretBox(bytes.sublist(12, bytes.length - 16),
          nonce: bytes.sublist(0, 12),
          mac: Mac(bytes.sublist(bytes.length - 16)));
      final plain = await _aes.decrypt(box, secretKey: _key(token));
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(plain)));
    } catch (_) {
      return null;
    }
  }
}
