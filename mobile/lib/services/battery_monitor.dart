import 'dart:async';
import 'package:battery_plus/battery_plus.dart';
import 'package:logging/logging.dart';
import '../core/api.dart';

/// Reports battery on every state change and at most every 5 minutes otherwise.
class BatteryMonitor {
  final ApiClient api; final _battery = Battery(); final _log = Logger('BatteryMonitor');
  StreamSubscription? _sub; Timer? _timer; int? _lastLevel;
  BatteryMonitor(this.api);

  void start() {
    _sub = _battery.onBatteryStateChanged.listen((_) => report());
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => report());
    report();
  }

  Future<void> report() async {
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      _lastLevel = level;
      await api.reportBattery(level, state == BatteryState.charging || state == BatteryState.full, null);
    } catch (e) { _log.warning('Battery report failed: $e'); }
  }

  int? get lastLevel => _lastLevel;
  void stop() { _sub?.cancel(); _timer?.cancel(); }
}
