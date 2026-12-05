import 'dart:async';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import '../core/api.dart';

/// Polls the Windows clipboard (1s) and pushes changes; applies remote changes without echoing them back.
class WindowsClipboardSync {
  final ApiClient api; Timer? _timer; String? _last; bool enabled = true;
  final _log = Logger('Clipboard');
  WindowsClipboardSync(this.api);

  void start() => _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());

  Future<void> _tick() async {
    if (!enabled) return;
    ClipboardData? data;
    try {
      data = await Clipboard.getData(Clipboard.kTextPlain);
    } on PlatformException catch (error) {
      _log.fine('Clipboard is temporarily unavailable: $error');
      return;
    }
    final text = data?.text;
    if (text == null || text.isEmpty || text == _last) return;
    _last = text;
    try { await api.pushClipboard(text, label: 'PC'); }
    on ApiException catch (e) { if (e.needsUpgrade) { enabled = false; _log.info('Clipboard sync disabled: plan does not include it'); } }
  }

  Future<void> applyRemote(String text) async { _last = text; await Clipboard.setData(ClipboardData(text: text)); }
  void stop() => _timer?.cancel();
}
