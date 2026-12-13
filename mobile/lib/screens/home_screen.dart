import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../services/battery_monitor.dart';
import '../services/device_bootstrap.dart';
import '../services/native_bridge.dart';
import 'support_screen.dart';

class HomeScreen extends StatefulWidget {
  final ApiClient api;
  final VoidCallback onSignOut;
  const HomeScreen({super.key, required this.api, required this.onSignOut});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final SyncConnection _sync = SyncConnection(widget.api);
  late final BatteryMonitor _battery = BatteryMonitor(widget.api);
  DashboardDto? _dash;
  bool _notifAccess = false;
  String? _error;
  int _tab = 0;
  Timer? _reconnectTimer;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      await DeviceBootstrap.ensureRegistered(widget.api);
      await NativeBridge.requestBluetoothPermissions();
      // A stale PC address must not keep the phone on the loading spinner.
      // Pairing can be retried from the rendered home screen.
      try {
        await widget.api.reconnectSavedPairing();
      } catch (_) {
        // Continue booting offline so the user can scan a new QR code.
      }
      _notifAccess = await NativeBridge.hasNotificationAccess();
      NativeBridge.forwardNotifications(widget.api);
      _battery.start();
      _sync.onClipboard = (content, source) {
        if (source != widget.api.deviceId) NativeBridge.setClipboard(content);
      };
      _sync.onChanged = _refresh;
      try {
        await _sync.start();
      } catch (_) {
        // The dashboard remains usable while the transport is unavailable.
      }
      _reconnectTimer ??=
          Timer.periodic(const Duration(seconds: 12), (_) async {
        if (!widget.api.isTransportConnected) {
          try {
            await widget.api.reconnectSavedPairing();
          } catch (_) {
            // Keep retrying while the phone moves between Wi-Fi networks.
          }
        }
      });
      await _refresh();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _refresh() async {
    final d = await widget.api.dashboard();
    if (mounted) setState(() => _dash = d);
  }

  Future<void> _sendClipboard() async {
    final text = await NativeBridge.getClipboard();
    if (text == null || text.isEmpty) return;
    try {
      await widget.api.pushClipboard(text, label: 'Phone');
      _toast('Clipboard sent to your PC');
    } on ApiException catch (e) {
      _toast(e.needsUpgrade ? 'Clipboard sync is a Pro feature' : e.message);
      if (e.needsUpgrade) setState(() => _tab = 2);
    }
  }

  Future<void> _scanToPair() async {
    final code = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const _Scanner()));
    if (code == null) return;
    try {
      await widget.api.completePairing(code);
      widget.api.pushContacts(await NativeBridge.getContacts());
      widget.api.pushPhoneSnapshot(
          calls: await NativeBridge.getCallLog(),
          media: await NativeBridge.getMedia());
      _toast('Paired with your PC');
      await _refresh();
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _enterCode() async {
    final c = TextEditingController();
    final code = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Enter pairing code'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text(
                    'Scan the QR code inside PixelBridge. If you paste a pairing link, include the full pixelbridge:// URL; the six-digit label alone is only a confirmation code.'),
                const SizedBox(height: 10),
                TextField(
                    controller: c,
                    keyboardType: TextInputType.url,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        hintText: 'pixelbridge://pair?...')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, c.text),
                    child: const Text('Pair'))
              ],
            ));
    if (code == null || code.trim().isEmpty) return;
    try {
      await widget.api.completePairing(code);
      widget.api.pushContacts(await NativeBridge.getContacts());
      widget.api.pushPhoneSnapshot(
          calls: await NativeBridge.getCallLog(),
          media: await NativeBridge.getMedia());
      _toast('Paired with your PC');
      await _refresh();
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _battery.stop();
    _sync.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_error != null) {
      body = Center(child: Text(_error!));
    } else if (_dash == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final pages = [_overview(), SupportScreen(api: widget.api)];
      body = pages[_tab];
    }
    return Scaffold(
      appBar: AppBar(title: const Text('PixelBridge'), actions: [
        IconButton(icon: const Icon(Icons.logout), onPressed: widget.onSignOut)
      ]),
      body: body,
      bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.devices), label: 'Devices'),
            NavigationDestination(
                icon: Icon(Icons.support_agent), label: 'Support'),
          ]),
    );
  }

  Widget _overview() {
    final d = _dash!;
    final t = Theme.of(context);
    return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (!_notifAccess)
            Card(
                color: t.colorScheme.errorContainer,
                child: const ListTile(
                    title: Text('Allow notification access'),
                    subtitle: Text(
                        'Needed to show your phone notifications on your PC'),
                    trailing: FilledButton(
                        onPressed: NativeBridge.openNotificationAccessSettings,
                        child: Text('Allow')))),
          Card(
              child: ListTile(
                  title: Text(
                      '${d.entitlement.planName}${d.entitlement.isTrial ? ' trial' : ''}'),
                  subtitle: Text(d.entitlement.expiresAt == null
                      ? (d.entitlement.tier > 0 ? 'No expiry' : 'Free plan')
                      : 'Until ${d.entitlement.expiresAt!.toLocal().toString().split(' ').first}'))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: FilledButton.icon(
                    onPressed: _scanToPair,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan QR'))),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: _enterCode,
                    icon: const Icon(Icons.pin),
                    label: const Text('Enter code'))),
          ]),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: _sendClipboard,
              icon: const Icon(Icons.content_paste_go),
              label: const Text('Send clipboard to PC')),
          const SizedBox(height: 16),
          Text('Your devices', style: t.textTheme.titleMedium),
          for (final dev in d.devices)
            Card(
                child: ListTile(
                    leading: Icon(dev.isAndroid
                        ? Icons.smartphone
                        : Icons.laptop_windows),
                    title: Text(dev.name),
                    subtitle: Text(dev.isOnline ? 'Online' : 'Offline'),
                    trailing: dev.batteryLevel == null
                        ? null
                        : Text(
                            '${dev.batteryLevel}%${dev.isCharging ? ' ⚡' : ''}'))),
          Text(
              '${d.devices.length} of ${d.entitlement.maxDevices} devices used',
              style: t.textTheme.bodySmall),
        ]));
  }
}

class _Scanner extends StatefulWidget {
  const _Scanner();

  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;
  bool _cameraReady = false;
  bool _checkingCamera = true;

  @override
  void initState() {
    super.initState();
    _prepareCamera();
  }

  Future<void> _prepareCamera() async {
    var granted = await NativeBridge.requestCameraPermission();
    if (!granted) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      granted = await NativeBridge.requestCameraPermission();
    }
    if (mounted) {
      setState(() {
        _cameraReady = granted;
        _checkingCamera = false;
      });
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    final parsed = raw == null ? null : Uri.tryParse(raw);
    final code = raw != null && RegExp(r'^\d{6}$').hasMatch(raw.trim())
        ? raw.trim()
        : parsed?.queryParameters['code'];
    if (code == null || !RegExp(r'^\d{6}$').hasMatch(code)) return;

    _handled = true;
    await _controller.stop();
    if (mounted) Navigator.of(context).pop(raw);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Scan the code on your PC')),
        body: _checkingCamera
            ? const Center(child: CircularProgressIndicator())
            : _cameraReady
                ? MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                    errorBuilder: (context, error, child) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.camera_alt_outlined, size: 56),
                            const SizedBox(height: 16),
                            const Text(
                              'Unable to start the QR scanner',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${error.errorCode}: ${error.errorDetails ?? 'The camera preview could not be opened.'}',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Use Enter code and paste the full pixelbridge:// pairing link from the Windows app if scanning is unavailable.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Back to pairing'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Padding(
                        padding: const EdgeInsets.all(24),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.camera_alt_outlined, size: 56),
                          const SizedBox(height: 16),
                          const Text(
                              'Camera access is required to scan the pairing QR code.',
                              textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                              onPressed: _prepareCamera,
                              child: const Text('Allow camera access')),
                          TextButton(
                              onPressed: NativeBridge.openAppSettings,
                              child: const Text('Open Android app settings')),
                        ]))),
      );
}
