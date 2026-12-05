import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';

class SupportScreen extends StatefulWidget {
  final ApiClient api;
  const SupportScreen({super.key, required this.api});
  @override State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  List<TicketDto> _tickets = []; TicketDto? _open;
  final _subject = TextEditingController(), _body = TextEditingController(), _reply = TextEditingController();

  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final t = await widget.api.tickets(); if (mounted) setState(() => _tickets = t); }

  Future<void> _create() async {
    if (_subject.text.trim().isEmpty || _body.text.trim().isEmpty) return;
    final t = await widget.api.createTicket(_subject.text, _body.text);
    _subject.clear(); _body.clear();
    setState(() { _tickets.insert(0, t); _open = t; });
  }

  Future<void> _send() async {
    if (_open == null || _reply.text.trim().isEmpty) return;
    final t = await widget.api.replyTicket(_open!.id, _reply.text);
    _reply.clear(); setState(() => _open = t); _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_open != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_open!.subject), leading: BackButton(onPressed: () => setState(() => _open = null))),
        body: Column(children: [
          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
            for (final m in _open!.messages) Align(
              alignment: m['fromStaff'] == true ? Alignment.centerLeft : Alignment.centerRight,
              child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m['fromStaff'] == true ? 'PixelBridge Support' : 'You', style: Theme.of(context).textTheme.labelSmall),
                Text(m['body']),
              ]))),
            ),
          ])),
          Padding(padding: const EdgeInsets.all(12), child: Row(children: [
            Expanded(child: TextField(controller: _reply, decoration: const InputDecoration(hintText: 'Reply…'))),
            IconButton(icon: const Icon(Icons.send), onPressed: _send),
          ])),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Support')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('New request', style: Theme.of(context).textTheme.titleMedium),
        TextField(controller: _subject, decoration: const InputDecoration(labelText: 'Subject')),
        TextField(controller: _body, maxLines: 4, decoration: const InputDecoration(labelText: 'Describe the problem')),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: _create, child: const Text('Send'))),
        const Divider(height: 32),
        for (final t in _tickets) ListTile(title: Text(t.subject), subtitle: Text(t.statusName), trailing: const Icon(Icons.chevron_right), onTap: () => setState(() => _open = t)),
      ]),
    );
  }
}
