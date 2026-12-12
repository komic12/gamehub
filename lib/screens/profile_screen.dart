import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../services/player_experience_service.dart';
import '../services/profile_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.profileService,
    required this.experienceService,
  });
  final ProfileService profileService;
  final PlayerExperienceService experienceService;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _nameController;
  String? _avatarPath;
  bool _avatarRemoved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.profileService.profile.username,
    );
    _avatarPath = widget.profileService.profile.avatarPath;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 512,
    );
    if (image != null) {
      setState(() {
        _avatarPath = image.path;
        _avatarRemoved = false;
      });
    }
  }

  Future<void> _save() async {
    try {
      await widget.profileService.save(
        username: _nameController.text,
        avatarPath: _avatarPath,
        clearAvatar: _avatarRemoved,
      );
    } on ArgumentError catch (error) {
      setState(() => _error = error.message.toString());
      return;
    } catch (error) {
      setState(() => _error = 'Could not save your profile: $error');
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profile saved on this device')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.experienceService.statsFor(
      widget.profileService.profile.id,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Player profile')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: InkWell(
              onTap: _pickImage,
              borderRadius: BorderRadius.circular(60),
              child: CircleAvatar(
                radius: 54,
                backgroundImage:
                    _avatarPath != null && File(_avatarPath!).existsSync()
                        ? FileImage(File(_avatarPath!))
                        : null,
                child:
                    _avatarPath == null
                        ? const Icon(Icons.add_a_photo_outlined, size: 32)
                        : null,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Center(child: Text('Tap the picture to change avatar')),
          if (_avatarPath != null)
            Center(
              child: TextButton.icon(
                onPressed:
                    () => setState(() {
                      _avatarPath = null;
                      _avatarRemoved = true;
                    }),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove avatar'),
              ),
            ),
          const SizedBox(height: 30),
          TextField(
            controller: _nameController,
            maxLength: 18,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Username',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.person_outline),
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('GameHub ID'),
                  subtitle: SelectableText(widget.profileService.profile.id),
                  trailing: IconButton(
                    tooltip: 'Copy GameHub ID',
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: widget.profileService.profile.id),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('GameHub ID copied')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: const Text('Player since'),
                  subtitle: Text(
                    widget.profileService.profile.createdAt == null
                        ? 'Date unavailable'
                        : widget.profileService.profile.createdAt!
                            .toLocal()
                            .toString()
                            .split(' ')
                            .first,
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.bar_chart_rounded),
              title: const Text('Local match record'),
              subtitle: Text(
                '${stats.gamesPlayed} played • ${stats.wins} wins • '
                '${stats.draws} draws • ${stats.losses} losses',
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.orangeAccent),
              ),
            ),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save profile'),
          ),
          const SizedBox(height: 12),
          const Text(
            'This profile is stored locally. No account, email or phone number is needed.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60),
          ),
        ],
      ),
    );
  }
}
