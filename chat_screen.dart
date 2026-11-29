import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../l10n/strings.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversationId, required this.title});

  final String conversationId;
  final String title;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  late final Stream<List<Map<String, dynamic>>> _stream;
  final String _me = supa.auth.currentUser!.id;
  bool _sending = false;
  bool _recording = false;
  StreamSubscription<Amplitude>? _amplitudeSub;
  final List<double> _recordingLevels = [];

  int _disappearingSeconds = 0;
  final Set<String> _hiddenMessageIds = {};

  Future<void> _loadChatOptions() async {
    try {
      final row = await supa.from('conversations')
          .select('disappearing_seconds')
          .eq('id', widget.conversationId).single();
      final hidden = await supa.from('message_deletions')
          .select('message_id')
          .eq('user_id', _me);
      if (!mounted) return;
      setState(() {
        _disappearingSeconds = (row['disappearing_seconds'] as num?)?.toInt() ?? 0;
        _hiddenMessageIds
          ..clear()
          ..addAll(hidden.map((e) => e['message_id'].toString()));
      });
    } catch (_) {
      // A missing migration must not prevent the chat from opening.
    }
  }

  Future<void> _chooseDisappearingTimer() async {
    const options = <int, String>{
      0: 'Выключено',
      10: '10 секунд',
      30: '30 секунд',
      60: '1 минута',
      300: '5 минут',
      3600: '1 час',
      86400: '24 часа',
      604800: '7 дней',
    };
    final selected = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Исчезающие сообщения'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.entries.map((entry) => RadioListTile<int>(
            value: entry.key,
            groupValue: _disappearingSeconds,
            title: Text(entry.value),
            onChanged: (value) => Navigator.pop(context, value),
            dense: true,
          )).toList(),
        ),
      ),
    );
    if (selected == null) return;
    try {
      await supa.rpc('set_disappearing_timer', params: {
        'p_conversation_id': widget.conversationId,
        'p_seconds': selected,
      });
      if (mounted) setState(() => _disappearingSeconds = selected);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(selected == 0
              ? 'Таймер отключён' : 'Таймер обновлён для новых сообщений')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось изменить таймер. Проверьте SQL-миграцию.')),
        );
      }
    }
  }

  Future<void> _showMessageActions(Map<String, dynamic> message) async {
    final mine = message['sender_id'] == _me;
    final isText = message['kind'] == 'text';
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (mine && isText)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Изменить сообщение'),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: const Text('Удалить у меня'),
            onTap: () => Navigator.pop(context, 'mine'),
          ),
          if (mine)
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
              title: const Text('Удалить у всех'),
              onTap: () => Navigator.pop(context, 'all'),
            ),
        ]),
      ),
    );
    if (choice == 'edit') await _editMessage(message);
    if (choice == 'mine') await _deleteMessageForMe(message['id'].toString());
    if (choice == 'all') await _deleteMessageForEveryone(message['id'].toString());
  }

  Future<void> _editMessage(Map<String, dynamic> message) async {
    final controller = TextEditingController(text: (message['body'] ?? '').toString());
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Изменить сообщение'),
        content: TextField(controller: controller, autofocus: true, minLines: 1, maxLines: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Сохранить')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return;
    try {
      await supa.rpc('edit_message', params: {
        'p_message_id': message['id'],
        'p_body': value,
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось изменить сообщение')),
        );
      }
    }
  }

  Future<void> _deleteMessageForMe(String id) async {
    try {
      await supa.rpc('hide_message_for_me', params: {'p_message_id': id});
      if (mounted) setState(() => _hiddenMessageIds.add(id));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось удалить сообщение у вас')),
        );
      }
    }
  }

  Future<void> _deleteMessageForEveryone(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить у всех?'),
        content: const Text('Сообщение исчезнет у всех участников чата.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить')),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await supa.rpc('delete_message_for_everyone', params: {'p_message_id': id});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось удалить сообщение у всех')),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _stream = supa
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.conversationId)
        .order('created_at', ascending: false)
        .limit(200);
    _markRead();
    _loadChatOptions();
  }

  @override
  void dispose() {
    _controller.dispose();
    unawaited(_amplitudeSub?.cancel());
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _markRead() async {
    try {
      await supa.from('conversation_members')
          .update({'last_read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('conversation_id', widget.conversationId)
          .eq('user_id', _me);
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _controller.clear();
    try {
      await supa.from('messages').insert({
        'conversation_id': widget.conversationId,
        'sender_id': _me,
        'kind': 'text',
        'body': text,
      });
    } catch (_) {
      if (mounted) {
        _controller.text = text;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'error_generic'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    final file = await _picker.pickImage(
      source: source, imageQuality: 84, maxWidth: 1600,
    );
    if (file == null) return;
    await _uploadMedia(File(file.path), kind: 'photo', extension: 'jpg');
  }

  Future<void> _pickAndSendFile() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    final path = picked.path;
    if (path == null) return;
    final ext = (picked.extension ?? 'bin').toLowerCase();
    final video = const {'mp4', 'mov', 'm4v', 'webm', 'mkv'}.contains(ext);
    await _uploadMedia(
      File(path),
      kind: video ? 'video' : 'file',
      extension: ext,
      fileName: picked.name,
    );
  }

  Future<void> _pickVideoNote() async {
    final path = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _VideoNoteRecorder()),
    );
    if (path == null) return;
    await _uploadMedia(
      File(path),
      kind: 'video_note',
      extension: 'mp4',
      fileName: 'Видеосообщение',
    );
  }

  Future<void> _showMediaPicker() async {
    final choice = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr(context, 'gallery')),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(tr(context, 'camera')),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
        ]),
      ),
    );
    if (choice != null) await _pickAndSendImage(choice);
  }

  Future<void> _uploadMedia(
    File file, {
    required String kind,
    required String extension,
    String? fileName,
    String? body,
  }) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final path = '${widget.conversationId}/$_me/${DateTime.now().millisecondsSinceEpoch}.$extension';
      final size = await file.length();
      await supa.storage.from('chat-media').upload(
        path, file,
      );
      await supa.from('messages').insert({
        'conversation_id': widget.conversationId,
        'sender_id': _me,
        'kind': kind,
        'media_path': path,
        'media_size': size,
        if (fileName != null) 'body': fileName,
        if (body != null) 'body': body,
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'media_send_failed'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      final path = await _recorder.stop();
      await _amplitudeSub?.cancel();
      _amplitudeSub = null;
      final levels = List<double>.from(_recordingLevels);
      if (mounted) setState(() { _recording = false; _recordingLevels.clear(); });
      if (path != null) {
        await _uploadMedia(
          File(path),
          kind: 'voice',
          extension: 'm4a',
          body: jsonEncode(levels),
        );
      }
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr(context, 'microphone_permission'))),
          );
        }
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/payom_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100),
        path: path,
      );
      _recordingLevels.clear();
      _amplitudeSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 100))
          .listen((amplitude) {
        final normalized = ((amplitude.current + 60) / 60).clamp(0.0, 1.0).toDouble();
        if (mounted) setState(() {
          _recordingLevels.add(normalized);
          if (_recordingLevels.length > 48) _recordingLevels.removeAt(0);
        });
      });
      if (mounted) setState(() => _recording = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'record_failed'))),
        );
      }
    }
  }

  Future<String> _signedMediaUrl(String path) =>
      supa.storage.from('chat-media').createSignedUrl(path, 3600);

  Future<void> _playVoice(String path) async {
    try {
      final url = await _signedMediaUrl(path);
      final player = AudioPlayer();
      await player.play(UrlSource(url));
      unawaited(player.onPlayerComplete.first.then((_) => player.dispose()));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'media_open_failed'))),
        );
      }
    }
  }

  String _time(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    if (t == null) return '';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Widget _mediaContent(Map<String, dynamic> message) {
    final kind = message['kind'];
    final path = message['media_path'] as String?;
    if (kind == 'photo' && path != null) {
      return FutureBuilder<String>(
        future: _signedMediaUrl(path),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const SizedBox(width: 190, height: 150,
              child: Center(child: CircularProgressIndicator()));
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(snap.data!, width: 220, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Text(tr(context, 'media_open_failed'))),
          );
        },
      );
    }
    if ((kind == 'video' || kind == 'video_note') && path != null) {
      return FutureBuilder<String>(
        future: _signedMediaUrl(path),
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox(
            width: 190, height: 150,
            child: Center(child: CircularProgressIndicator()),
          );
          return _VideoMessagePreview(
            url: snap.data!,
            circular: kind == 'video_note',
          );
        },
      );
    }
    if (kind == 'file' && path != null) {
      return FutureBuilder<String>(
        future: _signedMediaUrl(path),
        builder: (context, snap) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file_rounded, size: 30),
            const SizedBox(width: 8),
            Flexible(child: Text(
              (message['body'] as String?) ?? 'Файл',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            )),
            IconButton(
              onPressed: snap.hasData
                  ? () => launchUrl(Uri.parse(snap.data!), mode: LaunchMode.externalApplication)
                  : null,
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          ],
        ),
      );
    }
    if (kind == 'voice' && path != null) {
      List<double> levels = [];
      try {
        final decoded = jsonDecode((message['body'] as String?) ?? '[]');
        if (decoded is List) {
          levels = decoded.whereType<num>().map((v) => v.toDouble()).toList();
        }
      } catch (_) {}
      if (levels.isEmpty) {
        final seed = path.hashCode.abs();
        levels = List.generate(22, (i) =>
          ((((seed >> (i % 16)) + i * 13) % 22) + 6) / 34);
      }
      final bars = List.generate(22, (i) {
        final index = levels.length <= 22
            ? (i * levels.length ~/ 22).clamp(0, levels.length - 1)
            : (i * (levels.length - 1) ~/ 21);
        return levels[index];
      });
      return Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          onPressed: () => _playVoice(path),
          icon: const Icon(Icons.play_circle_fill_rounded, size: 34),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: List.generate(
          22,
          (i) => Container(
            width: 3,
            height: 6 + bars[i] * 28,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        )),
      ]);
    }
    return Text((message['body'] as String?) ?? tr(context, 'unsupported_media'));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Исчезающие сообщения',
            onPressed: _chooseDisappearingTimer,
            icon: Icon(_disappearingSeconds == 0
                ? Icons.timer_outlined : Icons.timer),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _stream,
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text(tr(context, 'error_generic')));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final messages = snap.data!
                  .where((m) => m['deleted_for_everyone_at'] == null)
                  .where((m) => !_hiddenMessageIds.contains(m['id'].toString()))
                  .where((m) {
                    final expiry = DateTime.tryParse((m['expires_at'] ?? '').toString());
                    return expiry == null || expiry.isAfter(DateTime.now().toUtc());
                  }).toList();
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: messages.length,
                itemBuilder: (context, i) {
                  final m = messages[i];
                  final mine = m['sender_id'] == _me;
                  final kind = m['kind'];
                  return GestureDetector(
                    onLongPress: () => _showMessageActions(m),
                    child: Align(
                    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.78,
                      ),
                      decoration: BoxDecoration(
                        color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomLeft: Radius.circular(mine ? 16 : 4),
                          bottomRight: Radius.circular(mine ? 4 : 16),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (m['forwarded_from_id'] != null)
                            Align(alignment: Alignment.centerLeft,
                              child: Text(tr(context, 'forwarded'),
                                style: TextStyle(fontSize: 11, color: scheme.primary))),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: kind == 'text'
                                ? Text((m['body'] as String?) ?? '')
                                : _mediaContent(m),
                          ),
                          const SizedBox(height: 2),
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            if (m['edited_at'] != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: Text('изменено',
                                  style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                              ),
                            Text(_time(m['created_at'] as String?),
                              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                          ]),
                        ],
                      ),
                    ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              PopupMenuButton<String>(
                enabled: !_sending,
                tooltip: 'Вложения',
                onSelected: (value) {
                  if (value == 'file') _pickAndSendFile();
                  if (value == 'photo') _showMediaPicker();
                  if (value == 'video_note') _pickVideoNote();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'photo', child: ListTile(
                    leading: Icon(Icons.photo_camera_back_outlined),
                    title: Text('Фото / камера'), dense: true)),
                  PopupMenuItem(value: 'file', child: ListTile(
                    leading: Icon(Icons.attach_file_rounded),
                    title: Text('Документ или видео'), dense: true)),
                  PopupMenuItem(value: 'video_note', child: ListTile(
                    leading: Icon(Icons.video_camera_back_rounded),
                    title: Text('Видеосообщение'), dense: true)),
                ],
                icon: const Icon(Icons.add_circle_outline_rounded, size: 28),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: tr(context, 'message_hint'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: _sending ? null : (_) => _toggleRecording(),
                onLongPressEnd: _sending ? null : (_) => _toggleRecording(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  child: Icon(
                    _recording ? Icons.mic_rounded : Icons.mic_none_rounded,
                    color: _recording ? scheme.error : scheme.primary,
                    size: 26,
                  ),
                ),
              ),
              IconButton.filled(
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}


class _VideoMessagePreview extends StatefulWidget {
  const _VideoMessagePreview({required this.url, required this.circular});

  final String url;
  final bool circular;

  @override
  State<_VideoMessagePreview> createState() => _VideoMessagePreviewState();
}

class _VideoMessagePreviewState extends State<_VideoMessagePreview> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize().then((_) {
        if (mounted) setState(() => _ready = true);
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = GestureDetector(
      onTap: () {
        if (!_ready) return;
        setState(() {
          _controller.value.isPlaying ? _controller.pause() : _controller.play();
        });
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_ready)
            AspectRatio(
              aspectRatio: _controller.value.aspectRatio,
              child: VideoPlayer(_controller),
            )
          else
            const SizedBox(
              width: 190,
              height: 150,
              child: Center(child: CircularProgressIndicator()),
            ),
          if (!_ready || !_controller.value.isPlaying)
            const Icon(Icons.play_circle_fill_rounded,
                size: 48, color: Colors.white),
        ],
      ),
    );
    if (!widget.circular) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(width: 220, child: player),
      );
    }
    return ClipOval(
      child: SizedBox(
        width: 190,
        height: 190,
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: _ready ? _controller.value.size.width : 190,
            height: _ready ? _controller.value.size.height : 190,
            child: player,
          ),
        ),
      ),
    );
  }
}


class _VideoNoteRecorder extends StatefulWidget {
  const _VideoNoteRecorder();

  @override
  State<_VideoNoteRecorder> createState() => _VideoNoteRecorderState();
}

class _VideoNoteRecorderState extends State<_VideoNoteRecorder> {
  CameraController? _camera;
  bool _ready = false;
  bool _recording = false;
  bool _busy = false;
  Timer? _limitTimer;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('No camera');
      final selected = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: true,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _ready = true;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть камеру')),
        );
      }
    }
  }

  Future<void> _startRecording() async {
    final camera = _camera;
    if (!_ready || camera == null || _recording || _busy) return;
    try {
      await camera.startVideoRecording();
      if (!mounted) return;
      setState(() => _recording = true);
      _limitTimer = Timer(const Duration(seconds: 60), _stopRecording);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось начать запись')),
        );
      }
    }
  }

  Future<void> _stopRecording() async {
    final camera = _camera;
    if (!_recording || camera == null || _busy) return;
    _busy = true;
    _limitTimer?.cancel();
    try {
      final file = await camera.stopVideoRecording();
      if (mounted) Navigator.of(context).pop(file.path);
    } catch (_) {
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить видеосообщение')),
        );
      }
    }
  }

  @override
  void dispose() {
    _limitTimer?.cancel();
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Видеосообщение'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: _recording ? _stopRecording : () => Navigator.pop(context),
        ),
      ),
      body: Center(
        child: !_ready || camera == null
            ? const CircularProgressIndicator(color: Colors.white)
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GestureDetector(
                    onLongPressStart: (_) => _startRecording(),
                    onLongPressEnd: (_) => _stopRecording(),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        ClipOval(
                          child: SizedBox(
                            width: 270,
                            height: 270,
                            child: FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: 270 * camera.value.aspectRatio,
                                height: 270,
                                child: CameraPreview(camera),
                              ),
                            ),
                          ),
                        ),
                        if (_recording)
                          const Icon(Icons.fiber_manual_record,
                              color: Colors.red, size: 34),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _recording
                        ? 'Отпустите, чтобы отправить'
                        : 'Удерживайте круг, чтобы записать',
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ],
              ),
      ),
    );
  }
}
