import 'package:flutter_test/flutter_test.dart';
import 'package:gamehub_by_komic/models/player_experience.dart';
import 'package:gamehub_by_komic/services/player_experience_service.dart';
import 'package:gamehub_by_komic/services/profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'records completed matches once and derives local player stats',
    () async {
      final service = PlayerExperienceService();
      await service.load();
      final match = _match('match-1');

      await service.recordMatch(match);
      await service.recordMatch(match);

      expect(service.matches, hasLength(1));
      expect(service.statsFor('GH-AAAAAAAAAAAAAAAA').wins, 1);
      expect(service.statsFor('GH-BBBBBBBBBBBBBBBB').losses, 1);
      expect(service.leaderboard(game: 'Chess').first.username, 'Alice');
    },
  );

  test(
    'draws and computer opponents do not inflate human win counts',
    () async {
      final service = PlayerExperienceService();
      await service.load();
      await service.recordMatch(_match('draw-1', winnerId: null));
      await service.recordMatch(
        MatchRecord(
          id: 'solo-1',
          game: 'Chess',
          mode: 'solo',
          participants: const [
            ExperienceParticipant(id: 'GH-AAAAAAAAAAAAAAAA', username: 'Alice'),
            ExperienceParticipant(
              id: 'computer:chess',
              username: 'Computer',
              isComputer: true,
            ),
          ],
          finishedAt: DateTime.utc(2025),
          result: 'Computer won!',
          winnerId: 'computer:chess',
        ),
      );

      final stats = service.statsFor('GH-AAAAAAAAAAAAAAAA');
      expect(stats.gamesPlayed, 2);
      expect(stats.draws, 1);
      expect(stats.losses, 1);
      expect(
        service.leaderboard().any((entry) => entry.username == 'Computer'),
        isFalse,
      );
    },
  );

  test(
    'unlocks game achievements only for the player who earned them',
    () async {
      final service = PlayerExperienceService();
      await service.load();
      final unlocked = await service.recordMatch(_match('win-1'));

      expect(unlocked.map((item) => item.id), contains('first-victory'));
      expect(
        service
            .achievementsFor('GH-AAAAAAAAAAAAAAAA')
            .singleWhere((item) => item.id == 'first-victory')
            .unlocked,
        isTrue,
      );
      expect(
        service
            .achievementsFor('GH-BBBBBBBBBBBBBBBB')
            .singleWhere((item) => item.id == 'first-victory')
            .unlocked,
        isFalse,
      );
    },
  );

  test(
    'persists settings and friend requests across service instances',
    () async {
      final service = PlayerExperienceService();
      await service.load();
      await service.updateSettings(
        service.settings.copyWith(themeMode: 'light', animations: false),
      );
      await service.receiveFriendRequest(
        FriendRequest(
          id: 'request-1',
          playerId: 'GH-BBBBBBBBBBBBBBBB',
          username: 'Bob',
          receivedAt: DateTime.utc(2025),
        ),
      );
      await service.acceptFriendRequest('request-1');

      final restored = PlayerExperienceService();
      await restored.load();
      expect(restored.settings.themeMode, 'light');
      expect(restored.settings.animations, isFalse);
      expect(restored.friends['GH-BBBBBBBBBBBBBBBB'], 'Bob');
      expect(restored.incomingFriendRequests, isEmpty);
    },
  );

  test(
    'duplicate friend requests are rejected and removal is persisted',
    () async {
      final service = PlayerExperienceService();
      await service.load();
      final request = FriendRequest(
        id: 'request-1',
        playerId: 'GH-BBBBBBBBBBBBBBBB',
        username: 'Bob',
        receivedAt: DateTime.utc(2025),
      );
      expect(await service.receiveFriendRequest(request), isTrue);
      expect(await service.receiveFriendRequest(request), isFalse);
      await service.acceptFriendRequest('request-1');
      await service.removeFriend('GH-BBBBBBBBBBBBBBBB');
      expect(service.friends, isEmpty);
    },
  );

  test(
    'tournament records contribute participation and champion counts',
    () async {
      final service = PlayerExperienceService();
      await service.load();
      await service.recordTournamentCompletion(
        TournamentRecord(
          id: 'tournament-1',
          name: 'Local Cup',
          game: 'Checkers',
          completedAt: DateTime.utc(2025),
          participants: const [
            ExperienceParticipant(id: 'GH-AAAAAAAAAAAAAAAA', username: 'Alice'),
            ExperienceParticipant(id: 'GH-BBBBBBBBBBBBBBBB', username: 'Bob'),
          ],
          championIds: const ['GH-AAAAAAAAAAAAAAAA'],
        ),
      );

      final stats = service.statsFor('GH-AAAAAAAAAAAAAAAA');
      expect(stats.tournamentsPlayed, 1);
      expect(stats.tournamentVictories, 1);
      expect(
        service.leaderboard(tournamentsOnly: true).first.username,
        'Alice',
      );
    },
  );

  test(
    'corrupt persisted data is surfaced and preserved before repair',
    () async {
      SharedPreferences.setMockInitialValues({
        'player.experience.v1': '{invalid',
      });
      final service = PlayerExperienceService();
      await service.load();

      expect(service.loadWarning, contains('could not be read'));
      await service.updateSettings(service.settings.copyWith(vibration: false));
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString('player.experience.corruptBackup.v1'),
        '{invalid',
      );
    },
  );

  test('player ID and creation date survive profile reloads', () async {
    final first = ProfileService();
    await first.load();
    final firstId = first.profile.id;
    final firstCreatedAt = first.profile.createdAt;

    final restored = ProfileService();
    await restored.load();

    expect(firstId, matches(RegExp(r'^GH-[A-F0-9]{16}$')));
    expect(restored.profile.id, firstId);
    expect(restored.profile.createdAt, firstCreatedAt);
    await restored.save(username: '  Test   Player  ');
    expect(restored.profile.username, 'Test Player');
    expect(restored.profile.id, firstId);
  });
}

MatchRecord _match(String id, {String? winnerId = 'GH-AAAAAAAAAAAAAAAA'}) =>
    MatchRecord(
      id: id,
      game: 'Chess',
      mode: 'same_phone',
      participants: const [
        ExperienceParticipant(id: 'GH-AAAAAAAAAAAAAAAA', username: 'Alice'),
        ExperienceParticipant(id: 'GH-BBBBBBBBBBBBBBBB', username: 'Bob'),
      ],
      finishedAt: DateTime.utc(2025),
      result: winnerId == null ? 'Draw' : 'Alice',
      winnerId: winnerId,
    );
