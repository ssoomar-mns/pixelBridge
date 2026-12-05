import 'dart:convert';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:device_info_plus/device_info_plus.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../services/windows_clipboard.dart';
import 'settings_screen.dart';
import 'support_screen.dart';
import 'media_library_screen.dart';

class Shell extends StatefulWidget {
  final ApiClient api;
  final VoidCallback onSignOut;
  const Shell({super.key, required this.api, required this.onSignOut});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _lightText = Color(0xFFF2F6F6);
  static const _mutedText = Color(0xFFB7C7C8);
  late final SyncConnection _sync = SyncConnection(widget.api);
  late final WindowsClipboardSync _clip = WindowsClipboardSync(widget.api);
  DashboardDto? _dash;
  List<NotificationDto> _notifs = [];
  Map<String, dynamic>? _pairing;
  int _index = 0;
  int _homeTab = 0;
  String? _error;
  SyncPreferences _preferences =
      const SyncPreferences(windowsWrites: true, phoneWrites: true);
  NotificationDto? _selectedConversation;
  String? _sentReply;
  List<Map<String, dynamic>> _phoneCalls = [];
  List<Map<String, dynamic>> _phoneMedia = [];
  List<Map<String, dynamic>> _phoneFiles = [];
  List<Map<String, dynamic>> _phoneMessages = [];
  Map<String, dynamic> _phoneStatus = {};
  String _ringerMode = 'normal';
  bool _dndEnabled = false;
  List<String> _clipboardHistory = [];
  DateTime? _lastRefreshAt;
  String? _selectedPhoneId;
  List<Map<String, dynamic>> _vaultEntries = [];
  List<Map<String, dynamic>> _healthHistory = [];
  final TextEditingController _vaultTitleController = TextEditingController();
  final TextEditingController _vaultSecretController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      final w = await DeviceInfoPlugin().windowsInfo;
      await widget.api.ensureDevice(w.computerName, w.productName, 2);
      _sync.onNotification = (n) {
        setState(() => _notifs.insert(0, n));
        LocalNotification(title: '${n.appName}: ${n.title}', body: n.body)
            .show();
      };
      _sync.onClipboard = (content, source) {
        if (source != widget.api.deviceId) _clip.applyRemote(content);
      };
      _sync.onCommandResult = (command, success) {
        if (mounted)
          displayInfoBar(context,
              builder: (_, close) => InfoBar(
                  title: Text(
                      success ? 'Phone updated' : 'Phone permission required'),
                  content: Text(success
                      ? 'Applied: $command'
                      : 'Open PixelBridge permissions on your phone and allow this control.'),
                  severity: success
                      ? InfoBarSeverity.success
                      : InfoBarSeverity.warning,
                  onClose: close));
      };
      _sync.onScreenCapture = (path) {
        if (!mounted) return;
        displayInfoBar(context,
            builder: (_, close) => InfoBar(
                title: const Text('Screen capture saved'),
                content: Text(path),
                severity: InfoBarSeverity.success,
                onClose: close));
      };
      _sync.onChanged = _refresh;
      await _sync.start();
      _clip.start();
      try {
        _preferences = await widget.api.syncPreferences();
      } on ApiException catch (_) {/* Migration may not be applied yet. */}
      await _refresh();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _refresh() async {
    final d = await widget.api.dashboard();
    final n = await widget.api.notifications();
    final vault = await widget.api.vaultEntries();
    if (mounted)
      setState(() {
        _dash = d;
        _notifs = n;
        _phoneCalls = widget.api.phoneCalls();
        _phoneMedia = widget.api.phoneMedia('photo');
        _phoneFiles = widget.api.phoneMedia('file');
        _phoneMessages = widget.api.phoneMessages();
        _phoneStatus = widget.api.phoneStatus();
        _clipboardHistory = widget.api.clipboardHistory();
        _vaultEntries = vault;
        _healthHistory = widget.api.healthHistory();
        _lastRefreshAt = DateTime.now();
        _clip.enabled = d.entitlement.clipboardSync;
      });
  }

  Future<void> _newCode() async {
    final p = await widget.api.pairingCode();
    setState(() => _pairing = p);
  }

  Future<void> _refreshPhone() async {
    widget.api.requestPhoneSnapshot();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await _refresh();
  }

  Future<void> _removeDevice(DeviceDto device) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => ContentDialog(
              title: const Text('Remove this device?'),
              content: Text(
                  '${device.name} will be unpaired from your PixelBridge account. You can pair it again later.'),
              actions: [
                Button(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Remove device')),
              ],
            ));
    if (confirmed != true) return;
    try {
      await widget.api.removeDevice(device.id);
      await _refresh();
    } on ApiException catch (error) {
      if (mounted) {
        await displayInfoBar(context,
            builder: (_, close) => InfoBar(
                title: const Text('Could not remove device'),
                content: Text(error.message),
                severity: InfoBarSeverity.error,
                onClose: close));
      }
    }
  }

  Future<void> _composeMessage() async {
    final recipient = TextEditingController();
    final body = TextEditingController();
    final search = TextEditingController();
    final contacts = await widget.api.contacts();
    if (!mounted) {
      recipient.dispose();
      body.dispose();
      search.dispose();
      return;
    }
    final send = await showDialog<bool>(
        context: context,
        builder: (context) => ContentDialog(
              title: const Text('New message'),
              content: StatefulBuilder(builder: (context, setDialogState) {
                final query =
                    (search.text.isNotEmpty ? search.text : recipient.text)
                        .toLowerCase();
                final filtered = contacts
                    .where((contact) =>
                        '${contact['name']} ${contact['number']}'
                            .toLowerCase()
                            .contains(query))
                    .take(8)
                    .toList();
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  TextBox(
                      controller: recipient,
                      placeholder: 'Start typing a contact or phone number',
                      onChanged: (_) => setDialogState(() {})),
                  const SizedBox(height: 8),
                  if (contacts.isNotEmpty) ...[
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Phone contacts',
                            style: TextStyle(color: _mutedText, fontSize: 12))),
                    const SizedBox(height: 4),
                    SizedBox(
                        height: 150,
                        child: ListView(children: [
                          for (final contact in filtered)
                            ListTile(
                                title: Text(contact['name'] ?? ''),
                                subtitle: Text(contact['number'] ?? ''),
                                onPressed: () {
                                  recipient.text = contact['number'] ?? '';
                                  setDialogState(() {});
                                })
                        ])),
                  ] else
                    const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            'No phone contacts are available yet. Re-pair or refresh the phone, then try again. You can also enter a number manually.',
                            style: TextStyle(color: _mutedText))),
                  if (contacts.isNotEmpty && filtered.isEmpty)
                    const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            'No matching contact. You can still send to the typed number.',
                            style: TextStyle(color: _mutedText))),
                  const SizedBox(height: 10),
                  TextBox(
                      controller: body,
                      placeholder: 'Message',
                      minLines: 4,
                      maxLines: 7),
                ]);
              }),
              actions: [
                Button(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Send')),
              ],
            ));
    if (send != true) {
      recipient.dispose();
      body.dispose();
      search.dispose();
      return;
    }
    try {
      await widget.api.sendMessage(recipient.text, body.text);
      if (mounted)
        await displayInfoBar(context,
            builder: (_, close) => InfoBar(
                title: const Text('Message sent to phone'),
                content:
                    const Text('The phone transport accepted the message.'),
                severity: InfoBarSeverity.success,
                onClose: close));
    } on ApiException catch (e) {
      if (mounted)
        await displayInfoBar(context,
            builder: (_, close) => InfoBar(
                title: const Text('Message not sent'),
                content: Text(e.message),
                severity: InfoBarSeverity.error,
                onClose: close));
    } finally {
      recipient.dispose();
      body.dispose();
      search.dispose();
    }
  }

  @override
  void dispose() {
    _sync.stop();
    _clip.stop();
    _vaultTitleController.dispose();
    _vaultSecretController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null)
      return ScaffoldPage(
          content: Center(
              child: InfoBar(
                  title: const Text('Error'),
                  content: Text(_error!),
                  severity: InfoBarSeverity.error)));
    if (_dash == null)
      return const ScaffoldPage(content: Center(child: ProgressRing()));
    return NavigationView(
      titleBar: Container(
          height: 52,
          color: FluentTheme.of(context).micaBackgroundColor,
          child: Row(children: [
            const Padding(
                padding: EdgeInsets.only(left: 16),
                child: Row(children: [
                  Icon(FluentIcons.link, size: 18),
                  SizedBox(width: 10),
                  Text('PixelBridge',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: _lightText)),
                ])),
            const SizedBox(height: 12),
            const Spacer(),
            const Icon(FluentIcons.circle_fill,
                size: 8, color: Color(0xFF39C78E)),
            const SizedBox(width: 6),
            const Text('Connected'),
            const SizedBox(width: 16),
            IconButton(
                icon: const Icon(FluentIcons.settings),
                onPressed: () => setState(() => _index = 3)),
            Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Button(
                    onPressed: widget.onSignOut,
                    child: const Text('Sign out'))),
          ])),
      content: _currentPage(),
    );
  }

  Widget _currentPage() => switch (_index) {
        0 => _dashboard(),
        1 => _notifications(),
        2 => _pair(),
        3 => SettingsScreen(
            api: widget.api,
            preferences: _preferences,
            onChanged: (value) => setState(() => _preferences = value),
            onHome: () => setState(() => _index = 0)),
        _ => SupportScreen(api: widget.api),
      };

  Widget _dashboard() {
    final d = _dash!;
    final phones = d.devices.where((x) => x.isAndroid).toList();
    final phone =
        phones.where((device) => device.id == _selectedPhoneId).firstOrNull ??
            phones.firstOrNull;
    return ScaffoldPage(
        content: LayoutBuilder(
            builder: (context, constraints) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _homeHeader(phone),
                      const SizedBox(height: 14),
                      Expanded(
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                            SizedBox(
                                width: constraints.maxWidth > 900 ? 276 : 230,
                                child: _deviceRail(phone, phones)),
                            const SizedBox(width: 12),
                            Expanded(child: _homeContent(phone)),
                          ])),
                    ])));
  }

  Widget _homeHeader(DeviceDto? phone) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: BoxDecoration(
            color: const Color(0xFF182225),
            borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                  color: const Color(0xFF236E73),
                  borderRadius: BorderRadius.circular(12)),
              child: const Icon(FluentIcons.cell_phone,
                  color: Colors.white, size: 24)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Row(children: [
                  Text(phone?.name ?? 'No phone connected',
                      style: FluentTheme.of(context)
                          .typography
                          .subtitle
                          ?.copyWith(color: Colors.white)),
                  const Spacer(),
                  if (phone == null)
                    FilledButton(
                        onPressed: () => setState(() {
                              _index = 0;
                              _homeTab = 7;
                            }),
                        child: const Row(children: [
                          Icon(FluentIcons.q_r_code, size: 14),
                          SizedBox(width: 6),
                          Text('Pair phone')
                        ])),
                ]),
                const SizedBox(height: 2),
                Text(
                    phone?.isOnline == true
                        ? 'Connected and syncing'
                        : 'Connect your Android phone',
                    style: const TextStyle(color: Color(0xFFB8D6D6))),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  _headerPill(FluentIcons.wifi, 'Wi‑Fi', _wifiLabel,
                      phone != null ? const Color(0xFF48C99E) : _mutedText),
                  _headerPill(
                      FluentIcons.bluetooth,
                      'Bluetooth',
                      phone != null ? 'Available' : 'Fallback ready',
                      const Color(0xFF58D5B9)),
                  if (phone?.batteryLevel != null)
                    _headerPill(FluentIcons.cell_phone, 'Battery',
                        '${phone!.batteryLevel}%', const Color(0xFF58D5B9)),
                ]),
              ])),
          const SizedBox(width: 18),
          SizedBox(
              width: 390,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('AT A GLANCE',
                        style: TextStyle(
                            color: _mutedText,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      _headerPill(
                          FluentIcons.ringer,
                          'Alerts',
                          '${_dash?.unread ?? 0} unread',
                          (_dash?.unread ?? 0) > 0
                              ? const Color(0xFFF0B35B)
                              : _mutedText),
                      _headerPill(
                          FluentIcons.paste,
                          'Clipboard',
                          _dash?.latestClipboard == null
                              ? 'Ready'
                              : 'Available',
                          const Color(0xFF58D5B9)),
                      _headerPill(FluentIcons.shield, 'Privacy', 'Local only',
                          const Color(0xFF58D5B9)),
                    ]),
                  ])),
          const SizedBox(width: 14),
          Button(
              onPressed: _refreshPhone,
              child: const Row(children: [
                Icon(FluentIcons.sync),
                SizedBox(width: 7),
                Text('Refresh phone')
              ])),
        ]),
      );

  Widget _headerPill(IconData icon, String label, String value, Color color) =>
      Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
            Text('$label  ',
                style: const TextStyle(color: _mutedText, fontSize: 11)),
            Text(value,
                style: TextStyle(
                    color: color, fontSize: 11, fontWeight: FontWeight.w600)),
          ]));

  Widget _deviceRail(DeviceDto? phone, List<DeviceDto> phones) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: FluentTheme.of(context).cardColor,
            borderRadius: BorderRadius.circular(12)),
        child: SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              const Text('YOUR PHONE',
                  style: TextStyle(
                      color: _mutedText, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              if (phone != null) ...[
                Container(
                    height: 128,
                    decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFF1F4850), Color(0xFF123239)]),
                        borderRadius: BorderRadius.circular(12)),
                    child: const Center(
                        child: Icon(FluentIcons.cell_phone,
                            color: Colors.white, size: 52))),
                const SizedBox(height: 10),
                Text(phone.name,
                    style: FluentTheme.of(context)
                        .typography
                        .subtitle
                        ?.copyWith(color: _lightText)),
                if (phones.length > 1)
                  Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: ComboBox<DeviceDto>(
                          value: phone,
                          isExpanded: true,
                          items: [
                            for (final device in phones)
                              ComboBoxItem(
                                  value: device, child: Text(device.name))
                          ],
                          onChanged: (device) =>
                              setState(() => _selectedPhoneId = device?.id))),
                Text(phone.isOnline ? 'Online now' : 'Offline',
                    style: TextStyle(
                        color: phone.isOnline
                            ? const Color(0xFF48C99E)
                            : Colors.grey)),
                const SizedBox(height: 8),
                Align(
                    alignment: Alignment.centerLeft,
                    child: Button(
                        onPressed: () => _removeDevice(phone),
                        child: const Text('Unpair phone'))),
              ] else
                const Text(
                    'Pair a phone to see messages, calls, photos, and files here.',
                    style: TextStyle(color: _mutedText)),
              const SizedBox(height: 18),
              const SizedBox(height: 10),
              Container(
                  height: 1,
                  margin: const EdgeInsets.only(bottom: 16),
                  color: const Color(0xFF566164)),
              _railNavigationAction(FluentIcons.settings, 'Controls', 5),
              _railNavigationAction(FluentIcons.view_dashboard, 'Home', 0),
              _railNavigationAction(
                  FluentIcons.ringer,
                  _dash!.unread > 0
                      ? 'Notifications  ·  ${_dash!.unread}'
                      : 'Notifications',
                  6),
              _railNavigationAction(FluentIcons.q_r_code, 'Pair phone', 7),
              _railNavigationAction(FluentIcons.help, 'Support', 8),
              const SizedBox(height: 18),
              Card(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    const Text('Quick status',
                        style: TextStyle(
                            color: _lightText, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Text('${_dash!.unread} unread notifications',
                        style: const TextStyle(color: _mutedText)),
                    Text(
                        '${_dash!.devices.where((device) => device.isAndroid).length} Android phone${_dash!.devices.where((device) => device.isAndroid).length == 1 ? '' : 's'} connected',
                        style: const TextStyle(color: _mutedText)),
                    if (_phoneStatus['ssid'] != null)
                      Text('Wi‑Fi: ${_wifiLabel}',
                          style: const TextStyle(color: _mutedText)),
                  ])),
              const SizedBox(height: 12),
              _notificationPreview(),
            ])),
      );

  Widget _notificationPreview() {
    final recent = _notifs.take(3).toList();
    return Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(FluentIcons.ringer, size: 16, color: Color(0xFF58D5B9)),
        const SizedBox(width: 8),
        const Expanded(
            child: Text('Notifications',
                style:
                    TextStyle(color: _lightText, fontWeight: FontWeight.w600))),
        if (_dash!.unread > 0)
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                  color: const Color(0xFFB74A63),
                  borderRadius: BorderRadius.circular(10)),
              child: Text('${_dash!.unread}',
                  style: const TextStyle(color: Colors.white, fontSize: 11))),
      ]),
      const SizedBox(height: 8),
      if (recent.isEmpty)
        const Text('No recent alerts',
            style: TextStyle(color: _mutedText, fontSize: 12)),
      for (final n in recent)
        GestureDetector(
            onTap: () => setState(() => _homeTab = 6),
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  _notificationIcon(n.appName, size: 25),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(n.appName.isEmpty ? 'Notification' : n.appName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: n.isRead ? _mutedText : _lightText,
                                fontSize: 12,
                                fontWeight: n.isRead
                                    ? FontWeight.normal
                                    : FontWeight.w600)),
                        Text(n.body.isEmpty ? n.title : n.body,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: _mutedText, fontSize: 11))
                      ])),
                  Text(_time(n.postedAt),
                      style: const TextStyle(color: _mutedText, fontSize: 10)),
                ]))),
      if (recent.isNotEmpty) ...[
        const SizedBox(height: 5),
        Button(
            onPressed: () => setState(() => _homeTab = 6),
            child: const Text('View all notifications'))
      ],
    ]));
  }

  Widget _railNavigationAction(IconData icon, String label, int tab) => Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Button(
          onPressed: () => setState(() => _homeTab = tab),
          child: Row(children: [
            Icon(icon,
                color: _homeTab == tab
                    ? FluentTheme.of(context).accentColor
                    : _lightText),
            const SizedBox(width: 10),
            Text(label, style: const TextStyle(color: _lightText))
          ])));

  Widget _controlsPane() => ScaffoldPage.scrollable(
          header: const PageHeader(title: Text('Phone controls')),
          children: [
            const Text(
                'Control the connected phone from Windows. Active modes are highlighted.',
                style: TextStyle(color: _mutedText)),
            const SizedBox(height: 18),
            Card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Sound mode',
                      style: TextStyle(
                          color: _lightText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    _controlButton('Sound', _ringerMode == 'normal',
                        () => _sendPhoneCommand('ringer', {'mode': 'normal'})),
                    _controlButton('Silent', _ringerMode == 'silent',
                        () => _sendPhoneCommand('ringer', {'mode': 'silent'})),
                    _controlButton('Vibrate', _ringerMode == 'vibrate',
                        () => _sendPhoneCommand('ringer', {'mode': 'vibrate'})),
                  ]),
                ])),
            const SizedBox(height: 12),
            Card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Battery history',
                      style: TextStyle(
                          color: _lightText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  const Text(
                      'Recent health samples are kept locally on this PC.',
                      style: TextStyle(color: _mutedText)),
                  const SizedBox(height: 10),
                  if (_healthHistory.isEmpty)
                    const Text('Waiting for the next phone health update.',
                        style: TextStyle(color: _mutedText))
                  else
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (final sample
                          in _healthHistory.take(24).toList().reversed)
                        Expanded(
                            child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: Container(
                                    height: 18 +
                                        (((sample['level'] as num?)
                                                            ?.toDouble() ??
                                                        0)
                                                    .clamp(0, 100) /
                                                100) *
                                            70,
                                    decoration: BoxDecoration(
                                        color: const Color(0xFF58D5B9),
                                        borderRadius:
                                            BorderRadius.circular(3))))),
                    ]),
                ])),
            const SizedBox(height: 12),
            Card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Quick routines',
                      style: TextStyle(
                          color: _lightText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  const Text('Apply a common phone setup with one click.',
                      style: TextStyle(color: _mutedText)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _routineButton('Work', FluentIcons.document,
                        {'mode': 'normal', 'dnd': false}),
                    _routineButton('Focus', FluentIcons.focus,
                        {'mode': 'vibrate', 'dnd': true}),
                    _routineButton('Bedtime', FluentIcons.ringer,
                        {'mode': 'silent', 'dnd': true}),
                  ]),
                ])),
            const SizedBox(height: 12),
            Card(
                child: Row(children: [
              const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Do Not Disturb',
                        style: TextStyle(
                            color: _lightText, fontWeight: FontWeight.w600)),
                    SizedBox(height: 4),
                    Text('Silence interruptions on the phone.',
                        style: TextStyle(color: _mutedText))
                  ])),
              _controlButton(_dndEnabled ? 'On' : 'Off', _dndEnabled,
                  () => _sendPhoneCommand('dnd', {'enabled': !_dndEnabled})),
            ])),
            const SizedBox(height: 12),
            Card(
                child: Row(children: [
              const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Wi‑Fi',
                        style: TextStyle(
                            color: _lightText, fontWeight: FontWeight.w600)),
                    SizedBox(height: 4),
                    Text('Request the current phone network state.',
                        style: TextStyle(color: _mutedText))
                  ])),
              FilledButton(
                  onPressed: () => _sendPhoneCommand('status'),
                  child: const Text('Refresh status')),
            ])),
            const SizedBox(height: 12),
            Card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Connection diagnostics',
                      style: TextStyle(
                          color: _lightText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  _diagnosticRow(
                      'Phone',
                      _dash?.devices
                                  .where((device) => device.isAndroid)
                                  .any((device) => device.isOnline) ==
                              true
                          ? 'Online'
                          : 'Offline'),
                  _diagnosticRow('Wi‑Fi', _wifiLabel),
                  _diagnosticRow('Bluetooth', 'Available fallback'),
                  _diagnosticRow(
                      'Last refresh',
                      _lastRefreshAt == null
                          ? 'Not yet'
                          : _time(_lastRefreshAt!)),
                ])),
            const SizedBox(height: 12),
            Card(
                child: Row(children: [
              const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Screen capture',
                        style: TextStyle(
                            color: _lightText, fontWeight: FontWeight.w600)),
                    SizedBox(height: 4),
                    Text(
                        'Capture the current phone screen after you approve Android screen-sharing permission.',
                        style: TextStyle(color: _mutedText))
                  ])),
              FilledButton(
                  onPressed: () => _sendPhoneCommand('capture_screen'),
                  child: const Text('Capture')),
            ])),
            const SizedBox(height: 12),
            Card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Row(children: [
                    const Expanded(
                        child: Text('Clipboard history',
                            style: TextStyle(
                                color: _lightText,
                                fontSize: 16,
                                fontWeight: FontWeight.w600))),
                    Button(
                        onPressed: _clipboardHistory.isEmpty
                            ? null
                            : () async {
                                await widget.api.clearClipboardHistory();
                                setState(() => _clipboardHistory = []);
                              },
                        child: const Text('Clear')),
                  ]),
                  const SizedBox(height: 4),
                  const Text(
                      'Recent copied text stays encrypted on this device. Click an item to reuse it.',
                      style: TextStyle(color: _mutedText)),
                  const SizedBox(height: 8),
                  if (_clipboardHistory.isEmpty)
                    const Text('No clipboard items yet.',
                        style: TextStyle(color: _mutedText))
                  else
                    for (final item in _clipboardHistory.take(6))
                      ListTile(
                          leading: const Icon(FluentIcons.paste,
                              color: Color(0xFF58D5B9)),
                          title: Text(item,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: _lightText)),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: item));
                            if (mounted)
                              displayInfoBar(context,
                                  builder: (_, close) => InfoBar(
                                      title: const Text('Copied'),
                                      content: const Text(
                                          'Clipboard item restored.'),
                                      severity: InfoBarSeverity.success,
                                      onClose: close));
                          }),
                ])),
            const SizedBox(height: 12),
            Card(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Privacy vault',
                      style: TextStyle(
                          color: _lightText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  const Text(
                      'Encrypted local notes and secrets. Nothing is sent to the phone or cloud.',
                      style: TextStyle(color: _mutedText)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                        child: TextBox(
                            controller: _vaultTitleController,
                            placeholder: 'Label')),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextBox(
                            controller: _vaultSecretController,
                            placeholder: 'Secret or note')),
                    const SizedBox(width: 8),
                    FilledButton(
                        onPressed: () async {
                          final title = _vaultTitleController.text.trim();
                          final secret = _vaultSecretController.text.trim();
                          if (title.isEmpty || secret.isEmpty) return;
                          await widget.api.addVaultEntry(title, secret);
                          _vaultTitleController.clear();
                          _vaultSecretController.clear();
                          final refreshed = await widget.api.vaultEntries();
                          if (mounted)
                            setState(() => _vaultEntries = refreshed);
                        },
                        child: const Text('Add')),
                  ]),
                  const SizedBox(height: 8),
                  if (_vaultEntries.isEmpty)
                    const Text('No vault entries yet.',
                        style: TextStyle(color: _mutedText))
                  else
                    for (final entry in _vaultEntries.take(6))
                      ListTile(
                          leading: const Icon(FluentIcons.lock,
                              color: Color(0xFF58D5B9)),
                          title: Text(entry['title'] ?? 'Entry',
                              style: const TextStyle(color: _lightText)),
                          subtitle: const Text('••••••••',
                              style: TextStyle(color: _mutedText)),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                                icon: const Icon(FluentIcons.copy),
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(
                                      text: entry['secret'] ?? ''));
                                }),
                            IconButton(
                                icon: const Icon(FluentIcons.delete),
                                onPressed: () async {
                                  await widget.api
                                      .deleteVaultEntry(entry['id']);
                                  if (mounted) {
                                    setState(() => _vaultEntries.removeWhere(
                                        (item) => item['id'] == entry['id']));
                                  }
                                }),
                          ])),
                ])),
          ]);
  String get _wifiLabel {
    final value = '${_phoneStatus['ssid'] ?? ''}';
    if (value.isEmpty || value.toLowerCase().contains('unknown'))
      return _phoneStatus['enabled'] == false ? 'Off' : 'Connected';
    return value;
  }

  Widget _controlButton(String label, bool active, VoidCallback action) =>
      Button(
          onPressed: action,
          child: Text(label,
              style: TextStyle(
                  color:
                      active ? FluentTheme.of(context).accentColor : _lightText,
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.normal)));

  Widget _diagnosticRow(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(color: _mutedText))),
        Text(value,
            style: const TextStyle(
                color: _lightText, fontWeight: FontWeight.w600)),
      ]));

  Widget _routineButton(
          String label, IconData icon, Map<String, dynamic> routine) =>
      Button(
          onPressed: () => _runRoutine(label, routine),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15),
            const SizedBox(width: 6),
            Text(label)
          ]));

  Future<void> _runRoutine(String label, Map<String, dynamic> routine) async {
    final mode = routine['mode'] as String;
    final dnd = routine['dnd'] == true;
    setState(() {
      _ringerMode = mode;
      _dndEnabled = dnd;
    });
    widget.api.sendPhoneCommand('ringer', {'mode': mode});
    widget.api.sendPhoneCommand('dnd', {'enabled': dnd});
    if (mounted)
      await displayInfoBar(context,
          builder: (_, close) => InfoBar(
              title: Text('$label routine applied'),
              content: const Text(
                  'The phone is applying the selected sound and interruption settings.'),
              severity: InfoBarSeverity.success,
              onClose: close));
  }

  Future<void> _sendPhoneCommand(String command,
      [Map<String, dynamic> args = const {}]) async {
    if (command == 'ringer')
      setState(() => _ringerMode = args['mode'] ?? _ringerMode);
    if (command == 'dnd') setState(() => _dndEnabled = args['enabled'] == true);
    widget.api.sendPhoneCommand(command, args);
    if (mounted)
      await displayInfoBar(context,
          builder: (_, close) => InfoBar(
              title: const Text('Phone command sent'),
              content: Text(command == 'status'
                  ? 'Requesting current Wi‑Fi and battery status.'
                  : 'The connected phone is applying this setting.'),
              severity: InfoBarSeverity.info,
              onClose: close));
  }

  Widget _homeContent(DeviceDto? phone) => Container(
        decoration: BoxDecoration(
            color: FluentTheme.of(context).cardColor,
            borderRadius: BorderRadius.circular(12)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 18, 8),
              child: Row(children: [
                _contentTab(FluentIcons.message, 'Messages', 0),
                _contentTab(FluentIcons.phone, 'Calls', 1),
                _contentTab(FluentIcons.photo_collection, 'Photos', 2),
                _contentTab(FluentIcons.folder_open, 'Files', 3),
                _contentTab(FluentIcons.music_in_collection, 'Music', 4),
                const Spacer(),
                Container(
                    width: 1,
                    height: 28,
                    color: FluentTheme.of(context)
                        .resources
                        .dividerStrokeColorDefault),
                const SizedBox(width: 10),
                Button(
                    onPressed: _refresh,
                    child: const Row(children: [
                      Icon(FluentIcons.refresh, size: 14),
                      SizedBox(width: 5),
                      Text('Refresh messages')
                    ])),
                const SizedBox(width: 6),
                Button(
                    onPressed: () async {
                      await widget.api.clearMessageLog();
                      setState(() {
                        _selectedConversation = null;
                        _sentReply = null;
                      });
                      await _refresh();
                    },
                    child: const Row(children: [
                      Icon(FluentIcons.delete, size: 14),
                      SizedBox(width: 5),
                      Text('Clear messages')
                    ])),
              ])),
          const Divider(),
          Expanded(
              child: switch (_homeTab) {
            0 => _messagesPane(phone),
            1 => _callsPane(),
            2 => _photosPane(),
            3 => _filesPane(),
            4 => MediaLibraryScreen(
                api: widget.api,
                kind: 'music',
                title: 'Music',
                description:
                    'Manage local audio and open supported music providers.',
                icon: FluentIcons.music_in_collection,
                canWrite: _preferences.windowsWrites),
            5 => _controlsPane(),
            6 => _notifications(),
            7 => _pair(),
            _ => SupportScreen(api: widget.api)
          }),
        ]),
      );

  Widget _contentTab(IconData icon, String label, int tab) => Padding(
      padding: const EdgeInsets.only(right: 22),
      child: Button(
        onPressed: () => setState(() => _homeTab = tab),
        child: Column(children: [
          Icon(icon,
              color: _homeTab == tab
                  ? FluentTheme.of(context).accentColor
                  : _lightText),
          const SizedBox(height: 4),
          Text(label,
              style: TextStyle(
                  color: _homeTab == tab
                      ? FluentTheme.of(context).accentColor
                      : _lightText))
        ]),
      ));

  Widget _messagesPane(DeviceDto? phone) => Row(children: [
        SizedBox(
            width: 280,
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: SingleChildScrollView(
                    child: Column(children: [
                  Row(children: [
                    const Expanded(
                        child: TextBox(
                            placeholder: 'Search messages',
                            prefix: Icon(FluentIcons.search))),
                  ]),
                  const SizedBox(height: 14),
                  const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('RECENT',
                          style: TextStyle(
                              color: _mutedText, fontWeight: FontWeight.w600))),
                  const SizedBox(height: 8),
                  if (_messageNotifications.isEmpty)
                    Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                            phone == null
                                ? 'Your conversations will appear here when your phone is connected.'
                                : 'No messages received yet. Enable SMS permissions on Android, then refresh messages.',
                            style: const TextStyle(color: _mutedText))),
                  for (final m in _phoneMessages.take(8))
                    ListTile(
                        title: Text(m['address'] ?? 'Unknown number',
                            style: const TextStyle(color: _lightText)),
                        subtitle: Text(m['body'] ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _mutedText)),
                        leading: _avatar(m['address'] ?? '?'),
                        onPressed: () {
                          final date = m['date'] is num
                              ? DateTime.fromMillisecondsSinceEpoch(
                                  (m['date'] as num).toInt())
                              : DateTime.now();
                          setState(() {
                            _selectedConversation = NotificationDto(
                                'sms-${m['date']}',
                                'Messages',
                                m['address'] ?? 'Unknown number',
                                m['body'] ?? '',
                                date,
                                false);
                            _sentReply = null;
                          });
                        }),
                  for (final n in _messageNotifications.take(6))
                    ListTile(
                      title: Text(n.title.isEmpty ? n.appName : n.title,
                          style: const TextStyle(color: _lightText)),
                      subtitle: Text(n.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _mutedText)),
                      leading: _avatar(n.title.isEmpty ? n.appName : n.title),
                      onPressed: () => setState(() {
                        _selectedConversation = n;
                        _sentReply = null;
                      }),
                    ),
                ])))),
        Container(
            width: 1,
            color: FluentTheme.of(context).resources.dividerStrokeColorDefault),
        Expanded(
            child: _selectedConversation == null
                ? _emptyConversation(phone)
                : _conversationPane(_selectedConversation!)),
      ]);

  Widget _conversationPane(NotificationDto notification) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Row(children: [
              _avatar(notification.title.isEmpty
                  ? notification.appName
                  : notification.title),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                        notification.title.isEmpty
                            ? notification.appName
                            : notification.title,
                        style: const TextStyle(
                            color: _lightText,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                    Text(notification.appName,
                        style: const TextStyle(color: _mutedText)),
                  ])),
            ])),
        const Divider(),
        Expanded(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Align(
              alignment: Alignment.centerLeft,
              child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: const Color(0xFF343F43),
                      borderRadius: BorderRadius.circular(14)),
                  child: Text(notification.body,
                      style:
                          const TextStyle(color: _lightText, fontSize: 15)))),
          if (_sentReply != null) ...[
            const SizedBox(height: 12),
            Align(
                alignment: Alignment.centerRight,
                child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: const Color(0xFF9B5DE5),
                        borderRadius: BorderRadius.circular(14)),
                    child: Text(_sentReply!,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 15))))
          ],
        ])),
        const Padding(
            padding: EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Text(
                'Messages are synchronized locally through the connected phone. SMS permissions must be approved on Android.',
                style: TextStyle(color: _mutedText))),
      ]);

  Widget _replyComposer(NotificationDto notification) {
    final controller = TextEditingController();
    return Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: Row(children: [
          Expanded(
              child: TextBox(
                  controller: controller,
                  placeholder:
                      'Reply to ${notification.title.isEmpty ? 'conversation' : notification.title}',
                  minLines: 1,
                  maxLines: 4)),
          const SizedBox(width: 8),
          FilledButton(
              onPressed: () async {
                final text = controller.text.trim();
                if (text.isEmpty) return;
                final contacts = await widget.api.contacts();
                final match = contacts
                    .where((c) =>
                        (c['name'] ?? '').toString().toLowerCase() ==
                        notification.title.toLowerCase())
                    .firstOrNull;
                final number =
                    match?['number']?.toString() ?? notification.title;
                try {
                  await widget.api.sendMessage(number, text);
                  if (mounted) setState(() => _sentReply = text);
                  controller.clear();
                } on ApiException catch (e) {
                  if (mounted)
                    await displayInfoBar(context,
                        builder: (_, close) => InfoBar(
                            title: const Text('Reply not sent'),
                            content: Text(e.message),
                            severity: InfoBarSeverity.error,
                            onClose: close));
                }
              },
              child: const Text('Send')),
        ]));
  }

  Widget _emptyConversation(DeviceDto? phone) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
                color: const Color(0xFF2D5360),
                borderRadius: BorderRadius.circular(22)),
            child:
                const Icon(FluentIcons.message, color: Colors.white, size: 34)),
        const SizedBox(height: 16),
        Text(
            phone == null
                ? 'Pair your phone to see messages'
                : 'Select a conversation',
            style: FluentTheme.of(context)
                .typography
                .subtitle
                ?.copyWith(color: _lightText)),
        const SizedBox(height: 8),
        const Text(
            'Messages stay on your phone and are mirrored securely to this PC.',
            style: TextStyle(color: _mutedText)),
        const SizedBox(height: 18),
        if (phone == null)
          Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                _emptyAction(FluentIcons.q_r_code, 'Pair phone', () {
                  setState(() {
                    _index = 0;
                    _homeTab = 7;
                  });
                }),
                _emptyAction(FluentIcons.ringer, 'View notifications',
                    () => setState(() => _homeTab = 6)),
                _emptyAction(FluentIcons.folder_open, 'Browse files',
                    () => setState(() => _homeTab = 3)),
              ])
        else
          const Text(
              'New SMS composition is available after SMS permissions are approved on the phone.',
              style: TextStyle(color: _mutedText)),
      ]));

  Widget _emptyAction(IconData icon, String label, VoidCallback action) =>
      Button(
          onPressed: action,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15),
            const SizedBox(width: 6),
            Text(label)
          ]));

  List<NotificationDto> get _messageNotifications => _notifs.where((n) {
        final text = '${n.appName} ${n.title} ${n.body}'.toLowerCase();
        return text.contains('message') ||
            text.contains('sms') ||
            text.contains('whatsapp') ||
            text.contains('messenger') ||
            text.contains('telegram') ||
            text.contains('signal');
      }).toList();

  List<NotificationDto> get _callNotifications => _notifs.where((n) {
        final text = '${n.appName} ${n.title} ${n.body}'.toLowerCase();
        return text.contains('incoming call') ||
            text.contains('missed call') ||
            text.contains('phone call') ||
            text.contains('dialer');
      }).toList();

  Widget _callsPane() => _phoneCalls.isEmpty && _callNotifications.isEmpty
      ? Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(FluentIcons.phone, size: 46, color: _mutedText),
          const SizedBox(height: 12),
          Text('Call history is not available',
              style: FluentTheme.of(context)
                  .typography
                  .subtitle
                  ?.copyWith(color: _lightText)),
          const Text(
              'Google Play restricts call-log access. Enable phone notifications to see incoming or missed-call alerts here.',
              style: TextStyle(color: _mutedText))
        ]))
      : _phoneCalls.isEmpty
          ? ListView.builder(
              itemCount: _callNotifications.length,
              itemBuilder: (_, i) {
                final notification = _callNotifications[i];
                return ListTile(
                    leading:
                        const Icon(FluentIcons.phone, color: Color(0xFF58D5B9)),
                    title: Text(
                        notification.title.isEmpty
                            ? notification.appName
                            : notification.title,
                        style: const TextStyle(color: _lightText)),
                    subtitle: Text(
                        '${notification.body}  •  ${_time(notification.postedAt)}',
                        style: const TextStyle(color: _mutedText)));
              })
          : ListView.builder(
              itemCount: _phoneCalls.length,
              itemBuilder: (_, i) {
                final call = _phoneCalls[i];
                final type = call['type'] == 1
                    ? 'Incoming'
                    : call['type'] == 2
                        ? 'Outgoing'
                        : 'Missed';
                final date = call['date'] is num
                    ? DateTime.fromMillisecondsSinceEpoch(
                            (call['date'] as num).toInt())
                        .toLocal()
                    : null;
                final when = date == null
                    ? ''
                    : '${date.month}/${date.day} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
                return ListTile(
                    leading: Icon(FluentIcons.phone,
                        color: type == 'Missed' ? Colors.red : _mutedText),
                    title: Text(call['name'] ?? call['number'] ?? 'Unknown',
                        style: const TextStyle(color: _lightText)),
                    subtitle: Text(
                        '$type  •  ${call['number'] ?? ''}  •  $when  •  ${call['duration'] ?? 0}s',
                        style: const TextStyle(color: _mutedText)));
              });
  Widget _photosPane() => _phoneMedia.isEmpty
      ? Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(FluentIcons.photo_collection, size: 46, color: _mutedText),
          const SizedBox(height: 12),
          Text('No phone photos received',
              style: FluentTheme.of(context)
                  .typography
                  .subtitle
                  ?.copyWith(color: _lightText)),
          const Text('Photos are mirrored from your phone after pairing.',
              style: TextStyle(color: _mutedText))
        ]))
      : GridView.count(
          crossAxisCount: 4,
          padding: const EdgeInsets.all(18),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
              for (final photo in _phoneMedia)
                Card(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      if (photo['thumbnail'] != null)
                        Image.memory(base64Decode(photo['thumbnail']),
                            width: 100,
                            height: 58,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(
                                FluentIcons.photo_collection,
                                size: 30,
                                color: Color(0xFF58D5B9)))
                      else
                        const Icon(FluentIcons.photo_collection,
                            size: 30, color: Color(0xFF58D5B9)),
                      const SizedBox(height: 4),
                      Text(photo['name'] ?? 'Photo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style:
                              const TextStyle(color: _lightText, fontSize: 12)),
                      const Text('On phone',
                          style: TextStyle(color: _mutedText, fontSize: 10))
                    ]))
            ]);
  Widget _filesPane() {
    final files = _phoneFiles;
    if (files.isEmpty) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(FluentIcons.folder_open, size: 46, color: _mutedText),
        const SizedBox(height: 12),
        Text('No phone files received',
            style: FluentTheme.of(context)
                .typography
                .subtitle
                ?.copyWith(color: _lightText)),
        const SizedBox(height: 4),
        const Text(
            'Allow file/media access on your phone, then refresh the phone snapshot.',
            style: TextStyle(color: _mutedText)),
        const SizedBox(height: 14),
        FilledButton(
            onPressed: _refreshPhone,
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.sync),
              SizedBox(width: 7),
              Text('Refresh files from phone')
            ])),
      ]));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Text('${files.length} files on phone',
                style: const TextStyle(color: _mutedText)),
            const Spacer(),
            Button(
                onPressed: _refreshPhone,
                child: const Row(children: [
                  Icon(FluentIcons.sync, size: 14),
                  SizedBox(width: 5),
                  Text('Refresh')
                ]))
          ])),
      Expanded(
          child: ListView(children: [
        for (final file in files)
          ListTile(
              leading:
                  const Icon(FluentIcons.document, color: Color(0xFF58D5B9)),
              title: Text(file['name'] ?? 'File',
                  style: const TextStyle(color: _lightText)),
              subtitle: Text('${file['mime'] ?? 'File'}  •  On phone',
                  style: const TextStyle(color: _mutedText)))
      ])),
    ]);
  }

  Widget _avatar(String label) => Container(
      width: 34,
      height: 34,
      decoration:
          BoxDecoration(color: _avatarColor(label), shape: BoxShape.circle),
      child: Center(
          child: Text(label.isEmpty ? '?' : label.substring(0, 1).toUpperCase(),
              style: const TextStyle(color: Colors.white))));
  Color _avatarColor(String label) {
    const colors = [
      Color(0xFF00A6C7),
      Color(0xFFF28C28),
      Color(0xFF00B87A),
      Color(0xFFE6005C),
      Color(0xFF7957D5)
    ];
    return colors[label.hashCode.abs() % colors.length];
  }

  Widget _notifications() => ScaffoldPage.scrollable(
          header: PageHeader(
              title: const Text('Notifications'),
              commandBar: CommandBar(primaryItems: [
                CommandBarButton(
                    icon: const Icon(FluentIcons.refresh),
                    label: const Text('Refresh'),
                    onPressed: _refresh),
                if (_notifs.any((n) => !n.isRead))
                  CommandBarButton(
                      icon: const Icon(FluentIcons.check_mark),
                      label: const Text('Mark all read'),
                      onPressed: () async {
                        await widget.api.markAllNotificationsRead();
                        await _refresh();
                      }),
              ])),
          children: [
            Text(
                _notifs.isEmpty
                    ? 'Your phone notifications will appear here.'
                    : '${_notifs.length} alerts from your phone',
                style: const TextStyle(color: _mutedText)),
            const SizedBox(height: 12),
            if (_notifs.isEmpty)
              Card(
                  child: Column(children: [
                const Icon(FluentIcons.ringer,
                    size: 42, color: Color(0xFF58D5B9)),
                const SizedBox(height: 10),
                const Text('No notifications yet',
                    style: TextStyle(
                        color: _lightText,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                const Text(
                    'Allow notification access on your phone to mirror alerts from any app.',
                    style: TextStyle(color: _mutedText))
              ])),
            for (final n in _notifs)
              Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: _notificationIcon(n.appName),
                    title: Row(children: [
                      Expanded(
                          child: Text(
                              n.appName.isEmpty ? 'Notification' : n.appName,
                              style: const TextStyle(
                                  color: _lightText,
                                  fontWeight: FontWeight.w600))),
                      Text(_time(n.postedAt),
                          style:
                              const TextStyle(color: _mutedText, fontSize: 12))
                    ]),
                    subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                            [n.title, n.body]
                                .where((x) => x.trim().isNotEmpty)
                                .join('  •  '),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _mutedText))),
                    trailing: n.isRead
                        ? null
                        : Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                                color: Color(0xFF58D5B9),
                                shape: BoxShape.circle)),
                    onPressed: () async {
                      await widget.api.markRead(n.id);
                      setState(() => n.isRead = true);
                    },
                  )),
          ]);

  Widget _notificationIcon(String appName, {double size = 34}) {
    final key = appName.toLowerCase();
    final icon = key.contains('message') || key.contains('sms')
        ? FluentIcons.message
        : key.contains('mail') ||
                key.contains('outlook') ||
                key.contains('gmail')
            ? FluentIcons.mail
            : key.contains('calendar')
                ? FluentIcons.calendar
                : key.contains('phone') || key.contains('call')
                    ? FluentIcons.phone
                    : key.contains('spotify') || key.contains('music')
                        ? FluentIcons.music_in_collection
                        : key.contains('teams') || key.contains('slack')
                            ? FluentIcons.group
                            : FluentIcons.ringer;
    return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            color: _avatarColor(appName).withValues(alpha: .9),
            borderRadius: BorderRadius.circular(size * .28)),
        child: Icon(icon, color: Colors.white, size: size * .48));
  }

  String _time(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Widget _pair() => ScaffoldPage.scrollable(
          header: const PageHeader(title: Text('Pair your phone')),
          children: [
            const Text(
                'Open PixelBridge on your Android phone and scan this QR code. Wi‑Fi is preferred; Bluetooth automatically takes over when Wi‑Fi is unavailable.',
                style: TextStyle(color: _lightText)),
            const SizedBox(height: 6),
            const InfoBar(
                title: Text('Scan the QR code'),
                content: Text(
                    'The visible six-digit code is only a confirmation label. The QR code also carries the PC address and secure transport token needed for notifications and messages.'),
                severity: InfoBarSeverity.info),
            const SizedBox(height: 16),
            if (_pairing == null)
              FilledButton(
                  onPressed: _newCode, child: const Text('Show pairing code'))
            else
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child:
                        QrImageView(data: _pairing!['qrPayload'], size: 220)),
                const SizedBox(height: 12),
                Text(_pairing!['code'],
                    style: FluentTheme.of(context)
                        .typography
                        .display
                        ?.copyWith(color: _lightText)),
                const Text('Expires in 5 minutes'),
                Row(children: [
                  Button(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(
                            text: _pairing!['qrPayload'] as String));
                        if (mounted)
                          displayInfoBar(context,
                              builder: (_, close) => InfoBar(
                                  title: const Text('Pairing link copied'),
                                  content: const Text(
                                      'Paste the full link into the phone if camera scanning is unavailable.'),
                                  severity: InfoBarSeverity.success,
                                  onClose: close));
                      },
                      child: const Text('Copy link')),
                  const SizedBox(width: 8),
                  Button(onPressed: _newCode, child: const Text('New code')),
                ]),
              ]),
          ]);
}
