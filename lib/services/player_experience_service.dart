import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/player_experience.dart';

class PlayerExperienceService extends ChangeNotifier {
  static const _storageKey = 'player.experience.v1';
  static const _backupKey = 'player.experience.corruptBackup.v1';

  final List<MatchRecord> _matches = [];
  final List<TournamentRecord> _tournaments = [];
  final Map<String, String> _localPlayers = {};
  final Map<String, String> _friends = {};
  final List<FriendRequest> _incomingRequests = [];
  final Map<String, DateTime> _unlockedAchievements = {};
  GameHubSettings _settings = const GameHubSettings();
  SharedPreferences? _preferences;
  String? _loadWarning;
  bool _loaded = false;

  bool get isLoaded => _loaded;
  String? get loadWarning => _loadWarning;
  GameHubSettings get settings => _settings;
  List<MatchRecord> get matches => List.unmodifiable(_matches);
  List<TournamentRecord> get tournaments => List.unmodifiable(_tournaments);
  Map<String, String> get friends => Map.unmodifiable(_friends);
  List<FriendRequest> get incomingFriendRequests =>
      List.unmodifiable(_incomingRequests);

  Future<void> load() async {
    if (_loaded) return;
    _preferences = await SharedPreferences.getInstance();
    final encoded = _preferences!.getString(_storageKey);
    if (encoded != null) {
      try {
        _loadJson(jsonDecode(encoded));
      } on FormatException catch (error) {
        _loadWarning = 'Saved player data could not be read: ${error.message}';
      } on TypeError catch (error) {
        _loadWarning = 'Saved player data is malformed: $error';
      }
    }
    _loaded = true;
    final newUnlocks = _refreshAchievements();
    if (newUnlocks.isNotEmpty) await _persist();
  }

  void _loadJson(Object? decoded) {
    if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
      throw const FormatException('Unsupported player data version.');
    }
    final rawMatches = decoded['matches'];
    final rawTournaments = decoded['tournaments'];
    final rawPlayers = decoded['localPlayers'];
    final rawFriends = decoded['friends'];
    final rawRequests = decoded['incomingFriendRequests'];
    final rawSettings = decoded['settings'];
    final rawAchievements = decoded['unlockedAchievements'];
    if (rawMatches is! List ||
        rawMatches.any((item) => item is! Map<String, dynamic>) ||
        rawTournaments is! List ||
        rawTournaments.any((item) => item is! Map<String, dynamic>) ||
        rawPlayers is! Map<String, dynamic> ||
        rawPlayers.entries.any((entry) => entry.value is! String) ||
        rawFriends is! Map<String, dynamic> ||
        rawFriends.entries.any((entry) => entry.value is! String) ||
        rawRequests is! List ||
        rawRequests.any((item) => item is! Map<String, dynamic>) ||
        rawSettings is! Map<String, dynamic> ||
        rawAchievements is! Map<String, dynamic>) {
      throw const FormatException('Saved player data is malformed.');
    }
    final matches =
        rawMatches
            .cast<Map<String, dynamic>>()
            .map(MatchRecord.fromJson)
            .toList();
    final tournaments =
        rawTournaments
            .cast<Map<String, dynamic>>()
            .map(TournamentRecord.fromJson)
            .toList();
    if (matches.map((match) => match.id).toSet().length != matches.length ||
        tournaments.map((record) => record.id).toSet().length !=
            tournaments.length) {
      throw const FormatException('Saved player data contains duplicate IDs.');
    }
    final requests =
        rawRequests
            .cast<Map<String, dynamic>>()
            .map(FriendRequest.fromJson)
            .toList();
    final achievements = <String, DateTime>{};
    for (final entry in rawAchievements.entries) {
      if (entry.value is! String) {
        throw const FormatException('Saved achievement date is malformed.');
      }
      achievements[entry.key] = DateTime.parse(entry.value as String);
    }
    _matches
      ..clear()
      ..addAll(matches);
    _tournaments
      ..clear()
      ..addAll(tournaments);
    _localPlayers
      ..clear()
      ..addAll(rawPlayers.cast<String, String>());
    _friends
      ..clear()
      ..addAll(rawFriends.cast<String, String>());
    _incomingRequests
      ..clear()
      ..addAll(requests);
    _unlockedAchievements
      ..clear()
      ..addAll(achievements);
    _settings = GameHubSettings.fromJson(rawSettings);
  }

  Future<void> _persist() async {
    final preferences = _preferences;
    if (!_loaded || preferences == null) {
      throw StateError('Player data must be loaded before it is changed.');
    }
    if (_loadWarning != null) {
      final damaged = preferences.getString(_storageKey);
      if (damaged != null && preferences.getString(_backupKey) == null) {
        await preferences.setString(_backupKey, damaged);
      }
    }
    final encoded = jsonEncode({
      'version': 1,
      'matches': _matches.map((match) => match.toJson()).toList(),
      'tournaments':
          _tournaments.map((tournament) => tournament.toJson()).toList(),
      'localPlayers': _localPlayers,
      'friends': _friends,
      'incomingFriendRequests':
          _incomingRequests.map((request) => request.toJson()).toList(),
      'settings': _settings.toJson(),
      'unlockedAchievements': {
        for (final entry in _unlockedAchievements.entries)
          entry.key: entry.value.toIso8601String(),
      },
    });
    await preferences.setString(_storageKey, encoded);
    notifyListeners();
  }

  Future<String> ensureLocalPlayer(String username) async {
    _requireLoaded();
    final cleanName = _cleanName(username);
    if (cleanName.isEmpty) throw ArgumentError('A player name is required.');
    for (final entry in _localPlayers.entries) {
      if (entry.value.toLowerCase() == cleanName.toLowerCase()) {
        return entry.key;
      }
    }
    final id = 'LOCAL-${_randomId()}';
    _localPlayers[id] = cleanName;
    await _persist();
    return id;
  }

  Future<List<AchievementProgress>> recordMatch(MatchRecord match) async {
    _requireLoaded();
    if (_matches.any((record) => record.id == match.id)) return const [];
    if (match.id.trim().isEmpty ||
        !const {'Chess', 'Checkers', 'Ludo'}.contains(match.game) ||
        !const {
          'same_phone',
          'lan',
          'solo',
          'tournament',
        }.contains(match.mode) ||
        match.participants.length < 2 ||
        match.participants.map((player) => player.id).toSet().length !=
            match.participants.length ||
        (match.winnerId != null &&
            !match.participants.any((player) => player.id == match.winnerId))) {
      throw ArgumentError('The completed match result is inconsistent.');
    }
    if (match.mode == 'tournament' &&
        (match.tournamentId == null || match.tournamentName == null)) {
      throw ArgumentError('Tournament matches need a tournament identity.');
    }
    _matches.insert(0, match);
    if (_matches.length > 5000) _matches.removeLast();
    final unlocked = _refreshAchievements();
    await _persist();
    return unlocked;
  }

  Future<List<AchievementProgress>> recordTournamentCompletion(
    TournamentRecord tournament,
  ) async {
    _requireLoaded();
    if (_tournaments.any((record) => record.id == tournament.id)) {
      return const [];
    }
    if (tournament.participants.isEmpty ||
        tournament.participants
                .map((participant) => participant.id)
                .toSet()
                .length !=
            tournament.participants.length ||
        tournament.championIds.any(
          (id) =>
              !tournament.participants.any(
                (participant) => participant.id == id,
              ),
        )) {
      throw ArgumentError('The completed tournament roster is inconsistent.');
    }
    _tournaments.insert(0, tournament);
    final unlocked = _refreshAchievements();
    await _persist();
    return unlocked;
  }

  PlayerStats statsFor(String playerId, {String? game}) {
    var games = 0;
    var wins = 0;
    var losses = 0;
    var draws = 0;
    for (final match in _matches) {
      if (game != null && match.game != game) continue;
      final participant = _participant(match, playerId);
      if (participant == null || participant.isComputer) continue;
      games++;
      if (match.winnerId == null) {
        draws++;
      } else if (match.winnerId == playerId) {
        wins++;
      } else {
        losses++;
      }
    }
    final tournamentIds = <String>{};
    for (final match in _matches) {
      if (match.mode == 'tournament' &&
          match.tournamentId != null &&
          _participant(match, playerId) != null) {
        tournamentIds.add(match.tournamentId!);
      }
    }
    var tournamentVictories = 0;
    for (final tournament in _tournaments) {
      if (tournament.participants.any(
        (participant) => participant.id == playerId,
      )) {
        tournamentIds.add(tournament.id);
      }
      if (tournament.championIds.contains(playerId)) tournamentVictories++;
    }
    return PlayerStats(
      gamesPlayed: games,
      wins: wins,
      losses: losses,
      draws: draws,
      tournamentsPlayed: tournamentIds.length,
      tournamentVictories: tournamentVictories,
    );
  }

  List<LeaderboardEntry> leaderboard({
    String? game,
    String? includePlayerId,
    bool tournamentsOnly = false,
  }) {
    final playerIds = <String>{..._localPlayers.keys};
    if (includePlayerId != null) playerIds.add(includePlayerId);
    if (tournamentsOnly) {
      for (final tournament in _tournaments) {
        playerIds.addAll(
          tournament.participants.map((participant) => participant.id),
        );
      }
    } else {
      for (final match in _matches) {
        if (game == null || match.game == game) {
          playerIds.addAll(
            match.participants
                .where((participant) => !participant.isComputer)
                .map((participant) => participant.id),
          );
        }
      }
    }
    final entries =
        playerIds
            .map((id) {
              final username = _playerName(id);
              return LeaderboardEntry(
                playerId: id,
                username: username,
                stats: statsFor(id, game: tournamentsOnly ? null : game),
              );
            })
            .where((entry) {
              if (tournamentsOnly) {
                return entry.stats.tournamentsPlayed > 0;
              }
              return entry.stats.gamesPlayed > 0 ||
                  entry.playerId == includePlayerId;
            })
            .toList();
    entries.sort((first, second) {
      if (tournamentsOnly) {
        final wins = second.stats.tournamentVictories.compareTo(
          first.stats.tournamentVictories,
        );
        if (wins != 0) return wins;
        final tournaments = second.stats.tournamentsPlayed.compareTo(
          first.stats.tournamentsPlayed,
        );
        if (tournaments != 0) return tournaments;
      } else {
        final percentage = second.stats.winPercentage.compareTo(
          first.stats.winPercentage,
        );
        if (percentage != 0) return percentage;
        final wins = second.stats.wins.compareTo(first.stats.wins);
        if (wins != 0) return wins;
        final games = second.stats.gamesPlayed.compareTo(
          first.stats.gamesPlayed,
        );
        if (games != 0) return games;
      }
      return first.username.toLowerCase().compareTo(
        second.username.toLowerCase(),
      );
    });
    return List.unmodifiable(entries);
  }

  List<AchievementProgress> achievementsFor(String playerId) {
    final total = statsFor(playerId);
    final chess = statsFor(playerId, game: 'Chess');
    final checkers = statsFor(playerId, game: 'Checkers');
    final ludo = statsFor(playerId, game: 'Ludo');
    final tournamentWins = total.tournamentVictories;
    final tournamentCount = total.tournamentsPlayed;
    final winningStreak = _winningStreak(playerId);
    final definitions =
        <({String id, String title, String detail, int current, int target})>[
          (
            id: 'first-game',
            title: 'First Game',
            detail: 'Complete your first match.',
            current: total.gamesPlayed,
            target: 1,
          ),
          (
            id: 'games-10',
            title: '10 Games Played',
            detail: 'Complete 10 matches.',
            current: total.gamesPlayed,
            target: 10,
          ),
          (
            id: 'games-50',
            title: '50 Games Played',
            detail: 'Complete 50 matches.',
            current: total.gamesPlayed,
            target: 50,
          ),
          (
            id: 'games-100',
            title: '100 Games Played',
            detail: 'Complete 100 matches.',
            current: total.gamesPlayed,
            target: 100,
          ),
          (
            id: 'first-victory',
            title: 'First Victory',
            detail: 'Win your first match.',
            current: total.wins,
            target: 1,
          ),
          (
            id: 'victories-10',
            title: '10 Victories',
            detail: 'Win 10 matches.',
            current: total.wins,
            target: 10,
          ),
          (
            id: 'winning-streak-3',
            title: 'Winning Streak',
            detail: 'Win three matches consecutively.',
            current: winningStreak,
            target: 3,
          ),
          (
            id: 'chess-first-win',
            title: 'First Chess Victory',
            detail: 'Win a Chess match.',
            current: chess.wins,
            target: 1,
          ),
          (
            id: 'chess-master',
            title: 'Chess Master',
            detail: 'Win 50 Chess matches.',
            current: chess.wins,
            target: 50,
          ),
          (
            id: 'chess-tournament',
            title: 'Chess Tournament Champion',
            detail: 'Win a Chess tournament.',
            current: _tournamentWinsForGame(playerId, 'Chess'),
            target: 1,
          ),
          (
            id: 'checkers-first-win',
            title: 'First Checkers Victory',
            detail: 'Win a Checkers match.',
            current: checkers.wins,
            target: 1,
          ),
          (
            id: 'checkers-champion',
            title: 'Checkers Champion',
            detail: 'Win 10 Checkers matches.',
            current: checkers.wins,
            target: 10,
          ),
          (
            id: 'checkers-tournament',
            title: 'Checkers Tournament Champion',
            detail: 'Win a Checkers tournament.',
            current: _tournamentWinsForGame(playerId, 'Checkers'),
            target: 1,
          ),
          (
            id: 'ludo-first-win',
            title: 'First Ludo Victory',
            detail: 'Win a Ludo match.',
            current: ludo.wins,
            target: 1,
          ),
          (
            id: 'ludo-champion',
            title: 'Ludo Champion',
            detail: 'Win 10 Ludo matches.',
            current: ludo.wins,
            target: 10,
          ),
          (
            id: 'ludo-tournament',
            title: 'Ludo Tournament Champion',
            detail: 'Win a Ludo tournament.',
            current: _tournamentWinsForGame(playerId, 'Ludo'),
            target: 1,
          ),
          (
            id: 'first-tournament',
            title: 'First Tournament',
            detail: 'Complete a tournament.',
            current: tournamentCount,
            target: 1,
          ),
          (
            id: 'first-tournament-win',
            title: 'First Tournament Victory',
            detail: 'Win a tournament.',
            current: tournamentWins,
            target: 1,
          ),
          (
            id: 'tournaments-5',
            title: 'Five Tournaments Completed',
            detail: 'Complete five tournaments.',
            current: tournamentCount,
            target: 5,
          ),
        ];
    return definitions
        .map(
          (definition) => AchievementProgress(
            id: definition.id,
            title: definition.title,
            description: definition.detail,
            progress: definition.current.clamp(0, definition.target),
            target: definition.target,
            unlockedAt: _unlockedAchievements['$playerId:${definition.id}'],
          ),
        )
        .toList(growable: false);
  }

  Future<void> updateSettings(GameHubSettings settings) async {
    _requireLoaded();
    _settings = settings;
    await _persist();
  }

  Future<void> addFriend(String playerId, {String username = 'Friend'}) async {
    _requireLoaded();
    if (!RegExp(r'^GH-[A-F0-9]{16}$').hasMatch(playerId)) {
      throw ArgumentError('Enter a valid GameHub player ID.');
    }
    if (_friends.containsKey(playerId)) {
      throw StateError('This player is already in your friends list.');
    }
    _friends[playerId] =
        _cleanName(username).isEmpty ? 'Friend' : _cleanName(username);
    await _persist();
  }

  Future<void> removeFriend(String playerId) async {
    _requireLoaded();
    _friends.remove(playerId);
    await _persist();
  }

  Future<bool> receiveFriendRequest(FriendRequest request) async {
    _requireLoaded();
    if (request.playerId.isEmpty ||
        _friends.containsKey(request.playerId) ||
        _incomingRequests.any(
          (existing) =>
              existing.id == request.id ||
              existing.playerId == request.playerId,
        )) {
      return false;
    }
    _incomingRequests.add(request);
    await _persist();
    return true;
  }

  Future<void> acceptFriendRequest(String requestId) async {
    _requireLoaded();
    final index = _incomingRequests.indexWhere(
      (request) => request.id == requestId,
    );
    if (index < 0) throw StateError('Friend request is no longer available.');
    final request = _incomingRequests.removeAt(index);
    _friends[request.playerId] = request.username;
    await _persist();
  }

  Future<void> rejectFriendRequest(String requestId) async {
    _requireLoaded();
    _incomingRequests.removeWhere((request) => request.id == requestId);
    await _persist();
  }

  Future<void> clearMatchHistory() async {
    _requireLoaded();
    _matches.clear();
    _refreshAchievements();
    await _persist();
  }

  Future<void> resetStatistics() async {
    _requireLoaded();
    _matches.clear();
    _tournaments.clear();
    _unlockedAchievements.clear();
    await _persist();
  }

  ExperienceParticipant? _participant(MatchRecord match, String id) {
    for (final participant in match.participants) {
      if (participant.id == id) return participant;
    }
    return null;
  }

  String _playerName(String id) {
    final local = _localPlayers[id];
    if (local != null) return local;
    for (final match in _matches) {
      for (final participant in match.participants) {
        if (participant.id == id) return participant.username;
      }
    }
    for (final tournament in _tournaments) {
      for (final participant in tournament.participants) {
        if (participant.id == id) return participant.username;
      }
    }
    return id;
  }

  int _tournamentWinsForGame(String playerId, String game) {
    return _tournaments
        .where(
          (tournament) =>
              tournament.game == game &&
              tournament.championIds.contains(playerId),
        )
        .length;
  }

  int _winningStreak(String playerId) {
    var streak = 0;
    final relevant =
        _matches
            .where(
              (match) =>
                  _participant(match, playerId) != null &&
                  !_participant(match, playerId)!.isComputer,
            )
            .toList()
          ..sort(
            (first, second) => second.finishedAt.compareTo(first.finishedAt),
          );
    for (final match in relevant) {
      if (match.winnerId == playerId) {
        streak++;
      } else {
        break;
      }
    }
    return streak;
  }

  List<AchievementProgress> _refreshAchievements() {
    final ids = <String>{
      for (final match in _matches)
        ...match.participants
            .where((participant) => !participant.isComputer)
            .map((participant) => participant.id),
      for (final tournament in _tournaments)
        ...tournament.participants.map((participant) => participant.id),
    };
    final unlockedNow = <AchievementProgress>[];
    for (final id in ids) {
      for (final achievement in achievementsFor(id)) {
        final key = '$id:${achievement.id}';
        if (achievement.progress >= achievement.target &&
            !_unlockedAchievements.containsKey(key)) {
          final unlocked = DateTime.now();
          _unlockedAchievements[key] = unlocked;
          unlockedNow.add(
            AchievementProgress(
              id: achievement.id,
              title: achievement.title,
              description: achievement.description,
              progress: achievement.target,
              target: achievement.target,
              unlockedAt: unlocked,
            ),
          );
        }
      }
    }
    return unlockedNow;
  }

  void _requireLoaded() {
    if (!_loaded) throw StateError('Player data has not been loaded.');
  }

  String _cleanName(String username) =>
      username.trim().replaceAll(RegExp(r'\s+'), ' ');

  String _randomId() {
    final random = Random.secure();
    return List.generate(
      20,
      (_) => random.nextInt(16).toRadixString(16),
    ).join().toUpperCase();
  }
}
