import 'package:fluent_ui/fluent_ui.dart';
import '../core/api.dart';

class SettingsScreen extends StatefulWidget {
  final ApiClient api;
  final SyncPreferences preferences;
  final ValueChanged<SyncPreferences> onChanged;
  final VoidCallback onHome;

  const SettingsScreen({
    super.key,
    required this.api,
    required this.preferences,
    required this.onChanged,
    required this.onHome,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SyncPreferences _value = widget.preferences;
  late final TextEditingController _mutedController =
      TextEditingController(text: widget.preferences.mutedApps.join(', '));
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _mutedController.dispose();
    super.dispose();
  }

  Future<void> _save(SyncPreferences value) async {
    setState(() {
      _value = value;
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.api.saveSyncPreferences(value);
      widget.onChanged(saved);
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _value = widget.preferences;
          _error = error.message;
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ScaffoldPage.scrollable(
        header: PageHeader(
          leading: IconButton(
            icon: const Icon(FluentIcons.back),
            onPressed: widget.onHome,
          ),
          title: const Text('Settings'),
        ),
        children: [
          Text('Device sync permissions',
              style: FluentTheme.of(context)
                  .typography
                  .subtitle
                  ?.copyWith(color: const Color(0xFFF2F6F6))),
          const SizedBox(height: 6),
          const Text(
              'Choose where items can be created, renamed, or deleted. Reads and downloads remain available on both devices.',
              style: TextStyle(color: Color(0xFFB7C7C8))),
          const SizedBox(height: 18),
          Card(
              child: Column(children: [
            _permission(
              icon: FluentIcons.t_v_monitor,
              title: 'Allow changes from this Windows PC',
              description:
                  'Add, rename, and delete photos, music, and files on Windows and reflect those changes on your phone.',
              value: _value.windowsWrites,
              onChanged: (enabled) => _save(SyncPreferences(
                  windowsWrites: enabled, phoneWrites: _value.phoneWrites)),
            ),
            const Divider(),
            _permission(
              icon: FluentIcons.cell_phone,
              title: 'Allow changes from your phone',
              description:
                  'Changes made on your phone are reflected in PixelBridge on Windows.',
              value: _value.phoneWrites,
              onChanged: (enabled) => _save(SyncPreferences(
                  windowsWrites: _value.windowsWrites, phoneWrites: enabled)),
            ),
          ])),
          const SizedBox(height: 16),
          Card(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                const Text('Notification rules',
                    style: TextStyle(
                        color: Color(0xFFF2F6F6),
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                const Text(
                    'Mute notification sources by app name. Separate multiple apps with commas.',
                    style: TextStyle(color: Color(0xFFB7C7C8))),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: TextBox(
                          controller: _mutedController,
                          placeholder: 'Example: Outlook, Teams')),
                  const SizedBox(width: 10),
                  FilledButton(
                      onPressed: _saving ? null : _saveMutedApps,
                      child: const Text('Save')),
                ]),
              ])),
          const SizedBox(height: 16),
          InfoBar(
            title: Text(_value.mode),
            content: Text(_modeDescription),
            severity: _value.windowsWrites || _value.phoneWrites
                ? InfoBarSeverity.info
                : InfoBarSeverity.warning,
          ),
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: InfoBar(
              title: Text('Saved locally'),
              content: Text(
                  'These permissions are stored on this PC and applied to the direct PixelBridge phone connection. No cloud database is required.'),
              severity: InfoBarSeverity.info,
            ),
          ),
          if (_saving)
            const Padding(
                padding: EdgeInsets.only(top: 16), child: ProgressBar()),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 16),
                child: InfoBar(
                  title: const Text('Could not save sync settings'),
                  content: Text(_error!),
                  severity: InfoBarSeverity.error,
                )),
        ],
      );

  Widget _permission(
          {required IconData icon,
          required String title,
          required String description,
          required bool value,
          required ValueChanged<bool> onChanged}) =>
      Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: FluentTheme.of(context)
                      .accentColor
                      .withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: FluentTheme.of(context).accentColor)),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFF2F6F6))),
                  const SizedBox(height: 3),
                  Text(description,
                      style: const TextStyle(color: Color(0xFFB7C7C8))),
                ])),
            const SizedBox(width: 16),
            ToggleSwitch(checked: value, onChanged: _saving ? null : onChanged),
          ]));

  Future<void> _saveMutedApps() async {
    final apps = _mutedController.text
        .split(',')
        .map((value) => value.trim().toLowerCase())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
    await _save(SyncPreferences(
        windowsWrites: _value.windowsWrites,
        phoneWrites: _value.phoneWrites,
        mutedApps: apps));
  }

  String get _modeDescription =>
      switch ((_value.windowsWrites, _value.phoneWrites)) {
        (true, true) =>
          'Changes flow in both directions between Windows and your phone.',
        (true, false) =>
          'Only changes made on Windows are synchronized. Phone editing is disabled.',
        (false, true) =>
          'Windows is read-only. Make changes on your phone and they will appear here.',
        _ => 'Both devices are read-only until you enable a direction.',
      };
}
