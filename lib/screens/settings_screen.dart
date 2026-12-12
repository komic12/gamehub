import 'package:flutter/material.dart';

import '../models/player_experience.dart';
import '../services/player_experience_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.experienceService});

  final PlayerExperienceService experienceService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _saving = false;

  Future<void> _update(GameHubSettings settings) async {
    setState(() => _saving = true);
    try {
      await widget.experienceService.updateSettings(settings);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save settings: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetStatistics() async {
    final reset = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Reset local statistics?'),
            content: const Text(
              'This removes all saved match records, tournament results, statistics, and achievement unlocks. Your player ID, friends, and settings remain.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Reset statistics'),
              ),
            ],
          ),
    );
    if (reset != true || !mounted) return;
    try {
      await widget.experienceService.resetStatistics();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reset statistics: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.experienceService;
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final settings = service.settings;
        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const _SettingsSectionTitle('APPEARANCE'),
              DropdownButtonFormField<String>(
                initialValue: settings.themeMode,
                decoration: const InputDecoration(labelText: 'Theme'),
                items: const [
                  DropdownMenuItem(value: 'dark', child: Text('Dark')),
                  DropdownMenuItem(value: 'light', child: Text('Light')),
                ],
                onChanged:
                    _saving
                        ? null
                        : (value) {
                          if (value != null) {
                            _update(settings.copyWith(themeMode: value));
                          }
                        },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: settings.accentColor,
                decoration: const InputDecoration(labelText: 'Accent color'),
                items:
                    const [
                          (0xFF8B35F2, 'Royal purple'),
                          (0xFFB63BD1, 'Orchid'),
                          (0xFFE0A92F, 'Antique gold'),
                          (0xFFC64A3B, 'Garnet'),
                        ]
                        .map(
                          (choice) => DropdownMenuItem(
                            value: choice.$1,
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 9,
                                  backgroundColor: Color(choice.$1),
                                ),
                                const SizedBox(width: 10),
                                Text(choice.$2),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                onChanged:
                    _saving
                        ? null
                        : (value) {
                          if (value != null) {
                            _update(settings.copyWith(accentColor: value));
                          }
                        },
              ),
              const SizedBox(height: 18),
              const _SettingsSectionTitle('GAMEPLAY'),
              SwitchListTile(
                title: const Text('Board animations'),
                subtitle: const Text('Reduce motion when disabled.'),
                value: settings.animations,
                onChanged:
                    _saving
                        ? null
                        : (value) =>
                            _update(settings.copyWith(animations: value)),
              ),
              SwitchListTile(
                title: const Text('Vibration feedback'),
                subtitle: const Text('Use haptics for game moves.'),
                value: settings.vibration,
                onChanged:
                    _saving
                        ? null
                        : (value) =>
                            _update(settings.copyWith(vibration: value)),
              ),
              SwitchListTile(
                title: const Text('Confirm before restarting'),
                subtitle: const Text('Ask before discarding an active match.'),
                value: settings.confirmBeforeRestart,
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(confirmBeforeRestart: value),
                        ),
              ),
              const SizedBox(height: 18),
              const _SettingsSectionTitle('NOTIFICATIONS'),
              SwitchListTile(
                title: const Text('Friend requests'),
                value: settings.friendRequestNotifications,
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(friendRequestNotifications: value),
                        ),
              ),
              SwitchListTile(
                title: const Text('Game invitations'),
                value: settings.gameInvitationNotifications,
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(gameInvitationNotifications: value),
                        ),
              ),
              SwitchListTile(
                title: const Text('Tournament invitations'),
                value: settings.tournamentNotifications,
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(tournamentNotifications: value),
                        ),
              ),
              SwitchListTile(
                title: const Text('Achievement unlocks'),
                value: settings.achievementNotifications,
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(achievementNotifications: value),
                        ),
              ),
              const SizedBox(height: 12),
              const _SettingsSectionTitle('PRIVACY'),
              DropdownButtonFormField<String>(
                initialValue: settings.profileVisibility,
                decoration: const InputDecoration(
                  labelText: 'Profile visibility',
                ),
                items: const [
                  DropdownMenuItem(value: 'private', child: Text('Private')),
                  DropdownMenuItem(value: 'friends', child: Text('Friends')),
                  DropdownMenuItem(value: 'lan', child: Text('Nearby players')),
                ],
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(profileVisibility: value),
                        ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                title: const Text('Share my GameHub ID in nearby rooms'),
                subtitle: const Text(
                  'Lets match records identify you across devices. The ID is shared only with nearby game participants.',
                ),
                value: settings.shareProfileOnLan,
                onChanged:
                    _saving
                        ? null
                        : (value) => _update(
                          settings.copyWith(shareProfileOnLan: value),
                        ),
              ),
              SwitchListTile(
                title: const Text('Allow nearby room discovery'),
                subtitle: const Text(
                  'Let compatible nearby devices find games you host. QR invites and room codes remain available.',
                ),
                value: settings.lanDiscoverable,
                onChanged:
                    _saving
                        ? null
                        : (value) =>
                            _update(settings.copyWith(lanDiscoverable: value)),
              ),
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'GameHub has no online account or cloud backend. Friends, history, settings, and leaderboards are stored on this device. Nearby invitations only reach compatible devices close to you.',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const _SettingsSectionTitle('LOCAL DATA'),
              OutlinedButton.icon(
                onPressed: _saving ? null : _resetStatistics,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Reset match and tournament statistics'),
              ),
              if (service.loadWarning != null) ...[
                const SizedBox(height: 12),
                Text(
                  service.loadWarning!,
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'Sound and music controls are omitted because the app has no audio playback system.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8, top: 4),
    child: Text(
      title,
      style: const TextStyle(
        letterSpacing: 1.1,
        fontWeight: FontWeight.w900,
        color: Color(0xFFFFD978),
      ),
    ),
  );
}
