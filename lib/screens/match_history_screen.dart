import 'package:flutter/material.dart';

import '../models/player_experience.dart';
import '../services/player_experience_service.dart';

class MatchHistoryScreen extends StatefulWidget {
  const MatchHistoryScreen({
    super.key,
    required this.experienceService,
    required this.playerId,
  });

  final PlayerExperienceService experienceService;
  final String playerId;

  @override
  State<MatchHistoryScreen> createState() => _MatchHistoryScreenState();
}

class _MatchHistoryScreenState extends State<MatchHistoryScreen> {
  String _game = 'All games';
  String _mode = 'All modes';
  String _result = 'All results';
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesResult(MatchRecord match) {
    if (_result == 'All results') return true;
    final isWinner = match.winnerId == widget.playerId;
    if (_result == 'Wins') return !match.isDraw && isWinner;
    if (_result == 'Losses') return !match.isDraw && !isWinner;
    return match.isDraw;
  }

  Future<void> _clearHistory() async {
    final clear = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Clear match history?'),
            content: const Text(
              'This removes locally saved match records and match statistics. Tournament records and your profile will remain.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Clear history'),
              ),
            ],
          ),
    );
    if (clear != true || !mounted) return;
    try {
      await widget.experienceService.clearMatchHistory();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not clear match history: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.experienceService,
    builder: (context, _) {
      final records =
          widget.experienceService.matches
              .where(
                (match) =>
                    (_game == 'All games' || match.game == _game) &&
                    (_mode == 'All modes' || match.mode == _mode) &&
                    _matchesResult(match) &&
                    (_search.isEmpty ||
                        match.participants.any(
                          (player) =>
                              player.username.toLowerCase().contains(_search),
                        )),
              )
              .toList()
            ..sort(
              (first, second) => second.finishedAt.compareTo(first.finishedAt),
            );
      return Scaffold(
        appBar: AppBar(
          title: const Text('Match history'),
          actions: [
            IconButton(
              tooltip: 'Clear local history',
              onPressed: records.isEmpty ? null : _clearHistory,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Column(
                children: [
                  TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Search opponent',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged:
                        (value) => setState(
                          () => _search = value.trim().toLowerCase(),
                        ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _game,
                          decoration: const InputDecoration(labelText: 'Game'),
                          items:
                              const ['All games', 'Chess', 'Checkers', 'Ludo']
                                  .map(
                                    (value) => DropdownMenuItem(
                                      value: value,
                                      child: Text(value),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null) setState(() => _game = value);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _mode,
                          decoration: const InputDecoration(labelText: 'Mode'),
                          items:
                              const [
                                    'All modes',
                                    'same_phone',
                                    'lan',
                                    'solo',
                                    'tournament',
                                  ]
                                  .map(
                                    (value) => DropdownMenuItem(
                                      value: value,
                                      child: Text(_modeLabel(value)),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null) setState(() => _mode = value);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _result,
                    decoration: const InputDecoration(labelText: 'Result'),
                    items:
                        const ['All results', 'Wins', 'Losses', 'Draws']
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(value),
                              ),
                            )
                            .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _result = value);
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child:
                  records.isEmpty
                      ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(28),
                          child: Text(
                            'No matches match these filters yet.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                      : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                        itemCount: records.length,
                        itemBuilder:
                            (context, index) => _MatchTile(
                              record: records[index],
                              playerId: widget.playerId,
                            ),
                      ),
            ),
          ],
        ),
      );
    },
  );

  static String _modeLabel(String value) => switch (value) {
    'same_phone' => 'Same phone',
    'lan' => 'Nearby',
    'solo' => 'Solo',
    'tournament' => 'Tournament',
    _ => value,
  };
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({required this.record, required this.playerId});

  final MatchRecord record;
  final String playerId;

  @override
  Widget build(BuildContext context) {
    final isWinner = record.winnerId == playerId;
    final result =
        record.isDraw
            ? 'Draw'
            : isWinner
            ? 'Win'
            : 'Loss';
    final resultColor =
        record.isDraw
            ? const Color(0xFFFFD978)
            : isWinner
            ? const Color(0xFF65D68A)
            : const Color(0xFFFF7777);
    final names = record.participants
        .map((player) {
          if (player.id == playerId) return '${player.username} (you)';
          return player.isComputer
              ? '${player.username} (computer)'
              : player.username;
        })
        .join(' • ');
    final duration = record.durationSeconds;
    return Card(
      child: ListTile(
        onTap:
            () => showDialog<void>(
              context: context,
              builder:
                  (context) => AlertDialog(
                    title: Text('${record.game} match details'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Result: $result'),
                        Text(
                          'Mode: ${record.mode == 'same_phone' ? 'Same phone' : record.mode}',
                        ),
                        Text('Finished: ${record.finishedAt.toLocal()}'),
                        if (duration != null)
                          Text(
                            'Duration: ${duration ~/ 60}m ${duration % 60}s',
                          ),
                        if (record.tournamentName != null)
                          Text('Tournament: ${record.tournamentName}'),
                        const SizedBox(height: 8),
                        Text(names),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
            ),
        leading: CircleAvatar(
          backgroundColor: resultColor.withValues(alpha: .18),
          child: Icon(
            record.isDraw ? Icons.handshake_outlined : Icons.flag_rounded,
            color: resultColor,
          ),
        ),
        title: Text(
          '${record.game} • $result',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '$names\n${record.finishedAt.toLocal()}'
          '${duration == null ? '' : ' • ${duration ~/ 60}m ${duration % 60}s'}'
          '${record.tournamentName == null ? '' : '\n${record.tournamentName}'}',
        ),
        isThreeLine: true,
        trailing: Text(
          record.mode == 'same_phone'
              ? 'Same\nphone'
              : record.mode == 'tournament'
              ? 'Cup'
              : record.mode.toUpperCase(),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 10, color: Colors.white60),
        ),
      ),
    );
  }
}
