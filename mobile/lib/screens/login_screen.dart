import 'package:flutter/material.dart';
import '../core/api.dart';

class LoginScreen extends StatefulWidget {
  final ApiClient api; final VoidCallback onSignedIn; final String? fingerprint;
  const LoginScreen({super.key, required this.api, required this.onSignedIn, this.fingerprint});
  @override State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();
  bool _busy = false; String? _error;

  Future<void> _submit() async {
    setState(() { _busy = true; _error = null; });
    try {
      await widget.api.continueWithLocalIdentity(_name.text);
      widget.onSignedIn();
    } on ApiException catch (e) { setState(() => _error = e.message); }
    catch (e) { setState(() => _error = 'Cannot reach PixelBridge. Check your connection.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Icon(Icons.link_rounded, size: 48, color: t.colorScheme.primary),
          const SizedBox(height: 12),
          Text('PixelBridge', textAlign: TextAlign.center, style: t.textTheme.headlineMedium),
          Text('Private device mode — your phone remains the source of truth', textAlign: TextAlign.center, style: t.textTheme.bodyMedium),
          const SizedBox(height: 24),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your name')),
          const SizedBox(height: 8),
          const Text('No message, contact, photo, or file content is uploaded to a cloud database.'),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: t.colorScheme.error))),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Starting…' : 'Use this device')),
        ]),
      ))),
    );
  }
}
