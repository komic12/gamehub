import 'package:flutter_test/flutter_test.dart';
import 'package:gamehub_by_komic/services/tournament_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'single elimination advances completed winners and declares champion',
    () {
      final tournament = TournamentService(
        name: 'Finals',
        game: 'Chess',
        players: ['A', 'B'],
      );
      expect(tournament.started, isFalse);
      expect(tournament.addParticipant(' a '), isFalse);
      expect(tournament.addParticipant('C'), isTrue);
      tournament.start();

      expect(tournament.rounds.first, hasLength(2));
      expect(tournament.rounds.first.last.winner, 'C');
      final firstMatch = tournament.rounds.first.first;
      expect(tournament.recordWinner(firstMatch.id, 'B'), isTrue);
      expect(tournament.rounds, hasLength(2));

      final finalMatch = tournament.rounds.last.single;
      expect(finalMatch.playerA, 'B');
      expect(finalMatch.playerB, 'C');
      expect(tournament.recordWinner(finalMatch.id, 'C'), isTrue);
      expect(tournament.champion, 'C');
      expect(tournament.isComplete, isTrue);
      expect(tournament.addParticipant('E'), isFalse);
    },
  );

  test('round robin schedules each pair and tracks points and draws', () {
    final tournament = TournamentService(
      name: 'League',
      game: 'Checkers',
      format: TournamentService.roundRobin,
      players: ['A', 'B', 'C'],
    );
    tournament.start();

    expect(tournament.rounds, hasLength(3));
    expect(tournament.rounds.expand((round) => round), hasLength(3));
    final matches = tournament.rounds.expand((round) => round).toList();
    expect(
      matches
          .map((match) => ([match.playerA, match.playerB]..sort()).join(':'))
          .toSet(),
      hasLength(3),
    );

    expect(tournament.recordWinner(matches[0].id, matches[0].playerA), isTrue);
    expect(tournament.recordDraw(matches[1].id), isTrue);
    expect(tournament.recordWinner(matches[2].id, matches[2].playerA), isTrue);
    expect(tournament.isComplete, isTrue);
    expect(tournament.standings.first.points, 4);
    expect(tournament.champion, isNotNull);
  });

  test(
    'participant limits, host identity, removal, and closure are enforced',
    () {
      final tournament = TournamentService(
        name: 'LAN Open',
        game: 'Chess',
        players: ['Host'],
        host: 'Host',
        maxParticipants: 2,
        lanHosted: true,
      );

      expect(tournament.addParticipant('Guest'), isTrue);
      expect(tournament.isFull, isTrue);
      expect(tournament.canJoin, isFalse);
      expect(tournament.addParticipant('Third'), isFalse);
      expect(tournament.removeParticipant('Host'), isFalse);
      expect(tournament.removeParticipant('Guest'), isTrue);
      expect(tournament.canJoin, isTrue);

      tournament.close();
      expect(tournament.closed, isTrue);
      expect(tournament.canJoin, isFalse);
      expect(tournament.addParticipant('Guest'), isFalse);
      expect(() => tournament.start(), throwsStateError);
    },
  );

  test('persists and restores an active bracket', () async {
    SharedPreferences.setMockInitialValues({});
    final tournament = TournamentService(
      id: 'saved-tournament',
      name: 'Saved',
      game: 'Ludo',
      players: ['Host', 'Guest'],
      host: 'Host',
      maxParticipants: 8,
      lanHosted: true,
    );
    tournament.start();
    final match = tournament.rounds.single.single;
    tournament.recordWinner(match.id, 'Guest');
    await TournamentService.saveAll([tournament]);

    final restored = (await TournamentService.loadSaved()).single;
    expect(restored.id, 'saved-tournament');
    expect(restored.game, 'Ludo');
    expect(restored.host, 'Host');
    expect(restored.maxParticipants, 8);
    expect(restored.lanHosted, isTrue);
    expect(restored.champion, 'Guest');
    expect(restored.rounds.single.single.winner, 'Guest');
  });
}
