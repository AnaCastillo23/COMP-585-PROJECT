import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/utils/lending_codes.dart';
import '../core/utils/profile_photo.dart';
import '../models/account_profile.dart';
import '../models/user_role.dart';
import '../widgets/lending_qr.dart';
import '../widgets/profile_avatar.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.role,
    required this.profile,
    required this.onSave,
    required this.onReplayTutorial,
  });

  final UserRole role;
  final AccountProfile profile;
  final SaveProfile onSave;
  final VoidCallback onReplayTutorial;

  String get _maskedId => profile.studentId.length < 4
      ? 'Not provided'
      : '•••• ${profile.studentId.substring(profile.studentId.length - 4)}';

  Future<void> _edit(BuildContext context) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProfileEditor(profile: profile, onSave: onSave),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated.')));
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
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Profile', style: theme.textTheme.headlineMedium),
                const SizedBox(height: 18),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        ProfileAvatar(
                          name: profile.name,
                          photo: profile.photo,
                          radius: 42,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          profile.name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(role.label, style: theme.textTheme.bodySmall),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: profile.loaded
                              ? () => _edit(context)
                              : null,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit profile'),
                        ),
                        const Divider(),
                        ListTile(
                          leading: const Icon(Icons.email_outlined),
                          title: const Text('University Email'),
                          subtitle: Text(profile.email),
                        ),
                        if (role == UserRole.student)
                          ListTile(
                            leading: const Icon(Icons.badge_outlined),
                            title: const Text('CSUN ID'),
                            subtitle: Text(_maskedId),
                          ),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            if (role == UserRole.student && profile.loaded)
                              OutlinedButton.icon(
                                onPressed: () => showLendingQr(
                                  context,
                                  kind: LendingCodeKind.student,
                                  id: profile.uid,
                                ),
                                icon: const Icon(Icons.qr_code_2),
                                label: const Text('Show student QR'),
                              ),
                            OutlinedButton.icon(
                              onPressed: onReplayTutorial,
                              icon: const Icon(Icons.school_outlined),
                              label: const Text('Replay tutorial'),
                            ),
                          ],
                        ),
                      ],
                    ),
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

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor({required this.profile, required this.onSave});

  final AccountProfile profile;
  final SaveProfile onSave;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.name);
  late Uint8List? _photo = widget.profile.photo;
  bool _replacePhoto = false;
  bool _picking = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 12 * 1024 * 1024) {
        if (mounted) setState(() => _error = 'Choose a picture under 12 MB.');
        return;
      }
      final thumbnail = await compute(
        makeProfileThumbnail,
        await file.readAsBytes(),
      );
      if (!mounted) return;
      if (thumbnail == null) {
        setState(
          () => _error = 'That picture could not be opened. Try a JPEG or PNG.',
        );
        return;
      }
      setState(() {
        _photo = thumbnail;
        _replacePhoto = true;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not choose the picture. Try again.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (!_key.currentState!.validate() || _saving || _picking) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        name: _name.text.trim(),
        replacePhoto: _replacePhoto,
        photo: _photo,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not save your profile. Please try again.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || _picking;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Edit profile'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProfileAvatar(name: _name.text, photo: _photo, radius: 36),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: busy ? null : _pickPhoto,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(
                        _photo == null ? 'Add photo' : 'Change photo',
                      ),
                    ),
                    if (_photo != null)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                _photo = null;
                                _replacePhoto = true;
                              }),
                        child: const Text('Remove photo'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _name,
                  enabled: !busy,
                  maxLength: maxProfileNameLength,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.name],
                  decoration: const InputDecoration(labelText: 'Display name'),
                  onChanged: (_) => setState(() {}),
                  onFieldSubmitted: (_) => _save(),
                  validator: (value) {
                    final name = (value ?? '').trim();
                    if (name.isEmpty) return 'Enter your name.';
                    if (name.length > maxProfileNameLength) {
                      return 'Shorten your name.';
                    }
                    return null;
                  },
                ),
                if (busy) const LinearProgressIndicator(),
                if (_error case final message?)
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save changes'),
          ),
        ],
      ),
    );
  }
}
