import 'package:flutter/material.dart';

import '../models/account_profile.dart';
import '../models/user_role.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.profile,
    required this.role,
    required this.onAppearanceChanged,
    required this.onReplayTutorial,
  });

  final AccountProfile profile;
  final UserRole role;
  final Future<void> Function(AppAppearance) onAppearanceChanged;
  final VoidCallback onReplayTutorial;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _saving = false;
  String? _error;

  Future<void> _changeAppearance(AppAppearance? value) async {
    if (value == null || value == widget.profile.appearance || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onAppearanceChanged(value);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save appearance. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Settings', style: theme.textTheme.headlineMedium),
                const SizedBox(height: 18),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.contrast),
                          title: Text(
                            'Appearance',
                            style: theme.textTheme.titleMedium,
                          ),
                          subtitle: const Text(
                            'Your choice is saved to your account.',
                          ),
                        ),
                        RadioGroup<AppAppearance>(
                          groupValue: widget.profile.appearance,
                          onChanged: _changeAppearance,
                          child: Column(
                            children: [
                              for (final (value, label, subtitle) in const [
                                (
                                  AppAppearance.system,
                                  'Use device setting',
                                  'Follow this device’s light or dark appearance',
                                ),
                                (
                                  AppAppearance.light,
                                  'Light',
                                  'Use a light background',
                                ),
                                (
                                  AppAppearance.dark,
                                  'Dark',
                                  'Use a dark background',
                                ),
                              ])
                                RadioListTile<AppAppearance>(
                                  value: value,
                                  enabled: !_saving && widget.profile.loaded,
                                  title: Text(label),
                                  subtitle: Text(subtitle),
                                ),
                            ],
                          ),
                        ),
                        if (_saving) const LinearProgressIndicator(),
                        if (_error case final error?)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              error,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.school_outlined),
                    title: const Text('Replay tutorial'),
                    subtitle: Text(
                      'Open the ${widget.role.label.toLowerCase()} walkthrough',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: widget.onReplayTutorial,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
