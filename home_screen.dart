import 'package:flutter/material.dart';

import '../config.dart';
import '../l10n/strings.dart';
import 'chat_screen.dart';
import 'create_conversation_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class _ChatItem {
  _ChatItem(this.id, this.kind, this.title, this.updatedAt);
  final String id;
  final String kind;
  final String title;
  final DateTime updatedAt;
}

String personName(Map<String, dynamic>? p, String fallback) {
  if (p == null) return fallback;
  final full =
      '${p['first_name'] ?? ''} ${p['last_name'] ?? ''}'.trim();
  if (full.isNotEmpty) return full;
  final display = (p['display_name'] ?? '').toString().trim();
  if (display.isNotEmpty) return display;
  final u = (p['username'] ?? '').toString();
  return u.isNotEmpty ? '@$u' : fallback;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<_ChatItem>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<_ChatItem>> _load() async {
    final me = supa.auth.currentUser!.id;
    final unnamed = tr(context, 'unnamed');

    final rows = await supa
        .from('conversation_members')
        .select('conversation_id, conversations!inner(id, kind, title, updated_at)')
        .eq('user_id', me)
        .isFilter('left_at', null);

    final convs = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      final c = r['conversations'] as Map<String, dynamic>;
      convs[c['id'] as String] = c;
    }

    final dmIds = [
      for (final c in convs.values)
        if (c['kind'] == 'dm') c['id'] as String
    ];
    final dmNames = <String, String>{};
    if (dmIds.isNotEmpty) {
      final others = await supa
          .from('conversation_members')
          .select('conversation_id, profiles(username, first_name, last_name, display_name)')
          .inFilter('conversation_id', dmIds)
          .neq('user_id', me);
      for (final o in others) {
        dmNames[o['conversation_id'] as String] =
            personName(o['profiles'] as Map<String, dynamic>?, unnamed);
      }
    }

    final items = [
      for (final c in convs.values)
        _ChatItem(
          c['id'] as String,
          c['kind'] as String,
          c['kind'] == 'dm'
              ? (dmNames[c['id']] ?? unnamed)
              : ((c['title'] as String?) ?? unnamed),
          DateTime.tryParse('${c['updated_at']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
        )
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return items;
  }

  void _reload() => setState(() => _future = _load());

  IconData _icon(String kind) => switch (kind) {
        'group' => Icons.groups_rounded,
        'channel' => Icons.campaign_rounded,
        _ => Icons.person_rounded,
      };

  Future<void> _open(String id, String title) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ChatScreen(conversationId: id, title: title)),
    );
    if (mounted) _reload();
  }

  Future<void> _createConversation() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CreateConversationScreen()),
    );
    if (mounted) _reload();
  }

  Future<void> _openSearch() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SearchScreen()),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PAYOM'),
        actions: [
          IconButton(
            tooltip: tr(context, 'search'),
            icon: const Icon(Icons.search),
            onPressed: _openSearch,
          ),
          IconButton(
            tooltip: tr(context, 'new_group_channel'),
            icon: const Icon(Icons.group_add_rounded),
            onPressed: _createConversation,
          ),
          IconButton(
            tooltip: tr(context, 'settings'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openSearch,
        child: const Icon(Icons.edit_rounded),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _future;
        },
        child: FutureBuilder<List<_ChatItem>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(children: [
                const SizedBox(height: 120),
                Center(child: Text(tr(context, 'error_generic'))),
                Center(
                  child: TextButton(
                    onPressed: _reload,
                    child: Text(tr(context, 'retry')),
                  ),
                ),
              ]);
            }
            final items = snap.data!;
            if (items.isEmpty) {
              return ListView(children: [
                const SizedBox(height: 120),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    tr(context, 'no_chats'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ]);
            }
            return ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, i) {
                final c = items[i];
                return ListTile(
                  leading: CircleAvatar(child: Icon(_icon(c.kind))),
                  title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => _open(c.id, c.title),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
