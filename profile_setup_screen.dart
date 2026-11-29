import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../l10n/strings.dart';

/// Обязательное заполнение профиля после первого входа:
/// имя, фамилия, уникальный username и номер телефона.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _username = TextEditingController();
  final _phone = TextEditingController(text: '+');
  bool _busy = false;
  String? _error;

  static final _usernameRe = RegExp(r'^[a-zA-Z0-9_]{3,32}$');
  static final _phoneRe = RegExp(r'^\+[1-9][0-9]{7,14}$');

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _username.dispose();
    _phone.dispose();
    super.dispose();
  }

  String _cleanPhone() => _phone.text.replaceAll(RegExp(r'[^+0-9]'), '');

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final uid = supa.auth.currentUser!.id;
    final first = _first.text.trim();
    final last = _last.text.trim();

    try {
      await supa.from('user_phones').upsert({
        'user_id': uid,
        'phone': _cleanPhone(),
      });
    } on PostgrestException catch (e) {
      _fail(e.code == '23505' ? 'phone_taken' : 'error_generic');
      return;
    } catch (_) {
      _fail('error_generic');
      return;
    }

    try {
      final display = '$first $last';
      await supa.from('profiles').update({
        'first_name': first,
        'last_name': last,
        'username': _username.text.trim().toLowerCase(),
        'display_name': display.length > 64 ? display.substring(0, 64) : display,
        'profile_completed': true,
      }).eq('id', uid);
    } on PostgrestException catch (e) {
      _fail(e.code == '23505' ? 'username_taken' : 'error_generic');
      return;
    } catch (_) {
      _fail('error_generic');
      return;
    }

    if (mounted) widget.onDone();
  }

  void _fail(String key) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = tr(context, key);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String? required(String? v) =>
        (v ?? '').trim().isEmpty ? tr(context, 'required') : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'profile_title')),
        actions: [
          TextButton(
            onPressed: () => supa.auth.signOut(),
            child: Text(tr(context, 'logout')),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr(context, 'profile_hint'),
                        style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: _first,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(labelText: tr(context, 'first_name')),
                      validator: required,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _last,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(labelText: tr(context, 'last_name')),
                      validator: required,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _username,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: tr(context, 'username'),
                        prefixText: '@',
                      ),
                      validator: (v) => _usernameRe.hasMatch((v ?? '').trim())
                          ? null
                          : tr(context, 'username_invalid'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(labelText: tr(context, 'phone')),
                      validator: (_) => _phoneRe.hasMatch(_cleanPhone())
                          ? null
                          : tr(context, 'phone_invalid'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: scheme.error)),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _save,
                      child: _busy
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(tr(context, 'save')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
