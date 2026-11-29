import 'dart:async';

import 'package:flutter/material.dart';

import '../config.dart';
import '../l10n/strings.dart';
import 'chat_screen.dart';
import 'home_screen.dart' show personName;

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(text));
  }

  Future<void> _search(String text) async {
    final q = text.trim();
    if (q.length < 3) {
      setState(() {
        _results = [];
        _searched = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await supa.rpc('search_users', params: {'q': q});
      if (!mounted || _controller.text.trim() != q) return;
      setState(() {
        _results = List<Map<String, dynamic>>.from(data as List);
        _searched = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = tr(context, 'error_generic');
        _loading = false;
      });
    }
  }

  Future<void> _startChat(Map<String, dynamic> user) async {
    try {
      final id = await supa.rpc('start_dm', params: {'other_id': user['id']});
      if (!mounted) return;
      final title = personName(user, tr(context, 'unnamed'));
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(conversationId: id as String, title: title),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr(context, 'error_generic'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          onChanged: _onChanged,
          decoration: InputDecoration(
            hintText: tr(context, 'search_hint'),
            border: InputBorder.none,
            filled: false,
          ),
        ),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) return Center(child: Text(_error!));
        if (!_searched) {
          return Center(
            child: Text(tr(context, 'search_min'),
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          );
        }
        if (_results.isEmpty) return Center(child: Text(tr(context, 'no_results')));
        return ListView.builder(
          itemCount: _results.length,
          itemBuilder: (context, i) {
            final u = _results[i];
            return ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
              title: Text(personName(u, tr(context, 'unnamed'))),
              subtitle: Text('@${u['username']}'),
              onTap: () => _startChat(u),
            );
          },
        );
      }),
    );
  }
}
