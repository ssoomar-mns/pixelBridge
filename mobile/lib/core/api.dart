import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'secure_store.dart';
import 'models.dart';
import 'bluetooth_transport.dart';
import 'secure_channel.dart';

final _log = Logger('PixelBridgeLocal');
Future<void> initBackend() async {}

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  bool get needsUpgrade => false;
  @override
  String toString() => message;
}

class ApiClient {
  SharedPreferences? _prefs;
  String? deviceId;
  UserDto? user;
  WebSocket? _socket;
  Future<void> _messageQueue = Future<void>.value();
  final BluetoothFallbackClient _ble = BluetoothFallbackClient();
  final SecureStore _secure = SecureStore();
  String? _pairToken;
  SharedPreferences get _store => _prefs!;
  String get _uid => user?.id ?? 'local-user';
  bool get isSignedIn => user != null;
  bool _transportReady = false;
  Completer<void>? _handshake;
  bool get isTransportConnected => _transportReady;
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _pairToken = await _secure.read(key: 'pixelbridge.transport.token');
    final id = _store.getString('identity.id');
    if (id != null)
      user = UserDto(id, _store.getString('identity.email') ?? '',
          _store.getString('identity.name') ?? 'PixelBridge user', 'user', '');
    deviceId = _store.getString('deviceId');
  }

  Future<void> _identity(String email, String name) async {
    final id = _store.getString('identity.id') ??
        'local-${DateTime.now().microsecondsSinceEpoch}';
    await _store.setString('identity.id', id);
    await _store.setString('identity.email', email.trim());
    await _store.setString('identity.name',
        name.trim().isEmpty ? 'PixelBridge user' : name.trim());
    user = UserDto(id, email.trim(),
        name.trim().isEmpty ? 'PixelBridge user' : name.trim(), 'user', '');
  }

  String _passwordHash(String value) =>
      sha256.convert(utf8.encode(value)).toString();
  Future<void> login(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty)
      throw ApiException(400, 'Enter your email and password.');
    final key = 'pixelbridge.password.${email.trim().toLowerCase()}';
    final expected = await _secure.read(key: key);
    if (expected != null && expected != _passwordHash(password))
      throw ApiException(401, 'The password is incorrect.');
    await _secure.write(key: key, value: _passwordHash(password));
    await _identity(email, email.split('@').first);
  }

  Future<void> register(String email, String password, String name,
      {String? referral, String? fingerprint}) async {
    if (email.trim().isEmpty || name.trim().isEmpty || password.length < 8)
      throw ApiException(400,
          'Enter your name, email, and a password of at least 8 characters.');
    await _secure.write(
        key: 'pixelbridge.password.${email.trim().toLowerCase()}',
        value: _passwordHash(password));
    await _identity(email, name);
  }

  Future<void> continueWithLocalIdentity(String name) async =>
      _identity('local@pixelbridge', name);
  Future<void> signOut() async {
    _transportReady = false;
    await _socket?.close();
    _socket = null;
    await _ble.dispose();
    await setOnline(false);
    user = null;
  }

  Future<void> setDevice(String id) async {
    deviceId = id;
    await _store.setString('deviceId', id);
  }

  Future<void> ensureDevice(String name, String model, int platform) async {
    final rows = _rows('devices');
    final kind = platform == 1 ? 'android' : 'windows';
    final match = rows
        .where((r) =>
            r['name'] == name && r['model'] == model && r['platform'] == kind)
        .firstOrNull;
    if (match != null) {
      await setDevice(match['id']);
      await setOnline(true);
      return;
    }
    final id = 'device-${DateTime.now().microsecondsSinceEpoch}';
    rows.add({
      'id': id,
      'user_id': _uid,
      'name': name,
      'model': model,
      'platform': kind,
      'is_online': true,
      'last_seen_at': DateTime.now().toUtc().toIso8601String(),
      'battery_level': null,
      'is_charging': false
    });
    await _saveRows('devices', rows);
    await setDevice(id);
  }

  Future<void> setOnline(bool online) async {
    if (deviceId == null) return;
    final rows = _rows('devices');
    final row = rows.where((r) => r['id'] == deviceId).firstOrNull;
    if (row != null) {
      row['is_online'] = online;
      row['last_seen_at'] = DateTime.now().toUtc().toIso8601String();
      await _saveRows('devices', rows);
    }
  }

  Future<Map<String, dynamic>> pairingCode() async =>
      {'code': '', 'qrPayload': ''};
  Future<void> completePairing(String code) async {
    final parsed = Uri.tryParse(code.trim());
    final value = parsed?.queryParameters['code'] ?? code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(value))
      throw ApiException(400, 'Enter the six-digit code shown on the PC.');
    if (parsed != null &&
        parsed.queryParameters['host'] != null &&
        parsed.queryParameters['port'] != null &&
        parsed.queryParameters['token'] != null &&
        parsed.queryParameters['token']!.isNotEmpty) {
      // Set the token before connecting. The first encrypted hello frame must
      // be authenticated with the token embedded in the QR payload.
      _pairToken = parsed.queryParameters['token'];
      await _secure.write(
          key: 'pixelbridge.transport.token', value: _pairToken!);
      await _store.setString('pairing.host', parsed.queryParameters['host']!);
      await _store.setString(
          'pairing.port', parsed.queryParameters['port'] ?? '');
      final hosts = parsed.queryParameters['hosts'];
      if (hosts != null && hosts.isNotEmpty) {
        await _store.setString('pairing.hosts', hosts);
      }
      await _connectToPc(parsed);
    } else if (parsed == null || parsed.queryParameters['host'] == null) {
      // A six-digit code is only a human-readable confirmation. It does not
      // contain the PC address or transport token, so never mark the phone as
      // paired without an actual connection.
      throw ApiException(400,
          'Use Scan QR in PixelBridge to receive the PC address and secure pairing token. Entering the six-digit label alone cannot connect this phone.');
    }
    await _store.setBool('pairing.complete', true);
    await _store.setString('pairing.code', value);
  }

  Future<void> reconnectSavedPairing() async {
    final host = _store.getString('pairing.host');
    final hosts = _store.getString('pairing.hosts');
    final port = _store.getString('pairing.port');
    final token =
        _pairToken ?? await _secure.read(key: 'pixelbridge.transport.token');
    if ((host == null && (hosts == null || hosts.isEmpty)) ||
        port == null ||
        port.isEmpty ||
        token == null ||
        token.isEmpty) return;
    await _connectToPc(Uri.parse(
        'pixelbridge://pair?host=${host ?? ''}&hosts=${Uri.encodeQueryComponent(hosts ?? '')}&port=$port&token=$token'));
  }

  Future<void> _connectToPc(Uri parsed) async {
    final candidates = <String>[];
    final primary = parsed.queryParameters['host'];
    if (primary != null && primary.isNotEmpty) candidates.add(primary);
    final encodedHosts = parsed.queryParameters['hosts'];
    if (encodedHosts != null) {
      for (final host in encodedHosts.split(',')) {
        if (host.isNotEmpty && !candidates.contains(host)) candidates.add(host);
      }
    }
    _transportReady = false;
    _handshake = Completer<void>();
    await _socket?.close();
    for (final host in candidates) {
      try {
        _log.info(
            'Connecting to PixelBridge PC $host:${parsed.queryParameters['port']}');
        _socket = await WebSocket.connect(
                'ws://$host:${parsed.queryParameters['port']}')
            .timeout(const Duration(seconds: 5));
        _socket!.listen((raw) {
          _messageQueue = _messageQueue
              .then((_) => _handleRawTransportMessage(raw.toString()));
        }, onDone: () {
          _socket = null;
          _transportReady = false;
          if (!(_handshake?.isCompleted ?? true)) {
            _handshake!.completeError(StateError('PixelBridge connection closed'));
          }
        });
        final device =
            _rows('devices').where((r) => r['id'] == deviceId).firstOrNull;
        _send({
          'type': 'hello',
          'token': parsed.queryParameters['token'],
          'name': device?['name'] ?? 'Android phone',
          'model': device?['model'] ?? 'Android',
          'platform': 'android',
          'protocol': 1
        });
        await _handshake!.future.timeout(const Duration(seconds: 5));
        _transportReady = true;
        return;
      } catch (error) {
        _log.warning('Wi-Fi connection failed for $host: $error');
        _socket = null;
      }
    }
    {
      _log.warning('All Wi-Fi addresses failed; trying Bluetooth fallback.');
      _socket = null;
      _ble.token = _pairToken;
      _ble.onMessage = _handleTransportMessage;
      if (await _ble.connect()) {
        _send({
          'type': 'hello',
          'token': parsed.queryParameters['token'],
          'platform': 'android',
          'protocol': 1
        });
        _transportReady = true;
        return;
      }
      throw ApiException(400,
          'Could not reach the PC over Wi-Fi or Bluetooth. Turn on Bluetooth on both devices and try again.');
    }
  }

  Future<void> _handleRawTransportMessage(String raw) async {
    final token = _pairToken;
    if (token == null) return;
    final message = await SecureChannel.open(raw, token);
    if (message != null) await _handleTransportMessage(message);
  }

  Future<void> _handleTransportMessage(Map<String, dynamic> message) async {
    try {
      _log.info('Received PC request ${message['type']}');
      if (message['type'] == 'hello_ack') {
        if (!(_handshake?.isCompleted ?? true)) _handshake!.complete();
        return;
      }
      if (message['type'] == 'ping') {
        _send({'type': 'pong', 'at': DateTime.now().toUtc().toIso8601String()});
        return;
      }
      if (message['type'] == 'message') {
        final sent = await MethodChannel('pixelbridge/native')
                .invokeMethod<bool>('sendSms', {
              'recipient': message['recipient'],
              'body': message['body'],
            }) ??
            false;
        if (sent) {
          final rows = _rows('messages');
          rows.add({
            'address': message['recipient'],
            'body': message['body'],
            'date': DateTime.now().millisecondsSinceEpoch,
            'type': 2,
            'sentAt': message['sentAt']
          });
          await _saveRows('messages', rows);
        }
        _send({'type': 'message_result', 'success': sent});
      }
      if (message['type'] == 'request_snapshot') await _sendPhoneSnapshot();
      if (message['type'] == 'request_media_download') {
        final requestId = '${message['requestId'] ?? ''}';
        final mediaId = '${message['mediaId'] ?? ''}';
        try {
          final channel = MethodChannel('pixelbridge/native');
          var offset = 0;
          while (true) {
            final encoded =
                await channel.invokeMethod<String>('readMediaChunk', {
                      'mediaId': mediaId,
                      'offset': offset,
                      'length': 32 * 1024,
                    }) ??
                    '';
            if (encoded.isEmpty) break;
            _send({
              'type': 'media_chunk',
              'requestId': requestId,
              'data': encoded
            });
            final count = base64Decode(encoded).length;
            offset += count;
            if (count < 32 * 1024) break;
          }
          _send({
            'type': 'media_download_end',
            'requestId': requestId,
            'success': true
          });
        } catch (error) {
          _send({
            'type': 'media_download_end',
            'requestId': requestId,
            'success': false,
            'error': 'Unable to read media from phone'
          });
        }
      }
      if (message['type'] == 'media_upload_start') {
        await MethodChannel('pixelbridge/native')
            .invokeMethod('startMediaWrite', {
          'kind': message['kind'],
          'name': message['name'],
          'mime': message['mime'],
        });
      }
      if (message['type'] == 'media_upload_chunk') {
        await MethodChannel('pixelbridge/native')
            .invokeMethod('writeMediaChunk', {
          'data': message['data'],
        });
      }
      if (message['type'] == 'media_upload_end') {
        await MethodChannel('pixelbridge/native')
            .invokeMethod('finishMediaWrite');
        await _sendPhoneSnapshot();
      }
      if (message['type'] == 'phone_command') {
        final channel = MethodChannel('pixelbridge/native');
        final command = message['command'];
        final args = Map<String, dynamic>.from(message['args'] ?? const {});
        dynamic result;
        if (command == 'ringer')
          result = await channel
              .invokeMethod('setRingerMode', {'mode': args['mode']});
        if (command == 'volume')
          result =
              await channel.invokeMethod('setVolume', {'level': args['level']});
        if (command == 'dnd')
          result = await channel
              .invokeMethod('setDnd', {'enabled': args['enabled']});
        if (command == 'media_control') {
          result = await channel
              .invokeMethod('mediaControl', {'action': args['action']});
        }
        if (command == 'capture_screen') {
          final image = await channel.invokeMethod<String>('captureScreen');
          if (image != null && image.isNotEmpty) {
            _send({
              'type': 'screen_capture',
              'image': image,
              'capturedAt': DateTime.now().toUtc().toIso8601String()
            });
          }
          result = image != null;
        }
        if (command == 'status') {
          final wifi =
              await channel.invokeMethod<Map<dynamic, dynamic>>('getWifi');
          _send({'type': 'phone_status', 'wifi': wifi});
          result = true;
        }
        _send({
          'type': 'phone_command_result',
          'command': command,
          'success': result != false
        });
      }
      if (message['type'] == 'request_contacts') {
        final raw = await MethodChannel('pixelbridge/native')
                .invokeMethod<List<dynamic>>('getContacts') ??
            const [];
        final contacts = raw
            .map((x) => Map<String, String>.from(
                Map<Object?, Object?>.from(x as Map).map(
                    (k, v) => MapEntry(k.toString(), v?.toString() ?? ''))))
            .toList();
        _log.info('Sending phone contacts: ${contacts.length}');
        pushContacts(contacts);
      }
    } catch (_) {}
  }

  Future<DashboardDto> dashboard() async {
    final current = user ?? UserDto(_uid, '', 'PixelBridge user', 'user', '');
    user = current;
    final devices = _rows('devices').map(DeviceDto.fromRow).toList();
    final ns = _rows('notifications').map(NotificationDto.fromRow).toList();
    return DashboardDto(
        current,
        EntitlementDto(1, 'Purchased app', false, true, 4, null),
        devices,
        ns.where((n) => !n.isRead).length,
        _store.getString('clipboard.latest'));
  }

  Future<void> pushNotification(Map<String, dynamic> n) async {
    final rows = _rows('notifications');
    rows.insert(0, {
      'id': 'notification-${DateTime.now().microsecondsSinceEpoch}',
      'app_name': n['appName'] ?? '',
      'title': n['title'] ?? '',
      'body': n['body'] ?? '',
      'posted_at': n['postedAt'] ?? DateTime.now().toUtc().toIso8601String(),
      'is_read': false
    });
    await _saveRows('notifications', rows);
    _send({'type': 'notification', 'payload': n});
  }

  Future<void> pushIncomingSms(Map<String, dynamic> sms) async {
    final address = '${sms['address'] ?? ''}';
    final body = '${sms['body'] ?? ''}';
    final date = (sms['date'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    final rows = _rows('messages');
    final duplicate = rows.any((row) => '${row['address']}' == address &&
        '${row['body']}' == body && '${row['date']}' == '$date');
    if (!duplicate) {
      rows.add({'address': address, 'body': body, 'date': date, 'type': 1,
        'threadId': sms['threadId']});
      await _saveRows('messages', rows);
    }
    await pushNotification({'appName': 'Messages', 'title': address,
      'body': body, 'postedAt': DateTime.fromMillisecondsSinceEpoch(date, isUtc: true).toIso8601String()});
    await _sendPhoneSnapshot();
  }

  Future<void> pushClipboard(String text, {String label = 'Device'}) async {
    await _store.setString('clipboard.latest', text);
    _send({'type': 'clipboard', 'content': text, 'source': 'phone'});
  }

  Future<void> reportBattery(int level, bool charging, double? temp) async {
    final rows = _rows('devices');
    final r = rows.where((x) => x['id'] == deviceId).firstOrNull;
    if (r != null) {
      r['battery_level'] = level;
      r['is_charging'] = charging;
      await _saveRows('devices', rows);
    }
    _send({
      'type': 'battery',
      'deviceId': deviceId,
      'level': level,
      'charging': charging,
      'temperature': temp,
      'recordedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> _send(Map<String, dynamic> message) async {
    final token = _pairToken;
    if (token == null) return;
    if (_socket != null) {
      _socket!.add(await SecureChannel.seal(message, token));
    } else {
      _ble.send(message);
    }
  }

  void pushContacts(List<Map<String, String>> contacts) =>
      _send({'type': 'contacts', 'contacts': contacts});
  void pushPhoneSnapshot(
          {required List<Map<String, dynamic>> calls,
          required List<Map<String, dynamic>> media}) =>
      _send({'type': 'phone_snapshot', 'calls': calls, 'media': media});
  Future<void> _sendPhoneSnapshot() async {
    try {
      final callsRaw = await MethodChannel('pixelbridge/native')
              .invokeMethod<List<dynamic>>('getCallLog') ??
          const [];
      final mediaRaw = await MethodChannel('pixelbridge/native')
              .invokeMethod<List<dynamic>>('getMedia') ??
          const [];
      final messagesRaw = await MethodChannel('pixelbridge/native')
              .invokeMethod<List<dynamic>>('getMessages') ??
          const [];
      final calls = callsRaw
          .map((x) =>
              Map<String, dynamic>.from(Map<Object?, Object?>.from(x as Map)))
          .toList();
      final media = mediaRaw
          .map((x) =>
              Map<String, dynamic>.from(Map<Object?, Object?>.from(x as Map)))
          .toList();
      final messages = messagesRaw
          .map((x) =>
              Map<String, dynamic>.from(Map<Object?, Object?>.from(x as Map)))
          .toList();
      final notifications = _rows('notifications');
      _log.info(
          'Sending phone snapshot: ${calls.length} calls, ${media.length} media items, ${messages.length} messages');
      _send({
        'type': 'phone_snapshot',
        'calls': calls,
        'media': media,
        'messages': messages,
        'notifications': notifications.take(200).toList()
      });
    } catch (error, stack) {
      _log.warning('Phone snapshot failed: $error');
      _log.fine(stack.toString());
    }
  }

  Future<List<PlanDto>> plans() async => [PlanDto(0, 'Local mode', 4, 0, true)];
  Future<String> stripeCheckout(int tier) async => throw ApiException(
      501, 'Subscriptions are handled by Google Play and Microsoft Store.');
  Future<Map<String, dynamic>> referrals() async =>
      {'code': '', 'shareUrl': '', 'signups': 0, 'rewarded': 0};
  Future<List<TicketDto>> tickets() async => [];
  Future<TicketDto> createTicket(String subject, String body) async =>
      throw ApiException(501,
          'Support is available from the PixelBridge website after the direct identity service is connected.');
  Future<TicketDto> replyTicket(String id, String body) async =>
      throw ApiException(501, 'Support is not available in local mode.');
  Future<dynamic> post(String path, [Object? body]) async =>
      throw ApiException(501, 'Cloud services are disabled.');
  List<Map<String, dynamic>> _rows(String key) {
    final raw = _store.getString('rows.$key');
    if (raw == null) return [];
    return List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List).map((x) => Map<String, dynamic>.from(x)));
  }

  Future<void> _saveRows(String key, List<Map<String, dynamic>> rows) =>
      _store.setString('rows.$key', jsonEncode(rows));
}

class SyncConnection {
  final ApiClient api;
  void Function(String, String)? onClipboard;
  void Function()? onChanged;
  SyncConnection(this.api);
  Future<void> start() async {
    await api.setOnline(true);
    _log.info('Local device mode active; direct phone transport pending');
  }

  Future<void> stop() async => api.setOnline(false);
}
