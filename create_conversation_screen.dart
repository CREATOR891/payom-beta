import 'dart:async';

import 'package:flutter/material.dart';

import '../config.dart';
import '../l10n/strings.dart';

class CreateConversationScreen extends StatefulWidget {
  const CreateConversationScreen({super.key});

  @override
  State<CreateConversationScreen> createState() => _CreateConversationScreenState();
}

class _CreateConversationScreenState extends State<CreateConversationScreen> {
  final _title = TextEditingController();
  final _search = TextEditingController();
  Timer? _timer;
  final Map<String, Map<String, dynamic>> _selected = {};
  List<Map<String, dynamic>> _results = [];
  bool _channel = false;
  bool _searching = false;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _title.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), () => _find(value));
  }

  Future<void> _find(String value) async {
    final q = value.trim();
    if (q.length < 3) {
      if (mounted) setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final rows = await supa.rpc('search_users', params: {'q': q});
      if (!mounted || _search.text.trim() != q) return;
      final me = supa.auth.currentUser!.id;
      setState(() {
        _results = List<Map<String, dynamic>>.from(rows as List)
            .where((u) => u['id'] != me).take(30).toList();
      });
    } catch (_) {
      if (mounted) setState(() => _error = tr(context, 'error_generic'));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _toggle(Map<String, dynamic> user) {
    final id = user['id'] as String;
    setState(() {
      if (_selected.containsKey(id)) {
        _selected.remove(id);
      } else {
        _selected[id] = user;
      }
    });
  }

  String _name(Map<String, dynamic> user) {
    final full = '${user['first_name'] ?? ''} ${user['last_name'] ?? ''}'.trim();
    return full.isEmpty ? '@${user['username'] ?? ''}' : full;
  }

  Future<void> _create() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr(context, 'title_required'));
      return;
    }
    if (!_channel && _selected.isEmpty) {
      setState(() => _error = tr(context, 'choose_group_member'));
      return;
    }
    setState(() { _creating = true; _error = null; });
    try {
      final me = supa.auth.currentUser!.id;
      final row = await supa.from('conversations').insert({
        'kind': _channel ? 'channel' : 'group',
        'title': title,
        'created_by': me,
        'is_public': false,
        'member_limit': _channel ? 5000 : 500,
      }).select('id').single();
      final id = row['id'] as String;
      final members = <Map<String, dynamic>>[
        {'conversation_id': id, 'user_id': me, 'role': 'owner'},
        for (final uid in _selected.keys)
          {'conversation_id': id, 'user_id': uid, 'role': 'member'},
      ];
      await supa.from('conversation_members').upsert(
        members, onConflict: 'conversation_id,user_id',
      );
      if (mounted) Navigator.pop(context, id);
    } catch (_) {
      if (mounted) setState(() => _error = tr(context, 'create_conversation_failed'));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'new_group_channel'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(tr(context, 'group'))),
            ButtonSegment(value: true, label: Text(tr(context, 'channel'))),
          ],
          selected: {_channel},
          onSelectionChanged: (v) => setState(() => _channel = v.first),
        ),
        const SizedBox(height: 16),
        TextField(controller: _title, maxLength: 128,
          decoration: InputDecoration(labelText: tr(context, 'conversation_title'))),
        const SizedBox(height: 12),
        TextField(controller: _search, onChanged: _onSearch,
          decoration: InputDecoration(
            labelText: tr(context, 'add_members'),
            prefixIcon: const Icon(Icons.search),
          )),
        if (_searching) const LinearProgressIndicator(),
        if (_selected.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: _selected.values.map((u) =>
            InputChip(label: Text(_name(u)), onDeleted: () => _toggle(u))).toList()),
        ],
        ..._results.map((u) => CheckboxListTile(
          value: _selected.containsKey(u['id']),
          onChanged: (_) => _toggle(u),
          title: Text(_name(u)),
          subtitle: Text('@${u['username'] ?? ''}'),
          secondary: const CircleAvatar(child: Icon(Icons.person)),
        )),
        if (_error != null) Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _creating ? null : _create,
          child: _creating ? const CircularProgressIndicator() : Text(tr(context, 'create')),
        ),
      ]),
    );
  }
}
