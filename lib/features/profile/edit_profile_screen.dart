import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/media/upload_image.dart';
import '../../core/validators.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/auth_controller.dart';
import 'profile_repository.dart';

/// Display name and profile photo. The photo uploads as soon as it is picked; the change is
/// saved with the "Lưu" button.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: ref.read(authControllerProvider).value?.displayName ?? '',
  );
  String? _newAvatarKey;
  String? _newAvatarPath;
  bool _removeAvatar = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final file = await pickPhoto();
    if (file == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final key = await ref.read(imageUploaderProvider).upload(file, purpose: 'avatar');
      setState(() {
        _newAvatarKey = key;
        _newAvatarPath = file.path;
        _removeAvatar = false;
      });
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final me = ref.read(authControllerProvider).value;
    if (me == null || _busy || !_form.currentState!.validate()) return;
    final name = _name.text.trim();
    final nameChanged = name != me.displayName;
    if (!nameChanged && _newAvatarKey == null && !_removeAvatar) {
      context.go('/me');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref
          .read(profileRepositoryProvider)
          .updateProfile(
            displayName: nameChanged ? name : null,
            avatarKey: _newAvatarKey,
            removeAvatar: _removeAvatar,
          );
      await ref.read(authControllerProvider.notifier).setMe(updated);
      if (mounted) context.go('/me');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authControllerProvider).value;
    if (me == null) return const Scaffold(body: SizedBox.shrink());
    final hasPhoto = !_removeAvatar && (_newAvatarKey != null || me.avatarUrl != null);
    return Scaffold(
      appBar: AppBar(title: const Text('Sửa hồ sơ')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: _newAvatarPath != null
                    ? CircleAvatar(radius: 48, backgroundImage: FileImage(File(_newAvatarPath!)))
                    : UserAvatar(
                        name: _name.text,
                        url: _removeAvatar ? null : me.avatarUrl,
                        radius: 48,
                      ),
              ),
              if (_newAvatarPath != null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Ảnh mới đã tải lên, bấm Lưu để dùng', textAlign: TextAlign.center),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : _pickAvatar,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Đổi ảnh'),
                  ),
                  if (hasPhoto)
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _removeAvatar = true;
                              _newAvatarKey = null;
                              _newAvatarPath = null;
                            }),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Gỡ ảnh'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FormErrorBanner(_error),
              AppTextField(
                key: const Key('profile.name'),
                controller: _name,
                label: 'Tên hiển thị',
                icon: Icons.person_outline,
                maxLength: 60,
                validator: validateDisplayName,
                enabled: !_busy,
              ),
              const SizedBox(height: 12),
              Text('Email: ${me.email}', style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 24),
              PrimaryButton(
                key: const Key('profile.save'),
                label: 'Lưu',
                busy: _busy,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
