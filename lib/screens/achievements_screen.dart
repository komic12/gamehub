import 'package:flutter/material.dart';

import '../models/player_experience.dart';
import '../services/player_experience_service.dart';

class AchievementsScreen extends StatelessWidget {
  const AchievementsScreen({
    super.key,
    required this.experienceService,
    required this.playerId,
  });

  final PlayerExperienceService experienceService;
  final String playerId;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: experienceService,
    builder: (context, _) {
      final achievements = experienceService.achievementsFor(playerId);
      final unlocked = achievements.where((item) => item.unlocked).length;
      return Scaffold(
        appBar: AppBar(title: const Text('Achievements')),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.workspace_premium,
                  color: Color(0xFFFFC83D),
                  size: 32,
                ),
                title: Text('$unlocked / ${achievements.length} unlocked'),
                subtitle: const Text(
                  'Earned from completed local match results.',
                ),
              ),
            ),
            for (final achievement in achievements)
              _AchievementTile(achievement: achievement),
          ],
        ),
      );
    },
  );
}

class _AchievementTile extends StatelessWidget {
  const _AchievementTile({required this.achievement});

  final AchievementProgress achievement;

  @override
  Widget build(BuildContext context) {
    final progress = achievement.progress / achievement.target;
    return Card(
      color: achievement.unlocked ? null : const Color(0xFF17141D),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              achievement.unlocked
                  ? const Color(0xFF4A3611)
                  : const Color(0xFF292531),
          child: Icon(
            achievement.unlocked
                ? Icons.emoji_events_rounded
                : Icons.lock_outline,
            color:
                achievement.unlocked ? const Color(0xFFFFC83D) : Colors.white54,
          ),
        ),
        title: Text(
          achievement.title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: achievement.unlocked ? Colors.white : Colors.white70,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(achievement.description),
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: Colors.white12,
            ),
            const SizedBox(height: 4),
            Text(
              achievement.unlocked
                  ? 'Unlocked ${achievement.unlockedAt!.toLocal().toString().split('.').first}'
                  : '${achievement.progress} / ${achievement.target}',
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ],
        ),
        isThreeLine: true,
      ),
    );
  }
}
