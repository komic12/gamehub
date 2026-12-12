import 'package:flutter/material.dart';

import '../models/player_experience.dart';
import '../services/player_experience_service.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.experienceService,
    required this.playerId,
  });

  final PlayerExperienceService experienceService;
  final String playerId;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  String _selection = 'All games';

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.experienceService,
    builder: (context, _) {
      final service = widget.experienceService;
      final tournament = _selection == 'Tournaments';
      final entries = service.leaderboard(
        game:
            const {'Chess', 'Checkers', 'Ludo'}.contains(_selection)
                ? _selection
                : null,
        includePlayerId: widget.playerId,
        tournamentsOnly: tournament,
      );
      return Scaffold(
        appBar: AppBar(title: const Text('Local leaderboards')),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const _LocalOnlyNotice(
              text:
                  'Rankings use match results saved on this device. They are not shared globally.',
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _selection,
              decoration: const InputDecoration(labelText: 'Leaderboard'),
              items:
                  const [
                        'All games',
                        'Chess',
                        'Checkers',
                        'Ludo',
                        'Tournaments',
                      ]
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _selection = value);
              },
            ),
            const SizedBox(height: 14),
            if (entries.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No completed matches yet. Play a game to build your local leaderboard.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              for (var index = 0; index < entries.length; index++)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor:
                          index == 0
                              ? const Color(0xFFFFC83D)
                              : const Color(0xFF34233F),
                      foregroundColor:
                          index == 0 ? const Color(0xFF17131D) : Colors.white,
                      child: Text('${_rank(entries, index, tournament)}'),
                    ),
                    title: Text(
                      entries[index].username,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      tournament
                          ? '${entries[index].stats.tournamentVictories} tournament victories • '
                              '${entries[index].stats.tournamentsPlayed} played'
                          : '${entries[index].stats.wins} W • '
                              '${entries[index].stats.draws} D • '
                              '${entries[index].stats.losses} L',
                    ),
                    trailing: Text(
                      tournament
                          ? '${entries[index].stats.tournamentVictories} 🏆'
                          : '${entries[index].stats.winPercentage.toStringAsFixed(0)}%',
                      style: const TextStyle(
                        color: Color(0xFFFFD978),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
          ],
        ),
      );
    },
  );
}

int _rank(List<LeaderboardEntry> entries, int index, bool tournamentsOnly) {
  if (index == 0) return 1;
  final current = entries[index].stats;
  final previous = entries[index - 1].stats;
  final tied =
      tournamentsOnly
          ? current.tournamentVictories == previous.tournamentVictories &&
              current.tournamentsPlayed == previous.tournamentsPlayed
          : current.winPercentage == previous.winPercentage &&
              current.wins == previous.wins &&
              current.gamesPlayed == previous.gamesPlayed;
  if (tied) {
    return _rank(entries, index - 1, tournamentsOnly);
  }
  return index + 1;
}

class _LocalOnlyNotice extends StatelessWidget {
  const _LocalOnlyNotice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFF211A2B),
    child: ListTile(
      leading: const Icon(Icons.storage_rounded, color: Color(0xFFFFC83D)),
      title: Text(text),
      dense: true,
    ),
  );
}
