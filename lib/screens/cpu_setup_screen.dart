import 'package:flutter/material.dart';

import '../services/player_experience_service.dart';
import 'game_board_screen.dart';

class CpuSetupScreen extends StatefulWidget {
  const CpuSetupScreen({
    super.key,
    this.username = 'Player',
    this.profileId,
    this.experienceService,
  });

  final String username;
  final String? profileId;
  final PlayerExperienceService? experienceService;

  @override
  State<CpuSetupScreen> createState() => _CpuSetupScreenState();
}

class _CpuSetupScreenState extends State<CpuSetupScreen> {
  String _game = 'Chess';
  String _difficulty = 'Medium';

  String get _difficultyDescription {
    if (_game == 'Checkers') {
      return switch (_difficulty) {
        'Easy' => 'Prefers captures and promotion, with simpler choices.',
        'Medium' => 'Looks ahead for captures, promotion and safer positions.',
        _ => 'Searches deeper and prioritizes capture chains and tactics.',
      };
    }
    return switch (_difficulty) {
      'Easy' => 'A relaxed opponent that looks for straightforward captures.',
      'Medium' =>
        'Looks ahead through legal replies and weighs positional play.',
      _ => 'Searches deeper with tactical move ordering and pruning.',
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Solo Play')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF38204E), Color(0xFF17131D)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0x55FFC83D)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.grid_3x3_rounded,
                size: 40,
                color: Color(0xFFFFD978),
              ),
              const SizedBox(height: 12),
              Text(
                '$_game • Solo Play',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _game == 'Chess'
                    ? '${widget.username} plays White against the computer as Black. '
                        'Play offline on this device.'
                    : '${widget.username} plays Red against the computer as Black. '
                        'Play offline on this device.',
                style: const TextStyle(color: Color(0xFFE2D7E9)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const Text(
          'CHOOSE A GAME',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1,
            color: Colors.white70,
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Chess', label: Text('Chess')),
            ButtonSegment(value: 'Checkers', label: Text('Checkers')),
          ],
          selected: {_game},
          onSelectionChanged: (selection) {
            setState(() => _game = selection.first);
          },
        ),
        const SizedBox(height: 20),
        const Text(
          'CHOOSE DIFFICULTY',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1,
            color: Colors.white70,
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Easy', label: Text('Easy')),
            ButtonSegment(value: 'Medium', label: Text('Medium')),
            ButtonSegment(value: 'Hard', label: Text('Hard')),
          ],
          selected: {_difficulty},
          onSelectionChanged: (selection) {
            setState(() => _difficulty = selection.first);
          },
        ),
        const SizedBox(height: 12),
        Card(
          color: const Color(0xFF211A2B),
          child: ListTile(
            leading: const Icon(
              Icons.psychology_alt_outlined,
              color: Color(0xFFFFD978),
            ),
            title: Text('$_difficulty difficulty'),
            subtitle: Text(_difficultyDescription),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: ValueKey('start-${_game.toLowerCase()}-solo'),
          onPressed:
              () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder:
                      (_) => GameBoardScreen.solo(
                        gameName: _game,
                        username: widget.username,
                        soloDifficulty: _difficulty,
                        currentProfileId: widget.profileId,
                        experienceService: widget.experienceService,
                      ),
                ),
              ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Start Solo Play'),
        ),
      ],
    ),
  );
}
