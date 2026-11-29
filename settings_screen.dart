import 'package:flutter/material.dart';

import '../config.dart';
import '../l10n/strings.dart';
import 'profile_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _setLanguage(BuildContext context, String code) async {
    appLang.value = code;
    try {
      await supa.from('user_settings').upsert({
        'user_id': supa.auth.currentUser!.id,
        'language': code,
      });
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr(context, 'error_generic'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'settings'))),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              tr(context, 'language'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final entry in supportedLangs.entries)
            ListTile(
              title: Text(entry.value),
              trailing: current == entry.key
                  ? Icon(Icons.check_rounded,
                      color: Theme.of(context).colorScheme.primary)
                  : null,
              onTap: () => _setLanguage(context, entry.key),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout_rounded),
            title: Text(tr(context, 'logout')),
            onTap: () async {
              Navigator.of(context).popUntil((r) => r.isFirst);
              await supa.auth.signOut();
            },
          ),
        ],
      ),
    );
  }
}
