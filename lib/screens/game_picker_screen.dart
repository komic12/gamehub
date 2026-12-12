import 'dart:async';

import 'package:flutter/material.dart';

import '../engines/checkers_engine.dart';
import '../engines/chess_engine.dart';
import '../engines/ludo_engine.dart';
import '../services/player_experience_service.dart';
import 'game_board_screen.dart';
import 'room_screen.dart';

class GamePickerScreen extends StatelessWidget {
  const GamePickerScreen({
    super.key,
    required this.isHost,
    required this.username,
    this.isLocal = false,
    this.profileId,
    this.experienceService,
  });

  final bool isHost;
  final String username;
  final bool isLocal;
  final String? profileId;
  final PlayerExperienceService? experienceService;

  Future<void> _startLocalGame(BuildContext context, String game) async {
    final service = experienceService;
    final controllers = List.generate(
      4,
      (index) => TextEditingController(
        text: index == 0 ? username : 'Player ${index + 1}',
      ),
    );
    var playerCount = 2;
    String? error;
    final setup = await showDialog<int>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: Text('Same-phone $game'),
                  content: SizedBox(
                    width: 420,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (game == 'Ludo')
                          DropdownButtonFormField<int>(
                            initialValue: playerCount,
                            decoration: const InputDecoration(
                              labelText: 'Players',
                            ),
                            items:
                                const [2, 3, 4]
                                    .map(
                                      (value) => DropdownMenuItem(
                                        value: value,
                                        child: Text('$value players'),
                                      ),
                                    )
                                    .toList(),
                            onChanged: (value) {
                              if (value != null) {
                                setDialogState(() => playerCount = value);
                              }
                            },
                          ),
                        for (var index = 0; index < playerCount; index++)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: TextField(
                              controller: controllers[index],
                              maxLength: 18,
                              decoration: InputDecoration(
                                labelText: 'Player ${index + 1} name',
                                counterText: '',
                              ),
                            ),
                          ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              error!,
                              style: const TextStyle(
                                color: Colors.orangeAccent,
                              ),
                            ),
                          ),
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'Pass the device between real players. Each name is recorded locally.',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final names =
                            controllers
                                .take(playerCount)
                                .map((controller) => controller.text.trim())
                                .toList();
                        if (names.any(
                          (name) => name.isEmpty || name.length > 18,
                        )) {
                          setDialogState(
                            () => error = 'Enter a name for every player.',
                          );
                          return;
                        }
                        if (names
                                .map((name) => name.toLowerCase())
                                .toSet()
                                .length !=
                            names.length) {
                          setDialogState(
                            () =>
                                error =
                                    'Each player must use a different name.',
                          );
                          return;
                        }
                        Navigator.pop(context, playerCount);
                      },
                      child: const Text('Start'),
                    ),
                  ],
                ),
          ),
    );
    final names =
        setup == null
            ? <String>[]
            : controllers
                .take(setup)
                .map((controller) => controller.text.trim())
                .toList();
    for (final controller in controllers) {
      controller.dispose();
    }
    if (setup == null || !context.mounted) return;

    final identities = <String>[];
    try {
      for (var index = 0; index < names.length; index++) {
        identities.add(
          index == 0 && profileId != null
              ? profileId!
              : service == null
              ? 'LOCAL-${names[index].toUpperCase()}'
              : await service.ensureLocalPlayer(names[index]),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not prepare local players: $error')),
        );
      }
      return;
    }
    final playerNames = {
      for (var index = 0; index < identities.length; index++)
        identities[index]: names[index],
    };
    final owners = {
      for (var index = 0; index < identities.length; index++)
        index: identities[index],
    };
    final engine = switch (game) {
      'Chess' => ChessEngine().toJson(),
      'Checkers' => CheckersEngine().toJson(),
      'Ludo' => LudoEngine(playerCount: setup, sideOwners: owners).toJson(),
      _ => throw StateError('Unsupported local game.'),
    };
    final initialState = <String, dynamic>{
      'game': game,
      'engine': engine,
      'sideOwners': {
        for (final entry in owners.entries) '${entry.key}': entry.value,
      },
    };
    if (!context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder:
            (_) => GameBoardScreen.localMatch(
              gameName: game,
              initialState: initialState,
              playerNames: playerNames,
              playerProfileIds: {
                for (final identity in identities) identity: identity,
              },
              experienceService: service,
              currentProfileId: profileId,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final games = [
      ('Chess', '♟', 'Two players • Strategy'),
      ('Checkers', '⚫', 'Two players • Draughts'),
      ('Ludo', '🎲', 'Two to four players • Dice'),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isLocal
              ? 'Same-phone game'
              : isHost
              ? 'Create a game'
              : 'Join a game',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            isLocal
                ? 'Choose a game and pass the phone between players.'
                : isHost
                ? 'Choose what you want to host, $username.'
                : 'Choose the game room you want to find.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          for (final game in games)
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(18),
                leading: Text(game.$2, style: const TextStyle(fontSize: 34)),
                title: Text(
                  game.$1,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                subtitle: Text(game.$3),
                trailing: const Icon(Icons.arrow_forward),
                onTap:
                    isLocal
                        ? () => unawaited(_startLocalGame(context, game.$1))
                        : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (_) => RoomScreen(
                                  gameName: game.$1,
                                  username: username,
                                  isHost: isHost,
                                  profileId: profileId,
                                  experienceService: experienceService,
                                ),
                          ),
                        ),
              ),
            ),
        ],
      ),
    );
  }
}
