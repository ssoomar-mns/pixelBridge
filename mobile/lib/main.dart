import 'dart:async';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'core/api.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'services/device_bootstrap.dart';

Future<void> main() async {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((r) => debugPrint('${r.level.name} ${r.loggerName}: ${r.message}'));
  WidgetsFlutterBinding.ensureInitialized();
  await initBackend();
  final api = ApiClient();
  await api.load();
  runApp(PixelBridgeMobile(api: api));
}

class PixelBridgeMobile extends StatefulWidget {
  final ApiClient api;
  const PixelBridgeMobile({super.key, required this.api});
  @override State<PixelBridgeMobile> createState() => _State();
}

class _State extends State<PixelBridgeMobile> {
  String? _fp;
  @override void initState() { super.initState(); DeviceBootstrap.fingerprint().then((v) => setState(() => _fp = v)); }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PixelBridge', theme: PixelTheme.light(), darkTheme: PixelTheme.dark(), debugShowCheckedModeBanner: false,
    home: widget.api.isSignedIn
        ? HomeScreen(api: widget.api, onSignOut: () async { await widget.api.signOut(); setState(() {}); })
        : LoginScreen(api: widget.api, fingerprint: _fp, onSignedIn: () => setState(() {})),
  );
}
