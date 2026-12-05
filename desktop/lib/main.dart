import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/material.dart' show Material, MaterialApp;
import 'package:local_notifier/local_notifier.dart';
import 'package:logging/logging.dart';
import 'core/api.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((r) => debugPrint('${r.level.name} ${r.loggerName}: ${r.message}'));
  WidgetsFlutterBinding.ensureInitialized();
  await localNotifier.setup(appName: 'PixelBridge');
  await initBackend();
  final api = ApiClient();
  await api.load();
  runApp(PixelBridgeDesktop(api: api));
}

class PixelBridgeDesktop extends StatefulWidget {
  final ApiClient api;
  const PixelBridgeDesktop({super.key, required this.api});
  @override State<PixelBridgeDesktop> createState() => _State();
}

class _State extends State<PixelBridgeDesktop> {
  @override
  Widget build(BuildContext context) {
    if (!widget.api.isSignedIn) {
      return MaterialApp(theme: PixelTheme.light(), darkTheme: PixelTheme.dark(), debugShowCheckedModeBanner: false,
          home: LoginScreen(api: widget.api, onSignedIn: () => setState(() {})));
    }
    return FluentApp(
      title: 'PixelBridge', debugShowCheckedModeBanner: false, themeMode: ThemeMode.dark,
      theme: FluentThemeData(accentColor: Colors.teal, brightness: Brightness.light),
      darkTheme: FluentThemeData(accentColor: Colors.teal, brightness: Brightness.dark),
      builder: (ctx, child) => DefaultTextStyle(
        style: const TextStyle(color: Color(0xFFF2F6F6)),
        child: Material(child: child ?? const SizedBox.shrink()),
      ),
      home: Shell(api: widget.api, onSignOut: () async { await widget.api.signOut(); setState(() {}); }),
    );
  }
}
