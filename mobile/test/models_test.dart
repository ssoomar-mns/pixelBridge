import 'package:flutter_test/flutter_test.dart';
import 'package:pixelbridge_mobile/core/models.dart';

void main() {
  final now = DateTime.utc(2026, 1, 10);
  test('trial gives Pro with 4 devices', () {
    final e = EntitlementDto.fromProfile({'trial_ends_at': '2026-01-15T00:00:00Z', 'lifetime_pro': false}, now: now);
    expect(e.tier, 1); expect(e.isTrial, true); expect(e.maxDevices, 4);
  });
  test('after trial drops to Free with 2 devices and no clipboard', () {
    final e = EntitlementDto.fromProfile({'trial_ends_at': '2026-01-09T00:00:00Z', 'lifetime_pro': false}, now: now);
    expect(e.tier, 0); expect(e.maxDevices, 2); expect(e.clipboardSync, false);
  });
  test('lifetime stays Pro', () {
    final e = EntitlementDto.fromProfile({'trial_ends_at': '2020-01-01T00:00:00Z', 'lifetime_pro': true}, now: now);
    expect(e.tier, 1); expect(e.isTrial, false);
  });
  test('device row maps platform', () {
    final d = DeviceDto.fromRow({'id': 'x', 'name': 'Pixel', 'model': 'Pixel 10', 'platform': 'android', 'battery_level': 80});
    expect(d.isAndroid, true); expect(d.batteryLevel, 80);
  });
}
