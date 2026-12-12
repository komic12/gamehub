import 'package:flutter/material.dart';
import '../services/player_experience_service.dart';
import '../services/profile_service.dart';
import 'profile_screen.dart';
import 'tournaments_screen.dart';
import 'game_picker_screen.dart';
import 'cpu_setup_screen.dart';
import 'leaderboard_screen.dart';
import 'match_history_screen.dart';
import 'achievements_screen.dart';
import 'settings_screen.dart';
import 'friends_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.profileService,
    required this.experienceService,
  });
  final ProfileService profileService;
  final PlayerExperienceService experienceService;

  @override
  Widget build(BuildContext context) {
    final name = profileService.profile.username;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'GameHub by Komic',
          style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .5),
        ),
        actions: [
          IconButton(
            tooltip: 'My profile',
            onPressed:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => ProfileScreen(
                          profileService: profileService,
                          experienceService: experienceService,
                        ),
                  ),
                ),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF38204E),
                    Color(0xFF17131D),
                    Color(0xFF4A2C17),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: const Color(0x55FFC83D)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.workspace_premium,
                        color: Color(0xFFFFC83D),
                        size: 30,
                      ),
                      SizedBox(width: 9),
                      Text(
                        'GAMEHUB',
                        style: TextStyle(
                          letterSpacing: 2,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Welcome, $name!',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text('Play. Connect. Compete.'),
                  const SizedBox(height: 14),
                  const Text(
                    'by Komic',
                    style: TextStyle(
                      color: Color(0xFFFFC83D),
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'PLAY WITH FRIENDS',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                letterSpacing: 1.1,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ModeCard(
                    icon: Icons.add_circle_outline,
                    title: 'CREATE GAME',
                    subtitle: 'Create a room for friends nearby',
                    color: const Color(0xFF8B35F2),
                    onTap:
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (_) => GamePickerScreen(
                                  isHost: true,
                                  username: name,
                                  profileId: profileService.profile.id,
                                  experienceService: experienceService,
                                ),
                          ),
                        ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ModeCard(
                    icon: Icons.login,
                    title: 'JOIN GAME',
                    subtitle: 'Discover a room or scan code',
                    color: const Color(0xFF248B4B),
                    onTap:
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (_) => GamePickerScreen(
                                  isHost: false,
                                  username: name,
                                  profileId: profileService.profile.id,
                                  experienceService: experienceService,
                                ),
                          ),
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(
              'YOUR GAME HUB',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                letterSpacing: 1.1,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 10),
            _MenuTile(
              icon: Icons.phone_android,
              title: 'Same-phone play',
              subtitle: 'Pass one device between the players',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => GamePickerScreen(
                            isHost: true,
                            isLocal: true,
                            username: name,
                            profileId: profileService.profile.id,
                            experienceService: experienceService,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.psychology_alt_outlined,
              title: 'Solo Play',
              subtitle: 'Play Chess or Checkers against the computer',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => CpuSetupScreen(
                            username: name,
                            profileId: profileService.profile.id,
                            experienceService: experienceService,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.emoji_events_outlined,
              title: 'Tournaments',
              subtitle: 'Separate competitions for each game',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => TournamentsScreen(
                            username: name,
                            profileId: profileService.profile.id,
                            experienceService: experienceService,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.person_outline,
              title: 'Player profile',
              subtitle: 'Username and profile picture',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => ProfileScreen(
                            profileService: profileService,
                            experienceService: experienceService,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.leaderboard_outlined,
              title: 'Leaderboards',
              subtitle: 'Local game and tournament rankings',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => LeaderboardScreen(
                            experienceService: experienceService,
                            playerId: profileService.profile.id,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.people_alt_outlined,
              title: 'Friends & invitations',
              subtitle: 'Manage GameHub friends and invitations',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => FriendsScreen(
                            username: name,
                            profileId: profileService.profile.id,
                            experienceService: experienceService,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.workspace_premium_outlined,
              title: 'Achievements',
              subtitle: 'Track your game milestones',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => AchievementsScreen(
                            experienceService: experienceService,
                            playerId: profileService.profile.id,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.history_rounded,
              title: 'Match history',
              subtitle: 'Review completed games',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => MatchHistoryScreen(
                            experienceService: experienceService,
                            playerId: profileService.profile.id,
                          ),
                    ),
                  ),
            ),
            _MenuTile(
              icon: Icons.settings_outlined,
              title: 'Settings',
              subtitle: 'Appearance, gameplay and privacy',
              onTap:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => SettingsScreen(
                            experienceService: experienceService,
                          ),
                    ),
                  ),
            ),
            const SizedBox(height: 12),
            const Text(
              'CHESS  •  CHECKERS  •  LUDO  •  SAME-NETWORK PLAY',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.2,
                color: Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(20),
    child: Ink(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .8)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 32,
              color:
                  color == const Color(0xFF248B4B)
                      ? const Color(0xFF65D68A)
                      : const Color(0xFFC18BFF),
            ),
            const SizedBox(height: 13),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 9),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      leading: CircleAvatar(
        backgroundColor: const Color(0xFF34233F),
        child: Icon(icon, color: const Color(0xFFFFC83D)),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
