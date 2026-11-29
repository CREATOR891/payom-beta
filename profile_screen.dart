import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../l10n/strings.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _username = TextEditingController();
  final _phone = TextEditingController();
  final _description = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  String? _avatarPath;
  String? _error;

  String get _uid => supa.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _username.dispose();
    _phone.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await supa.from('profiles').select(
        'first_name,last_name,username,avatar_path,description',
      ).eq('id', _uid).single();
      final phone = await supa.from('user_phones').select('phone')
          .eq('user_id', _uid).maybeSingle();
      if (!mounted) return;
      _first.text = (profile['first_name'] ?? '').toString();
      _last.text = (profile['last_name'] ?? '').toString();
      _username.text = (profile['username'] ?? '').toString();
      _phone.text = (phone?['phone'] ?? '').toString();
      _description.text = (profile['description'] ?? '').toString();
      _avatarPath = profile['avatar_path'] as String?;
    } catch (_) {
      if (mounted) _error = tr(context, 'error_generic');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeAvatar() async {
    final source = await showModalBottomSheet<ImageSource>(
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
    if (source == null) return;
    final image = await ImagePicker().pickImage(
      source: source, imageQuality: 82, maxWidth: 1200,
    );
    if (image == null) return;
    setState(() { _uploading = true; _error = null; });
    try {
      final path = '$_uid/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await supa.storage.from('avatars').upload(
        path, File(image.path),
      );
      await supa.from('profiles').update({'avatar_path': path}).eq('id', _uid);
      if (mounted) setState(() => _avatarPath = path);
    } catch (_) {
      if (mounted) setState(() => _error = tr(context, 'error_generic'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    final first = _first.text.trim();
    final last = _last.text.trim();
    final username = _username.text.trim().toLowerCase();
    final phone = _phone.text.replaceAll(RegExp(r'[^+0-9]'), '');
    if (first.isEmpty || last.isEmpty ||
        !RegExp(r'^[a-zA-Z0-9_]{3,32}$').hasMatch(username) ||
        !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phone)) {
      setState(() => _error = tr(context, 'profile_invalid'));
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await supa.from('profiles').update({
        'first_name': first,
        'last_name': last,
        'username': username,
        'description': _description.text.trim(),
        'display_name': '$first $last'.length > 64
            ? '$first $last'.substring(0, 64) : '$first $last',
      }).eq('id', _uid);
      await supa.from('user_phones').upsert({'user_id': _uid, 'phone': phone});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() {
        _error = e.toString().contains('23505')
            ? tr(context, 'username_taken') : tr(context, 'error_generic');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatarUrl = _avatarPath == null
        ? null : supa.storage.from('avatars').getPublicUrl(_avatarPath!);
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'my_profile'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(20), children: [
              Center(
                child: Stack(alignment: Alignment.bottomRight, children: [
                  CircleAvatar(
                    radius: 54,
                    backgroundImage: avatarUrl == null ? null : NetworkImage(avatarUrl),
                    child: avatarUrl == null ? const Icon(Icons.person, size: 54) : null,
                  ),
                  IconButton.filled(
                    onPressed: _uploading ? null : _changeAvatar,
                    icon: _uploading
                        ? const SizedBox(width: 18, height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.camera_alt),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              TextField(controller: _first, decoration: InputDecoration(labelText: tr(context, 'first_name'))),
              const SizedBox(height: 12),
              TextField(controller: _last, decoration: InputDecoration(labelText: tr(context, 'last_name'))),
              const SizedBox(height: 12),
              TextField(controller: _username, decoration: InputDecoration(labelText: tr(context, 'username'), prefixText: '@')),
              const SizedBox(height: 12),
              TextField(controller: _phone, keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: tr(context, 'phone'))),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                minLines: 3,
                maxLines: 5,
                maxLength: 160,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'О себе',
                  hintText: 'Расскажите немного о себе',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving ? const CircularProgressIndicator() : Text(tr(context, 'save')),
              ),
            ]),
    );
  }
}
