import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'secure_store.dart';
import 'models.dart';
import 'bluetooth_transport.dart';
import 'secure_channel.dart';

Future<void> initBackend() async {}

class _DownloadBuffer {
  final bytes = <int>[];
  final completer = Completer<List<int>>();
}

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
  bool syncPreferencesCloudAvailable = false;
  final LocalTransportHost transport = LocalTransportHost();
  final WindowsSecureStore _secure = WindowsSecureStore();
  String? _pairingToken;
  final Map<String, _DownloadBuffer> _pendingDownloads = {};
  SharedPreferences get _store => _prefs!;
  String get _uid => user?.id ?? 'local-user';
  bool get isSignedIn => user != null;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _secure.attach(_prefs!);
    _pairingToken = await _secure.read(key: 'pixelbridge.transport.token') ??
        _randomToken();
    await _secure.write(
        key: 'pixelbridge.transport.token', value: _pairingToken!);
    transport.configureToken(_pairingToken!);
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
  String _randomToken() => base64Url
      .encode(List<int>.generate(32, (_) => Random.secure().nextInt(256)));
  Future<void> login(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty)
      throw ApiException(400, 'Enter your email and password.');
    final expected = await _secure.read(
        key: 'pixelbridge.password.${email.trim().toLowerCase()}');
    if (expected != null && expected != _passwordHash(password))
      throw ApiException(401, 'The password is incorrect.');
    await _secure.write(
        key: 'pixelbridge.password.${email.trim().toLowerCase()}',
        value: _passwordHash(password));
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
    await _store.setString('device.name', name);
    await _store.setString('device.model', model);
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

  Future<void> removeDevice(String id) async {
    if (id == deviceId)
      throw ApiException(
          400, 'You cannot remove the PC you are currently using.');
    final rows = _rows('devices')..removeWhere((r) => r['id'] == id);
    await _saveRows('devices', rows);
  }

  // Development transport compatibility: the Android companion versions already
  // installed during pairing only recognize this local-mode code. The encrypted
  // transport will replace this with a one-time device-key handshake.
  Future<Map<String, dynamic>> pairingCode() async {
    final code = (100000 + Random.secure().nextInt(900000)).toString();
    final expires = DateTime.now().add(const Duration(minutes: 5));
    _pairingToken = _randomToken();
    await _secure.write(
        key: 'pixelbridge.transport.token', value: _pairingToken!);
    transport.configureToken(_pairingToken!);
    await transport.start();
    await _store.setString('pairing.code', code);
    await _store.setInt('pairing.expires', expires.millisecondsSinceEpoch);
    return {'code': code, 'qrPayload': transport.payload(code)};
  }

  Future<void> completePairing(String code) async {
    final expiry = _store.getInt('pairing.expires') ?? 0;
    if (code.trim() != _store.getString('pairing.code') ||
        DateTime.now().millisecondsSinceEpoch > expiry)
      throw ApiException(400, 'That pairing code is invalid or expired.');
    await _store.setBool('pairing.complete', true);
  }

  Future<DashboardDto> dashboard() async {
    await _deduplicateDeviceRows();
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

  Future<List<NotificationDto>> notifications() async =>
      _rows('notifications').map(NotificationDto.fromRow).toList();
  Future<void> markRead(String id) async {
    final rows = _rows('notifications');
    final r = rows.where((x) => x['id'] == id).firstOrNull;
    if (r != null) {
      r['is_read'] = true;
      await _saveRows('notifications', rows);
    }
  }

  Future<void> markAllNotificationsRead() async {
    final rows = _rows('notifications');
    for (final row in rows) {
      row['is_read'] = true;
    }
    await _saveRows('notifications', rows);
  }

  Future<void> pushNotification(Map<String, dynamic> n) async {
    final app = '${n['appName'] ?? ''}'.trim().toLowerCase();
    final muted = (_store.getStringList('notifications.mutedApps') ?? [])
        .map((value) => value.toLowerCase())
        .toSet();
    if (app.isNotEmpty && muted.contains(app)) return;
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
  }

  Future<void> pushClipboard(String text, {String label = 'Device'}) async {
    await _store.setString('clipboard.latest', text);
    final history = clipboardHistory()..remove(text);
    history.insert(0, text);
    await _store.setString(
        'clipboard.history', jsonEncode(history.take(20).toList()));
  }

  List<String> clipboardHistory() {
    final raw = _store.getString('clipboard.history');
    if (raw == null) return [];
    return List<String>.from(jsonDecode(raw) as List);
  }

  Future<void> clearClipboardHistory() async {
    await _store.remove('clipboard.history');
  }

  Future<List<Map<String, dynamic>>> vaultEntries() async {
    final raw = await _secure.read(key: 'pixelbridge.vault.entries');
    if (raw == null || raw.isEmpty) return [];
    return List<Map<String, dynamic>>.from((jsonDecode(raw) as List)
        .map((entry) => Map<String, dynamic>.from(entry)));
  }

  Future<void> addVaultEntry(String title, String secret) async {
    final entries = await vaultEntries();
    entries.insert(0, {
      'id': 'vault-${DateTime.now().microsecondsSinceEpoch}',
      'title': title,
      'secret': secret,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    await _secure.write(
        key: 'pixelbridge.vault.entries',
        value: jsonEncode(entries.take(100).toList()));
  }

  Future<void> deleteVaultEntry(String id) async {
    final entries = await vaultEntries();
    entries.removeWhere((entry) => entry['id'] == id);
    await _secure.write(
        key: 'pixelbridge.vault.entries', value: jsonEncode(entries));
  }

  Future<void> reportBattery(int level, bool charging, double? temp) async {
    final rows = _rows('devices');
    final r = rows.where((x) => x['id'] == deviceId).firstOrNull;
    if (r != null) {
      r['battery_level'] = level;
      r['is_charging'] = charging;
      await _saveRows('devices', rows);
    }
  }

  Future<List<MediaItemDto>> mediaItems(String kind) async {
    final local = _mediaRows()
        .where((r) => r['kind'] == kind)
        .map(MediaItemDto.fromRow)
        .toList();
    final remote = phoneMedia(kind).asMap().entries.map((entry) {
      final r = entry.value;
      final millis =
          (r['date'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
      return MediaItemDto(
          'phone-$kind-${entry.key}',
          kind,
          r['name'] ?? 'Phone media',
          'phone:${r['media_id'] ?? r['uri'] ?? ''}',
          r['mime'],
          deviceId,
          (r['size'] as num?)?.toInt() ?? 0,
          DateTime.fromMillisecondsSinceEpoch(millis));
    });
    return [...local, ...remote]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<MediaItemDto> uploadMedia(File file, String kind,
      {String? mimeType}) async {
    if (!await file.exists())
      throw ApiException(400, 'The selected file no longer exists.');
    final size = await file.length();
    if (size > 250 * 1024 * 1024)
      throw ApiException(400, 'Files must be 250 MB or smaller.');
    return _addLocalMedia(file, kind, mimeType, size);
  }

  Future<void> uploadMediaToPhone(File file, String kind,
      {String? mimeType, String? fileName}) async {
    if (!await file.exists())
      throw ApiException(400, 'The selected file no longer exists.');
    final size = await file.length();
    if (size > 250 * 1024 * 1024)
      throw ApiException(400, 'Files must be 250 MB or smaller.');
    final requestId = 'upload-${DateTime.now().microsecondsSinceEpoch}';
    final name = fileName?.trim().isNotEmpty == true
        ? fileName!.trim()
        : file.uri.pathSegments.last;
    await transport.send({
      'type': 'media_upload_start',
      'requestId': requestId,
      'kind': kind,
      'name': name,
      'mime': mimeType ?? 'application/octet-stream'
    });
    final input = await file.open();
    try {
      while (true) {
        final chunk = await input.read(24 * 1024);
        if (chunk.isEmpty) break;
        await transport.send({
          'type': 'media_upload_chunk',
          'requestId': requestId,
          'data': base64Encode(chunk)
        });
      }
    } finally {
      await input.close();
    }
    await transport.send({'type': 'media_upload_end', 'requestId': requestId});
  }

  Future<List<int>> downloadMedia(MediaItemDto item) async => item.isPhoneMirror
      ? downloadPhoneMedia(item.objectPath.substring('phone:'.length))
      : File(item.objectPath.substring('local:'.length)).readAsBytes();

  Future<List<int>> downloadPhoneMedia(String mediaId) async {
    if (mediaId.isEmpty)
      throw ApiException(400, 'Phone media identifier is missing.');
    final requestId = 'download-${DateTime.now().microsecondsSinceEpoch}';
    final buffer = _DownloadBuffer();
    _pendingDownloads[requestId] = buffer;
    transport.send({
      'type': 'request_media_download',
      'requestId': requestId,
      'mediaId': mediaId
    });
    try {
      return await buffer.completer.future.timeout(const Duration(seconds: 45));
    } on TimeoutException {
      throw ApiException(408, 'The phone did not return the file in time.');
    } finally {
      _pendingDownloads.remove(requestId);
    }
  }

  void receiveMediaChunk(String requestId, String encoded) {
    final pending = _pendingDownloads[requestId];
    if (pending != null) pending.bytes.addAll(base64Decode(encoded));
  }

  void finishMediaDownload(String requestId, bool success, String? error) {
    final pending = _pendingDownloads[requestId];
    if (pending == null) return;
    if (success) {
      pending.completer.complete(List<int>.from(pending.bytes));
    } else {
      pending.completer.completeError(
          ApiException(500, error ?? 'Phone could not read this file.'));
    }
  }

  Future<void> deleteMedia(MediaItemDto item) async {
    final file = File(item.objectPath.substring('local:'.length));
    if (await file.exists()) await file.delete();
    final rows = _mediaRows()..removeWhere((r) => r['id'] == item.id);
    await _saveMediaRows(rows);
  }

  Future<void> renameMedia(MediaItemDto item, String fileName) async {
    final value = fileName.trim();
    if (value.isEmpty) throw ApiException(400, 'Enter a file name.');
    final rows = _mediaRows();
    final r = rows.where((x) => x['id'] == item.id).firstOrNull;
    if (r != null) {
      r['file_name'] = value;
      await _saveMediaRows(rows);
    }
  }

  Future<SyncPreferences> syncPreferences() async => SyncPreferences(
      windowsWrites: _store.getBool('sync.windows') ?? true,
      phoneWrites: _store.getBool('sync.phone') ?? true,
      mutedApps: _store.getStringList('notifications.mutedApps') ?? const []);
  Future<SyncPreferences> saveSyncPreferences(SyncPreferences value) async {
    await _store.setBool('sync.windows', value.windowsWrites);
    await _store.setBool('sync.phone', value.phoneWrites);
    await _store.setStringList('notifications.mutedApps', value.mutedApps);
    return value;
  }

  Future<List<PlanDto>> plans() async => [PlanDto(0, 'Local mode', 4, 0, true)];
  Future<String> stripeCheckout(int tier) async => throw ApiException(501,
      'Subscriptions will be handled directly by Microsoft Store and Google Play.');
  Future<Map<String, dynamic>> referrals() async =>
      {'code': '', 'shareUrl': '', 'signups': 0, 'rewarded': 0};
  Future<List<TicketDto>> tickets() async => [];
  Future<TicketDto> createTicket(String subject, String body) async =>
      throw ApiException(
          501, 'Support requests are not available in local mode.');
  Future<TicketDto> replyTicket(String id, String body) async =>
      throw ApiException(
          501, 'Support requests are not available in local mode.');
  Future<dynamic> post(String path, [Object? body]) async =>
      throw ApiException(501, 'Cloud services are disabled.');
  Future<void> recordRemoteNotification(Map<String, dynamic> n) async =>
      pushNotification(n);
  Future<void> acceptRemoteDevice(String name, String model) async =>
      _acceptRemoteDevice(name, model);

  Future<void> _acceptRemoteDevice(String name, String model) async {
    final rows = _rows('devices');
    final existing = rows
        .where((row) => row['platform'] == 'android')
        .where((row) => row['name'] == name || row['model'] == model)
        .firstOrNull;
    if (existing != null) {
      existing['name'] = name;
      existing['model'] = model;
      existing['is_online'] = true;
      existing['last_seen_at'] = DateTime.now().toUtc().toIso8601String();
      await _saveRows('devices', rows);
      await setDevice(existing['id']);
      return;
    }
    await ensureDevice(name, model, 1);
  }

  Future<void> _deduplicateDeviceRows() async {
    final rows = _rows('devices');
    final seen = <String>{};
    final deduplicated = <Map<String, dynamic>>[];
    for (final row in rows.reversed) {
      final platform = '${row['platform'] ?? ''}';
      final name = '${row['name'] ?? ''}'.trim().toLowerCase();
      final model = '${row['model'] ?? ''}'.trim().toLowerCase();
      final key = platform == 'android'
          ? '$platform|${name.isEmpty ? model : name}'
          : '${row['id']}';
      if (seen.add(key)) deduplicated.add(row);
    }
    if (deduplicated.length != rows.length) {
      await _saveRows('devices', deduplicated.reversed.toList());
    }
  }

  Future<void> saveRemoteContacts(List<dynamic> contacts) async =>
      _store.setString('contacts', jsonEncode(contacts));
  Future<void> savePhoneSnapshot(List<dynamic> calls, List<dynamic> media,
      [List<dynamic> messages = const [],
      List<dynamic> remoteNotifications = const []]) async {
    await _store.setString('phone.calls', jsonEncode(calls));
    await _store.setString('phone.media', jsonEncode(media));
    await _store.setString('phone.messages', jsonEncode(messages));
    final notifications = _rows('notifications')
      ..removeWhere((row) =>
          (row['app_name'] ?? '').toString().toLowerCase() == 'messages');
    for (final item in messages) {
      final row = Map<String, dynamic>.from(item);
      final date = (row['date'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch;
      notifications.add({
        'id': 'sms-${row['date']}',
        'app_name': 'Messages',
        'title': row['address'] ?? 'Unknown number',
        'body': row['body'] ?? '',
        'posted_at':
            DateTime.fromMillisecondsSinceEpoch(date).toUtc().toIso8601String(),
        'is_read': true
      });
    }
    await _saveRows('notifications', notifications);
    if (remoteNotifications.isNotEmpty) {
      final merged = _rows('notifications')
        ..removeWhere(
            (row) => '${row['id'] ?? ''}'.startsWith('phone-notification-'));
      for (final raw in remoteNotifications) {
        final item = Map<String, dynamic>.from(raw);
        final sourceId =
            '${item['id'] ?? DateTime.now().microsecondsSinceEpoch}';
        merged.add({
          'id': 'phone-notification-$sourceId',
          'app_name': item['app_name'] ?? '',
          'title': item['title'] ?? '',
          'body': item['body'] ?? '',
          'posted_at':
              item['posted_at'] ?? DateTime.now().toUtc().toIso8601String(),
          'is_read': item['is_read'] ?? false,
        });
      }
      await _saveRows('notifications', merged);
    }
  }

  List<Map<String, dynamic>> phoneCalls() {
    final raw = _store.getString('phone.calls');
    return raw == null
        ? []
        : List<Map<String, dynamic>>.from(
            (jsonDecode(raw) as List).map((x) => Map<String, dynamic>.from(x)));
  }

  List<Map<String, dynamic>> phoneMedia(String kind) {
    final raw = _store.getString('phone.media');
    if (raw == null) return [];
    return List<Map<String, dynamic>>.from((jsonDecode(raw) as List)
        .where((x) => x['kind'] == kind)
        .map((x) => Map<String, dynamic>.from(x)));
  }

  Future<List<Map<String, String>>> contacts() async {
    final raw = _store.getString('contacts');
    if (raw == null) return [];
    return List<Map<String, String>>.from(
        (jsonDecode(raw) as List).map((x) => Map<String, String>.from(x)));
  }

  Future<void> sendMessage(String recipient, String body) async {
    if (recipient.trim().isEmpty || body.trim().isEmpty)
      throw ApiException(400, 'Enter a recipient and message.');
    transport.send({
      'type': 'message',
      'recipient': recipient.trim(),
      'body': body.trim(),
      'sentAt': DateTime.now().toUtc().toIso8601String()
    });
  }

  void requestPhoneSnapshot() => transport.send({'type': 'request_snapshot'});
  void requestPhoneContacts() => transport.send({'type': 'request_contacts'});
  void sendPhoneCommand(String command,
          [Map<String, dynamic> args = const {}]) =>
      transport
          .send({'type': 'phone_command', 'command': command, 'args': args});
  Future<void> savePhoneStatus(Map<String, dynamic> status) =>
      _store.setString('phone.status', jsonEncode(status));
  Map<String, dynamic> phoneStatus() {
    final raw = _store.getString('phone.status');
    return raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw));
  }

  List<Map<String, dynamic>> healthHistory() {
    final raw = _store.getString('phone.health.history');
    if (raw == null) return [];
    return List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List).map((x) => Map<String, dynamic>.from(x)));
  }

  Future<void> saveHealthSample(Map<String, dynamic> sample) async {
    final rows = healthHistory();
    rows.insert(0, sample);
    await _store.setString(
        'phone.health.history', jsonEncode(rows.take(288).toList()));
  }

  Future<String> saveScreenCapture(String encoded) async {
    final root = Platform.environment['LOCALAPPDATA'] ?? Directory.current.path;
    final folder = Directory(
        '$root${Platform.pathSeparator}PixelBridge${Platform.pathSeparator}captures');
    await folder.create(recursive: true);
    final path =
        '${folder.path}${Platform.pathSeparator}capture-${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(path).writeAsBytes(base64Decode(encoded), flush: true);
    return path;
  }

  List<Map<String, dynamic>> phoneMessages() {
    final raw = _store.getString('phone.messages');
    return raw == null
        ? []
        : List<Map<String, dynamic>>.from(
            (jsonDecode(raw) as List).map((x) => Map<String, dynamic>.from(x)));
  }

  Future<void> clearPhoneMessages() =>
      _store.setString('phone.messages', jsonEncode(const []));
  Future<void> clearMessageLog() async {
    await clearPhoneMessages();
    final rows = _rows('notifications')
      ..removeWhere((row) =>
          (row['app_name'] ?? '').toString().toLowerCase() == 'messages');
    await _saveRows('notifications', rows);
  }

  List<Map<String, dynamic>> _rows(String key) {
    final raw = _store.getString('rows.$key');
    if (raw == null) return [];
    return List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List).map((x) => Map<String, dynamic>.from(x)));
  }

  Future<void> _saveRows(String key, List<Map<String, dynamic>> rows) =>
      _store.setString('rows.$key', jsonEncode(rows));
  List<Map<String, dynamic>> _mediaRows() => _rows('media');
  Future<void> _saveMediaRows(List<Map<String, dynamic>> rows) =>
      _saveRows('media', rows);
  Future<MediaItemDto> _addLocalMedia(
      File source, String kind, String? mimeType, int size) async {
    final root = Platform.environment['LOCALAPPDATA'] ?? Directory.current.path;
    final folder = Directory(
        '$root${Platform.pathSeparator}PixelBridge${Platform.pathSeparator}media${Platform.pathSeparator}$kind');
    await folder.create(recursive: true);
    final id = 'media-${DateTime.now().microsecondsSinceEpoch}';
    final name = source.uri.pathSegments.last;
    final target = File(
        '${folder.path}${Platform.pathSeparator}$id-${name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');
    await source.copy(target.path);
    final row = {
      'id': id,
      'kind': kind,
      'file_name': name,
      'object_path': 'local:${target.path}',
      'mime_type': mimeType,
      'device_id': deviceId,
      'size_bytes': size,
      'created_at': DateTime.now().toUtc().toIso8601String()
    };
    final rows = _mediaRows()..insert(0, row);
    await _saveMediaRows(rows);
    return MediaItemDto.fromRow(row);
  }
}

class SyncPreferences {
  final bool windowsWrites, phoneWrites;
  final List<String> mutedApps;
  const SyncPreferences(
      {required this.windowsWrites,
      required this.phoneWrites,
      this.mutedApps = const []});
  String get mode => switch ((windowsWrites, phoneWrites)) {
        (true, true) => 'Two-way sync',
        (true, false) => 'Windows to phone',
        (false, true) => 'Phone to Windows',
        _ => 'View only'
      };
}

class SyncConnection {
  final ApiClient api;
  void Function(NotificationDto)? onNotification;
  void Function(String, String)? onClipboard;
  void Function(String, int, bool)? onBattery;
  void Function(String, bool)? onCommandResult;
  void Function(String)? onScreenCapture;
  void Function()? onChanged;
  SyncConnection(this.api);
  Future<void> start() async {
    api.transport.onConnectionChanged = (connected) async {
      await api.setOnline(connected);
      onChanged?.call();
    };
    api.transport.onMessage = (message) async {
      final type = message['type'];
      if (type == 'hello') {
        await api.acceptRemoteDevice(
            message['name'] ?? 'Android phone', message['model'] ?? 'Android');
        await api.transport.send({'type': 'hello_ack', 'protocol': 1,
          'serverTime': DateTime.now().toUtc().toIso8601String()});
        api.transport.send({'type': 'request_contacts'});
        api.transport.send({'type': 'request_snapshot'});
      }
      if (type == 'ping') {
        api.transport.send({'type': 'pong', 'at': DateTime.now().toUtc().toIso8601String()});
      }
      if (type == 'contacts') {
        await api.saveRemoteContacts(
            List<dynamic>.from(message['contacts'] ?? const []));
        onChanged?.call();
      }
      if (type == 'notification') {
        final payload = Map<String, dynamic>.from(message['payload'] ?? {});
        await api.recordRemoteNotification(payload);
        onChanged?.call();
        onNotification?.call(NotificationDto.fromRow({
          'id': 'remote',
          'app_name': payload['appName'] ?? '',
          'title': payload['title'] ?? '',
          'body': payload['body'] ?? '',
          'posted_at':
              payload['postedAt'] ?? DateTime.now().toUtc().toIso8601String(),
          'is_read': false
        }));
      }
      if (type == 'clipboard') {
        onClipboard?.call(
            message['content'] ?? '', message['source'] ?? 'phone');
      }
      if (type == 'battery') {
        final sample = {
          'deviceId': message['deviceId'] ?? '',
          'level': message['level'] ?? 0,
          'charging': message['charging'] ?? false,
          'temperature': message['temperature'],
          'recordedAt':
              message['recordedAt'] ?? DateTime.now().toUtc().toIso8601String(),
        };
        await api.saveHealthSample(sample);
        onBattery?.call(sample['deviceId'] as String, sample['level'] as int,
            sample['charging'] as bool);
        onChanged?.call();
      }
      if (type == 'phone_snapshot') {
        await api.savePhoneSnapshot(
            List<dynamic>.from(message['calls'] ?? const []),
            List<dynamic>.from(message['media'] ?? const []),
            List<dynamic>.from(message['messages'] ?? const []),
            List<dynamic>.from(message['notifications'] ?? const []));
        onChanged?.call();
      }
      if (type == 'phone_status') {
        await api.savePhoneStatus(
            Map<String, dynamic>.from(message['wifi'] ?? const {}));
        onChanged?.call();
      }
      if (type == 'phone_command_result') {
        onCommandResult?.call(
            message['command'] ?? '', message['success'] == true);
      }
      if (type == 'screen_capture') {
        final encoded = '${message['image'] ?? ''}';
        if (encoded.isNotEmpty) {
          final path = await api.saveScreenCapture(encoded);
          onScreenCapture?.call(path);
        }
      }
      if (type == 'media_chunk') {
        final id = '${message['requestId'] ?? ''}';
        api.receiveMediaChunk(id, '${message['data'] ?? ''}');
      }
      if (type == 'media_download_end') {
        final id = '${message['requestId'] ?? ''}';
        api.finishMediaDownload(
            id, message['success'] == true, message['error']?.toString());
      }
    };
    await api.transport.start();
    await api.setOnline(true);
  }

  Future<void> stop() async {
    await api.transport.stop();
    await api.setOnline(false);
  }
}

class LocalTransportHost {
  LocalTransportHost();
  final BluetoothFallbackHost bluetooth = BluetoothFallbackHost();
  HttpServer? _server;
  String? _token;
  String _host = '127.0.0.1';
  final _hosts = <String>[];
  final clients = <WebSocket>[];
  void Function(Map<String, dynamic>)? onMessage;
  void Function(bool)? onConnectionChanged;
  void configureToken(String value) {
    _token = value;
    bluetooth.token = value;
  }

  Future<void> start() async {
    if (_server != null) return;
    // Generate an in-memory bootstrap token if the host is started before the
    // user opens the pairing screen. It is never derived from the hostname.
    _token ??= base64UrlEncode(
        List<int>.generate(32, (_) => Random.secure().nextInt(256)));
    bluetooth.token = _token;
    // BluetoothFallbackHost has already authenticated and decrypted the
    // message with the configured transport token. Do not require a second
    // plaintext token field on every message; most protocol messages do not
    // carry one, which previously caused Bluetooth sync to stop after hello.
    bluetooth.onMessage = (message) => onMessage?.call(message);
    await bluetooth.start();
    final candidates = <String>[];
    for (final network
        in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final address in network.addresses) {
        if (!address.isLoopback && !address.address.startsWith('169.254.'))
          candidates.add(address.address);
      }
    }
    for (final address in candidates) {
      if (address.startsWith('10.') ||
          address.startsWith('192.168.') ||
          RegExp(r'^172\.(1[6-9]|2[0-9]|3[0-1])\.').hasMatch(address)) {
        _host = address;
        if (!_hosts.contains(address)) _hosts.add(address);
      }
    }
    for (final address in candidates) {
      if (!_hosts.contains(address)) _hosts.add(address);
    }
    if (_host == '127.0.0.1' && _hosts.isNotEmpty) _host = _hosts.first;
    try {
      _server =
          await HttpServer.bind(InternetAddress.anyIPv4, 49673, shared: true);
    } catch (_) {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0, shared: true);
    }
    _server!.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      clients.add(socket);
      onConnectionChanged?.call(true);
      socket.listen((raw) async {
        final m = await SecureChannel.open(raw.toString(), _token!);
        if (m != null) onMessage?.call(m);
      }, onDone: () {
        clients.remove(socket);
        onConnectionChanged?.call(clients.isNotEmpty);
      });
    });
  }

  String payload(String code) =>
      'pixelbridge://pair?code=$code&host=$_host&hosts=${Uri.encodeQueryComponent(_hosts.join(','))}&port=${_server?.port ?? 0}&token=$_token';
  Future<void> send(Map<String, dynamic> message) async {
    final payload = await SecureChannel.seal(message, _token!);
    for (final client in List<WebSocket>.from(clients)) {
      client.add(payload);
    }
    bluetooth.send(message);
  }

  Future<void> stop() async {
    for (final c in clients) {
      await c.close();
    }
    clients.clear();
    await _server?.close();
    _server = null;
    await bluetooth.stop();
  }
}
