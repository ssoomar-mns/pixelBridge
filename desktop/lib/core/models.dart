class UserDto {
  final String id, email, displayName, role, referralCode;
  UserDto(this.id, this.email, this.displayName, this.role, this.referralCode);
}

class DeviceDto {
  final String id, name, model;
  final int platform;
  final int? batteryLevel;
  final bool isCharging, isOnline;
  final DateTime? lastSeenAt;
  DeviceDto(this.id, this.name, this.model, this.platform, this.batteryLevel,
      this.isCharging, this.isOnline, this.lastSeenAt);
  bool get isAndroid => platform == 1;
  factory DeviceDto.fromRow(Map<String, dynamic> r) => DeviceDto(
      r['id'],
      r['name'] ?? '',
      r['model'] ?? '',
      r['platform'] == 'android' ? 1 : 2,
      r['battery_level'],
      r['is_charging'] ?? false,
      r['is_online'] ?? false,
      r['last_seen_at'] == null ? null : DateTime.parse(r['last_seen_at']));
}

class NotificationDto {
  final String id, appName, title, body;
  final DateTime postedAt;
  bool isRead;
  NotificationDto(
      this.id, this.appName, this.title, this.body, this.postedAt, this.isRead);
  factory NotificationDto.fromRow(Map<String, dynamic> r) => NotificationDto(
      r['id'],
      r['app_name'] ?? '',
      r['title'] ?? '',
      r['body'] ?? '',
      DateTime.parse(r['posted_at']),
      r['is_read'] ?? false);
}

class MediaItemDto {
  final String id, kind, fileName, objectPath;
  final String? mimeType, deviceId;
  final int sizeBytes;
  final DateTime createdAt;

  MediaItemDto(this.id, this.kind, this.fileName, this.objectPath,
      this.mimeType, this.deviceId, this.sizeBytes, this.createdAt);

  bool get isPendingSync => objectPath.startsWith('local:');
  bool get isPhoneMirror => objectPath.startsWith('phone:');

  factory MediaItemDto.fromRow(Map<String, dynamic> row) => MediaItemDto(
        row['id'],
        row['kind'],
        row['file_name'],
        row['object_path'],
        row['mime_type'],
        row['device_id'],
        row['size_bytes'] ?? 0,
        DateTime.parse(row['created_at']),
      );
}

/// Mirrors the website's plan rules: Pro during the 14-day trial or with lifetime access, otherwise Free.
class EntitlementDto {
  final int tier;
  final String planName;
  final bool isTrial, clipboardSync;
  final int maxDevices;
  final DateTime? expiresAt;
  EntitlementDto(this.tier, this.planName, this.isTrial, this.clipboardSync,
      this.maxDevices, this.expiresAt);
  factory EntitlementDto.fromProfile(Map<String, dynamic> p, {DateTime? now}) {
    final lifetime = p['lifetime_pro'] == true;
    final ends = DateTime.parse(p['trial_ends_at']);
    final inTrial = ends.isAfter(now ?? DateTime.now());
    if (lifetime)
      return EntitlementDto(1, 'Pro (lifetime)', false, true, 4, null);
    if (inTrial) return EntitlementDto(1, 'Pro', true, true, 4, ends);
    return EntitlementDto(0, 'Free', false, false, 2, null);
  }
}

class DashboardDto {
  final UserDto user;
  final EntitlementDto entitlement;
  final List<DeviceDto> devices;
  final int unread;
  final String? latestClipboard;
  DashboardDto(this.user, this.entitlement, this.devices, this.unread,
      this.latestClipboard);
}

class PlanDto {
  final int tier;
  final String name;
  final int maxDevices;
  final double monthlyPriceUsd;
  final bool clipboardSync;
  PlanDto(this.tier, this.name, this.maxDevices, this.monthlyPriceUsd,
      this.clipboardSync);
}

class TicketDto {
  final String id, subject;
  final int status;
  final List<Map<String, dynamic>> messages;
  TicketDto(this.id, this.subject, this.status, this.messages);
  static const _statuses = ['open', 'pending', 'resolved', 'closed'];
  static const statusNames = [
    'Waiting on support',
    'Waiting on you',
    'Resolved',
    'Closed'
  ];
  String get statusName => statusNames[status];
  factory TicketDto.fromRow(Map<String, dynamic> r) {
    final msgs = List<Map<String, dynamic>>.from(r['ticket_messages'] ?? [])
      ..sort((a, b) =>
          (a['created_at'] as String).compareTo(b['created_at'] as String));
    return TicketDto(
        r['id'],
        r['subject'],
        _statuses.indexOf(r['status']).clamp(0, 3),
        msgs
            .map((m) =>
                {'fromStaff': m['from_staff'] == true, 'body': m['body']})
            .toList());
  }
}
