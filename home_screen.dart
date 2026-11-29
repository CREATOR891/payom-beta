import 'package:flutter/material.dart';

import '../config.dart';
import '../l10n/strings.dart';
import 'chat_screen.dart';
import 'create_conversation_screen.dart';
import 'profile_screen.dart';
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
  final full = '${p['first_name'] ?? ''} ${p['last_name'] ?? ''}'.trim();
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
  int _tabIndex = 0;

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
          DateTime.tryParse('${c['updated_at']}') ??
              DateTime.fromMillisecondsSinceEpoch(0),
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

  Color _avatarColor(String kind, ColorScheme scheme) => switch (kind) {
        'group' => const Color(0xFF795BDF),
        'channel' => const Color(0xFF08A9B8),
        _ => scheme.primary,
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

  Future<void> _openProfile() async {
    setState(() => _tabIndex = 2);
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
    if (mounted) setState(() => _tabIndex = 0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isChannels = _tabIndex == 1;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF54D7FF), Color(0xFF2878FF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: const Text('P', style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w900, fontSize: 21,
              )),
            ),
            const SizedBox(width: 10),
            Text(isChannels ? tr(context, 'channels') : 'PAYOM',
                style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: .4)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr(context, 'search'),
            icon: const Icon(Icons.search_rounded),
            onPressed: _openSearch,
          ),
          IconButton(
            tooltip: tr(context, 'new_group_channel'),
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: _createConversation,
          ),
          IconButton(
            tooltip: tr(context, 'settings'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          const SizedBox(width: 5),
        ],
      ),
      floatingActionButton: isChannels ? null : FloatingActionButton(
        onPressed: _openSearch,
        elevation: 4,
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
                Center(child: TextButton(
                  onPressed: _reload,
                  child: Text(tr(context, 'retry')),
                )),
              ]);
            }
            final allItems = snap.data ?? [];
            final items = allItems.where((c) =>
              isChannels ? c.kind == 'channel' : c.kind != 'channel'
            ).toList();
            if (items.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 105),
                  Icon(
                    isChannels ? Icons.campaign_rounded : Icons.forum_rounded,
                    size: 58,
                    color: scheme.primary.withValues(alpha: .55),
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 34),
                    child: Text(
                      tr(context, isChannels ? 'no_channels' : 'no_chats'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 15),
                    ),
                  ),
                ],
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 5),
              itemBuilder: (context, i) {
                final c = items[i];
                return Card(
                  elevation: 0,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    leading: CircleAvatar(
                      radius: 25,
                      backgroundColor: _avatarColor(c.kind, scheme).withValues(alpha: .14),
                      child: Icon(_icon(c.kind), color: _avatarColor(c.kind, scheme)),
                    ),
                    title: Text(c.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      c.kind == 'channel'
                          ? tr(context, 'channel')
                          : c.kind == 'group' ? tr(context, 'group') : tr(context, 'chats'),
                      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                    ),
                    trailing: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                    onTap: () => _open(c.id, c.title),
                  ),
                );
              },
            );
          },
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 72,
        selectedIndex: _tabIndex == 2 ? 0 : _tabIndex,
        onDestinationSelected: (index) {
          if (index == 2) {
            _openProfile();
          } else {
            setState(() => _tabIndex = index);
          }
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon: const Icon(Icons.chat_bubble_rounded),
            label: tr(context, 'chats'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.campaign_outlined),
            selectedIcon: const Icon(Icons.campaign_rounded),
            label: tr(context, 'channels'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline_rounded),
            selectedIcon: const Icon(Icons.person_rounded),
            label: tr(context, 'my_profile'),
          ),
        ],
      ),
    );
  }
}
