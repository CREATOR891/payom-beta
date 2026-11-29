import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../l10n/strings.dart';
import 'auth_screen.dart';
import 'home_screen.dart';
import 'profile_setup_screen.dart';

/// Решает, что показать: вход, заполнение профиля или список чатов.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supa.auth.onAuthStateChange,
      builder: (context, snap) {
        final session = snap.data?.session ?? supa.auth.currentSession;
        if (session == null) return const AuthScreen();
        return ProfileGate(key: ValueKey(session.user.id));
      },
    );
  }
}

class ProfileGate extends StatefulWidget {
  const ProfileGate({super.key});

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  bool _loading = true;
  bool _failed = false;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final uid = supa.auth.currentUser!.id;
      final profile = await supa
          .from('profiles')
          .select('profile_completed')
          .eq('id', uid)
          .maybeSingle();
      final settings = await supa
          .from('user_settings')
          .select('language')
          .eq('user_id', uid)
          .maybeSingle();
      if (profile == null) throw Exception('profile not found');
      final lang = settings?['language'] as String?;
      if (lang != null && supportedLangs.containsKey(lang)) {
        appLang.value = lang;
      }
      if (!mounted) return;
      setState(() {
        _completed = profile['profile_completed'] == true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_failed) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tr(context, 'error_generic')),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _load,
                style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                child: Text(tr(context, 'retry')),
              ),
              TextButton(
                onPressed: () => supa.auth.signOut(),
                child: Text(tr(context, 'logout')),
              ),
            ],
          ),
        ),
      );
    }
    if (!_completed) return ProfileSetupScreen(onDone: _load);
    return const HomeScreen();
  }
}
