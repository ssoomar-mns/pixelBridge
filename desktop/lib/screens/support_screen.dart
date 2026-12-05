import 'package:fluent_ui/fluent_ui.dart';
import '../core/api.dart';
import '../core/models.dart';

class SupportScreen extends StatefulWidget {
  final ApiClient api;
  const SupportScreen({super.key, required this.api});
  @override State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  List<TicketDto> _tickets = []; TicketDto? _open; String? _error;
  final _subject = TextEditingController(), _body = TextEditingController(), _reply = TextEditingController();
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final t = await widget.api.tickets(); if (mounted) setState(() => _tickets = t); }
  Future<void> _create() async {
    if (_subject.text.trim().isEmpty || _body.text.trim().isEmpty) return;
    try { final t = await widget.api.createTicket(_subject.text, _body.text); _subject.clear(); _body.clear(); if (mounted) setState(() { _tickets.insert(0, t); _open = t; }); }
    on ApiException catch (e) { if (mounted) setState(() => _error = e.message); }
  }
  Future<void> _send() async {
    if (_open == null || _reply.text.trim().isEmpty) return;
    try { final t = await widget.api.replyTicket(_open!.id, _reply.text); _reply.clear(); if (mounted) setState(() => _open = t); }
    on ApiException catch (e) { if (mounted) setState(() => _error = e.message); }
  }
  @override Widget build(BuildContext context) => _open != null ? _conversation() : ScaffoldPage.scrollable(
    header: const PageHeader(title: Text('Support')),
    children: [
      const Text('Support requests are kept local until the direct support service is connected.'),
      const SizedBox(height: 18),
      Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('New request', style: FluentTheme.of(context).typography.subtitle?.copyWith(color: const Color(0xFFF2F6F6))), const SizedBox(height: 12),
        TextBox(controller: _subject, placeholder: 'Subject'), const SizedBox(height: 10),
        TextBox(controller: _body, placeholder: 'Describe the problem', minLines: 4, maxLines: 7), const SizedBox(height: 12),
        Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: _create, child: const Text('Send request'))),
      ])),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: InfoBar(title: const Text('Support unavailable'), content: Text(_error!), severity: InfoBarSeverity.warning)),
      const SizedBox(height: 22), Text('Previous requests', style: FluentTheme.of(context).typography.subtitle?.copyWith(color: const Color(0xFFF2F6F6))),
      if (_tickets.isEmpty) const Padding(padding: EdgeInsets.only(top: 10), child: Text('No support requests yet.')),
      for (final t in _tickets) ListTile(title: Text(t.subject), subtitle: Text(t.statusName), trailing: const Icon(FluentIcons.chevron_right), onPressed: () => setState(() => _open = t)),
    ],
  );
  Widget _conversation() => ScaffoldPage(
    header: PageHeader(title: Text(_open!.subject), leading: IconButton(icon: const Icon(FluentIcons.back), onPressed: () => setState(() => _open = null))),
    content: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [for (final m in _open!.messages) Align(alignment: m['fromStaff'] == true ? Alignment.centerLeft : Alignment.centerRight, child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(m['fromStaff'] == true ? 'PixelBridge Support' : 'You', style: FluentTheme.of(context).typography.caption?.copyWith(color: const Color(0xFFB7C7C8))), const SizedBox(height: 4), Text(m['body'], style: const TextStyle(color: Color(0xFFF2F6F6)))]))))])),
      Padding(padding: const EdgeInsets.all(12), child: Row(children: [Expanded(child: TextBox(controller: _reply, placeholder: 'Reply…')), const SizedBox(width: 8), FilledButton(onPressed: _send, child: const Icon(FluentIcons.send))])),
    ]),
  );
}
