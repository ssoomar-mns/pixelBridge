import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/api.dart';
import '../core/models.dart';

class MediaLibraryScreen extends StatefulWidget {
  final ApiClient api;
  final String kind;
  final String title;
  final String description;
  final IconData icon;
  final bool canWrite;

  const MediaLibraryScreen({
    super.key,
    required this.api,
    required this.kind,
    required this.title,
    required this.description,
    required this.icon,
    required this.canWrite,
  });

  @override
  State<MediaLibraryScreen> createState() => _MediaLibraryScreenState();
}

class _MediaLibraryScreenState extends State<MediaLibraryScreen> {
  static const _lightText = Color(0xFFF2F6F6);
  static const _mutedText = Color(0xFFB7C7C8);
  List<MediaItemDto> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.api.mediaItems(widget.kind);
      if (mounted) setState(() => _items = items);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _upload() async {
    final groups = switch (widget.kind) {
      'photo' => [
          const XTypeGroup(
              label: 'Images',
              extensions: ['jpg', 'jpeg', 'png', 'webp', 'gif'])
        ],
      'music' => [
          const XTypeGroup(
              label: 'Audio', extensions: ['mp3', 'm4a', 'wav', 'flac', 'ogg'])
        ],
      _ => <XTypeGroup>[],
    };
    final selected = await openFile(acceptedTypeGroups: groups);
    if (selected == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.api.uploadMedia(File(selected.path), widget.kind,
          mimeType: selected.mimeType);
      await _load();
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _error = error.message;
          _loading = false;
        });
    }
  }

  Future<void> _download(MediaItemDto item) async {
    final location = await getSaveLocation(suggestedName: item.fileName);
    if (location == null) return;
    try {
      final bytes = await widget.api.downloadMedia(item);
      await File(location.path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        await displayInfoBar(context,
            builder: (_, close) => InfoBar(
                  title: const Text('Download complete'),
                  content: Text(item.fileName),
                  severity: InfoBarSeverity.success,
                  onClose: close,
                ));
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _delete(MediaItemDto item) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => ContentDialog(
              title: const Text('Delete this item?'),
              content: Text(
                  '${item.fileName} will be removed from PixelBridge storage.'),
              actions: [
                Button(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Delete')),
              ],
            ));
    if (confirmed != true) return;
    try {
      await widget.api.deleteMedia(item);
      await _load();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _sendToPhone(MediaItemDto item) async {
    if (item.isPhoneMirror || !item.objectPath.startsWith('local:')) return;
    try {
      await widget.api.uploadMediaToPhone(
          File(item.objectPath.substring('local:'.length)), widget.kind,
          mimeType: item.mimeType, fileName: item.fileName);
      if (mounted)
        await displayInfoBar(context,
            builder: (_, close) => InfoBar(
                title: const Text('Sent to phone'),
                content: Text(item.fileName),
                severity: InfoBarSeverity.success,
                onClose: close));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _rename(MediaItemDto item) async {
    final controller = TextEditingController(text: item.fileName);
    final value = await showDialog<String>(
        context: context,
        builder: (context) => ContentDialog(
              title: const Text('Rename item'),
              content: TextBox(
                  controller: controller,
                  autofocus: true,
                  placeholder: 'File name'),
              actions: [
                Button(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, controller.text),
                    child: const Text('Save')),
              ],
            ));
    controller.dispose();
    if (value == null || value.trim().isEmpty || value.trim() == item.fileName)
      return;
    try {
      await widget.api.renameMedia(item, value);
      await _load();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => ScaffoldPage.scrollable(
        header: PageHeader(
          title: Text(widget.title),
          commandBar: Row(children: [
            Button(
                onPressed: _loading ? null : _load,
                child: const Row(children: [
                  Icon(FluentIcons.refresh),
                  SizedBox(width: 8),
                  Text('Refresh')
                ])),
            const SizedBox(width: 8),
            FilledButton(
                onPressed: _loading || !widget.canWrite ? null : _upload,
                child: const Row(children: [
                  Icon(FluentIcons.upload),
                  SizedBox(width: 8),
                  Text('Add')
                ])),
          ]),
        ),
        children: [
          Text(widget.description,
              style: FluentTheme.of(context)
                  .typography
                  .body
                  ?.copyWith(color: const Color(0xFFCFDCDD))),
          if (widget.kind == 'music') _musicProviders(),
          if (!widget.canWrite) ...[
            const SizedBox(height: 12),
            const InfoBar(
                title: Text('Windows editing is off'),
                content: Text(
                    'This library is read-only on Windows. Enable Windows changes in Settings to add, rename, or delete items.')),
          ],
          const SizedBox(height: 20),
          if (_error != null) ...[
            InfoBar(
              title: const Text('Media service is not ready'),
              content: Text(_error!),
              severity: InfoBarSeverity.warning,
            ),
            const SizedBox(height: 16),
          ],
          if (_loading)
            const Center(
                child:
                    Padding(padding: EdgeInsets.all(48), child: ProgressRing()))
          else if (_items.isEmpty)
            _emptyState()
          else if (widget.kind == 'photo')
            _photoGrid()
          else
            _itemList(),
        ],
      );

  Widget _emptyState() => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 54, horizontal: 24),
        decoration: BoxDecoration(
          color: FluentTheme.of(context).cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  FluentTheme.of(context).resources.controlStrokeColorDefault),
        ),
        child: Column(children: [
          Icon(widget.icon,
              size: 42, color: FluentTheme.of(context).accentColor),
          const SizedBox(height: 16),
          Text('No ${widget.title.toLowerCase()} yet',
              style: FluentTheme.of(context)
                  .typography
                  .subtitle
                  ?.copyWith(color: const Color(0xFFF2F6F6))),
          const SizedBox(height: 6),
          const Text(
              'Add an item from this PC. Phone library sync will appear here as media is indexed.',
              style: TextStyle(color: _mutedText)),
          const SizedBox(height: 18),
          FilledButton(
              onPressed: widget.canWrite ? _upload : null,
              child: const Text('Choose a file')),
        ]),
      );

  Widget _musicProviders() => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Card(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Music controls',
              style: TextStyle(
                  color: _lightText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 5),
          const Text(
              'Control the active player on your phone. The phone keeps playback and account data.',
              style: TextStyle(color: _mutedText)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            _mediaButton('Previous', 'previous'),
            _mediaButton('Play / pause', 'play'),
            _mediaButton('Next', 'next'),
          ]),
          const SizedBox(height: 18),
          const Text('Music services',
              style: TextStyle(
                  color: _lightText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 5),
          const Text(
              'Open your streaming services on this PC. PixelBridge does not copy or store streamed music.',
              style: TextStyle(color: _mutedText)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            _providerButton(
                'Spotify', 'spotify://', 'https://open.spotify.com'),
            _providerButton('Pandora', 'pandora://', 'https://www.pandora.com'),
            _providerButton('YouTube Music', 'youtubeMusic://',
                'https://music.youtube.com'),
            _providerButton(
                'Amazon Music', 'amazonmusic://', 'https://music.amazon.com'),
          ]),
        ])),
      );

  Widget _mediaButton(String label, String action) => Button(
      onPressed: () =>
          widget.api.sendPhoneCommand('media_control', {'action': action}),
      child: Text(label));

  Widget _providerButton(String label, String appUri, String webUri) => Button(
      onPressed: () async {
        final app = Uri.parse(appUri);
        final web = Uri.parse(webUri);
        if (!await launchUrl(app) && mounted)
          await launchUrl(web, mode: LaunchMode.externalApplication);
      },
      child: Text(label));

  Widget _itemList() => Column(children: [
        for (final item in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
                child: ListTile(
              leading: Icon(widget.icon),
              title: Text(item.fileName,
                  style: const TextStyle(color: _lightText)),
              subtitle: Text(
                  '${_size(item.sizeBytes)}  •  ${_date(item.createdAt)}${item.isPhoneMirror ? '  •  On phone' : item.isPendingSync ? '  •  Pending phone sync' : ''}',
                  style: const TextStyle(color: _mutedText)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    icon: const Icon(FluentIcons.download),
                    onPressed:
                        item.isPhoneMirror ? null : () => _download(item)),
                IconButton(
                    icon: const Icon(FluentIcons.send),
                    onPressed:
                        item.isPhoneMirror ? null : () => _sendToPhone(item)),
                IconButton(
                    icon: const Icon(FluentIcons.edit),
                    onPressed: widget.canWrite && !item.isPhoneMirror
                        ? () => _rename(item)
                        : null),
                IconButton(
                    icon: const Icon(FluentIcons.delete),
                    onPressed: widget.canWrite && !item.isPhoneMirror
                        ? () => _delete(item)
                        : null),
              ]),
            )),
          ),
      ]);

  Widget _photoGrid() => LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth > 1000
            ? 5
            : constraints.maxWidth > 700
                ? 4
                : 2;
        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            for (final item in _items)
              Card(
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                    Icon(widget.icon,
                        size: 44, color: FluentTheme.of(context).accentColor),
                    const SizedBox(height: 10),
                    Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(item.fileName,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _lightText))),
                    if (item.isPhoneMirror)
                      const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text('On phone',
                              style:
                                  TextStyle(fontSize: 11, color: _mutedText)))
                    else if (item.isPendingSync)
                      const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text('Pending phone sync',
                              style:
                                  TextStyle(fontSize: 11, color: _mutedText))),
                    const SizedBox(height: 8),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton(
                          icon: const Icon(FluentIcons.download),
                          onPressed: item.isPhoneMirror
                              ? null
                              : () => _download(item)),
                      IconButton(
                          icon: const Icon(FluentIcons.send),
                          onPressed: item.isPhoneMirror
                              ? null
                              : () => _sendToPhone(item)),
                      IconButton(
                          icon: const Icon(FluentIcons.edit),
                          onPressed: widget.canWrite && !item.isPhoneMirror
                              ? () => _rename(item)
                              : null),
                      IconButton(
                          icon: const Icon(FluentIcons.delete),
                          onPressed: widget.canWrite && !item.isPhoneMirror
                              ? () => _delete(item)
                              : null),
                    ]),
                  ]))
          ],
        );
      });

  String _size(int bytes) {
    if (bytes >= 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }

  String _date(DateTime value) {
    final local = value.toLocal();
    return '${local.month}/${local.day}/${local.year}';
  }
}
