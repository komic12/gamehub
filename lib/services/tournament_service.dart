import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class TournamentMatch {
  TournamentMatch({
    required this.id,
    required this.round,
    required this.playerA,
    required this.playerB,
    this.winner,
  });

  final String id;
  final int round;
  final String playerA;
  final String playerB;
  String? winner;

  bool get isBye => playerB.isEmpty;
  bool get complete => winner != null;

  Map<String, Object?> toJson() => {
    'id': id,
    'round': round,
    'playerA': playerA,
    'playerB': playerB,
    'winner': winner,
  };

  factory TournamentMatch.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final round = json['round'];
    final playerA = json['playerA'];
    final playerB = json['playerB'];
    final winner = json['winner'];
    if (id is! String ||
        round is! int ||
        round < 1 ||
        playerA is! String ||
        playerB is! String ||
        (winner != null && winner is! String)) {
      throw const FormatException('Invalid tournament match.');
    }
    if (winner != null &&
        winner != 'Draw' &&
        winner != playerA &&
        winner != playerB) {
      throw const FormatException('Tournament winner is not in the match.');
    }
    return TournamentMatch(
      id: id,
      round: round,
      playerA: playerA,
      playerB: playerB,
      winner: winner as String?,
    );
  }
}

class TournamentStanding {
  const TournamentStanding({
    required this.player,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.points,
  });

  final String player;
  final int wins;
  final int draws;
  final int losses;
  final int points;
}

class TournamentService {
  TournamentService({
    required this.name,
    required this.game,
    required List<String> players,
    this.format = singleElimination,
    String? host,
    this.maxParticipants = 32,
    this.lanHosted = false,
    this.closed = false,
    String? id,
    String? hostProfileId,
    Map<String, String> participantProfileIds = const {},
    bool startImmediately = false,
  }) : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
       host = _cleanName(host ?? (players.isEmpty ? 'Host' : players.first)),
       participants = [],
       participantProfileIds = Map.of(participantProfileIds) {
    if (name.trim().isEmpty || game.trim().isEmpty) {
      throw ArgumentError('Tournament name and game are required.');
    }
    if (maxParticipants < 2 || maxParticipants > 32) {
      throw ArgumentError.value(
        maxParticipants,
        'maxParticipants',
        'Must be between 2 and 32.',
      );
    }
    if (format != singleElimination && format != roundRobin) {
      throw ArgumentError.value(
        format,
        'format',
        'Unsupported tournament format.',
      );
    }
    for (final player in players) {
      if (!addParticipant(
        player,
        profileId:
            player.toLowerCase() == this.host.toLowerCase()
                ? hostProfileId
                : participantProfileIds[player],
      )) {
        throw ArgumentError(
          'Tournament participants must have unique names and fit the limit.',
        );
      }
    }
    if (participants.isNotEmpty &&
        !participants.any(
          (participant) => participant.toLowerCase() == this.host.toLowerCase(),
        )) {
      throw ArgumentError('The tournament host must be a participant.');
    }
    if (startImmediately) start();
  }

  static const singleElimination = 'single_elimination';
  static const roundRobin = 'round_robin';
  static const _storageKey = 'tournaments.records.v1';

  final String id;
  final String name;
  final String game;
  final String format;
  final String host;
  final int maxParticipants;
  final bool lanHosted;
  bool closed;
  final List<String> participants;
  final Map<String, String> participantProfileIds;
  final List<List<TournamentMatch>> rounds = [];
  bool started = false;

  bool get canJoin =>
      !started && !closed && participants.length < maxParticipants;
  bool get isFull => participants.length >= maxParticipants;

  void close() {
    closed = true;
  }

  bool get isComplete {
    if (!started || rounds.isEmpty) return false;
    if (format == singleElimination) {
      return rounds.last.length == 1 && rounds.last.single.complete;
    }
    return rounds.expand((round) => round).every((match) => match.complete);
  }

  String? get champion {
    if (!isComplete) return null;
    if (format == singleElimination) return rounds.last.single.winner;
    return champions.join(', ');
  }

  List<String> get champions {
    if (!isComplete) return const [];
    if (format == singleElimination) {
      final winner = rounds.last.single.winner;
      return winner == null ? const [] : [winner];
    }
    final table = standings;
    if (table.isEmpty) return const [];
    final bestPoints = table.first.points;
    final bestWins = table.first.wins;
    return table
        .where(
          (standing) =>
              standing.points == bestPoints && standing.wins == bestWins,
        )
        .map((standing) => standing.player)
        .toList();
  }

  String? profileIdFor(String username) {
    for (final entry in participantProfileIds.entries) {
      if (entry.key.toLowerCase() == username.toLowerCase()) {
        return entry.value;
      }
    }
    return null;
  }

  bool addParticipant(String username, {String? profileId}) {
    final cleanName = username.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (!canJoin ||
        cleanName.isEmpty ||
        cleanName.toLowerCase() == 'draw' ||
        participants.any(
          (participant) => participant.toLowerCase() == cleanName.toLowerCase(),
        )) {
      return false;
    }
    participants.add(cleanName);
    if (profileId != null && profileId.isNotEmpty) {
      participantProfileIds[cleanName] = profileId;
    }
    return true;
  }

  bool removeParticipant(String username) {
    if (started) return false;
    final cleanName = _cleanName(username);
    if (cleanName.toLowerCase() == host.toLowerCase()) return false;
    final index = participants.indexWhere(
      (participant) => participant.toLowerCase() == cleanName.toLowerCase(),
    );
    if (index < 0) return false;
    final removed = participants.removeAt(index);
    participantProfileIds.remove(removed);
    return true;
  }

  void start() {
    if (started) return;
    if (closed) throw StateError('This tournament is closed.');
    if (participants.length < 2) {
      throw StateError('A tournament needs at least two participants.');
    }
    started = true;
    if (format == singleElimination) {
      _buildEliminationRound(participants, 1);
    } else {
      _buildRoundRobin();
    }
  }

  bool recordWinner(String matchId, String winner) {
    if (closed || !started || format == roundRobin && winner == 'Draw') {
      return false;
    }
    final match = _findMatch(matchId);
    if (match == null ||
        match.isBye ||
        match.complete ||
        !_isCurrentMatch(match) ||
        (winner != match.playerA && winner != match.playerB)) {
      return false;
    }
    match.winner = winner;
    if (format == singleElimination) _advanceIfReady();
    return true;
  }

  bool recordDraw(String matchId) {
    if (closed || !started || format != roundRobin) return false;
    final match = _findMatch(matchId);
    if (match == null ||
        match.isBye ||
        match.complete ||
        !_isCurrentMatch(match)) {
      return false;
    }
    match.winner = 'Draw';
    return true;
  }

  TournamentMatch? _findMatch(String id) {
    for (final round in rounds) {
      for (final match in round) {
        if (match.id == id) return match;
      }
    }
    return null;
  }

  bool _isCurrentMatch(TournamentMatch match) =>
      format == roundRobin ||
      rounds.isNotEmpty && identical(rounds.last, rounds[match.round - 1]);

  void _buildEliminationRound(List<String> entrants, int roundNumber) {
    final matches = <TournamentMatch>[];
    for (var index = 0; index < entrants.length; index += 2) {
      final playerA = entrants[index];
      final playerB = index + 1 < entrants.length ? entrants[index + 1] : '';
      final match = TournamentMatch(
        id: 'R${roundNumber}M${index ~/ 2 + 1}',
        round: roundNumber,
        playerA: playerA,
        playerB: playerB,
        winner: playerB.isEmpty ? playerA : null,
      );
      matches.add(match);
    }
    rounds.add(matches);
    if (matches.every((match) => match.complete) && matches.length > 1) {
      _advanceIfReady();
    }
  }

  void _advanceIfReady() {
    if (rounds.isEmpty) return;
    final latest = rounds.last;
    if (latest.any((match) => !match.complete)) return;
    final winners = latest.map((match) => match.winner!).toList();
    if (winners.length <= 1) return;
    _buildEliminationRound(winners, rounds.length + 1);
  }

  void _buildRoundRobin() {
    final rotation = List<String?>.of(participants);
    if (rotation.length.isOdd) rotation.add(null);
    final roundCount = rotation.length - 1;
    var matchNumber = 1;
    for (var roundIndex = 0; roundIndex < roundCount; roundIndex++) {
      final matches = <TournamentMatch>[];
      for (var index = 0; index < rotation.length ~/ 2; index++) {
        final first = rotation[index];
        final second = rotation[rotation.length - 1 - index];
        if (first == null || second == null) continue;
        final playerA = roundIndex.isEven ? first : second;
        final playerB = roundIndex.isEven ? second : first;
        matches.add(
          TournamentMatch(
            id: 'R${roundIndex + 1}M${matchNumber++}',
            round: roundIndex + 1,
            playerA: playerA,
            playerB: playerB,
          ),
        );
      }
      rounds.add(matches);
      final last = rotation.removeLast();
      rotation.insert(1, last);
    }
  }

  List<TournamentStanding> get standings {
    final stats = {
      for (final participant in participants)
        participant: <String, int>{'wins': 0, 'draws': 0, 'losses': 0},
    };
    for (final match in rounds.expand((round) => round)) {
      if (!match.complete || match.isBye) continue;
      if (match.winner == 'Draw') {
        stats[match.playerA]!['draws'] = stats[match.playerA]!['draws']! + 1;
        stats[match.playerB]!['draws'] = stats[match.playerB]!['draws']! + 1;
      } else {
        final loser =
            match.winner == match.playerA ? match.playerB : match.playerA;
        stats[match.winner]!['wins'] = stats[match.winner]!['wins']! + 1;
        stats[loser]!['losses'] = stats[loser]!['losses']! + 1;
      }
    }
    final result =
        stats.entries.map((entry) {
          final wins = entry.value['wins']!;
          final draws = entry.value['draws']!;
          return TournamentStanding(
            player: entry.key,
            wins: wins,
            draws: draws,
            losses: entry.value['losses']!,
            points: wins * 3 + draws,
          );
        }).toList();
    result.sort((first, second) {
      final points = second.points.compareTo(first.points);
      if (points != 0) return points;
      final wins = second.wins.compareTo(first.wins);
      if (wins != 0) return wins;
      return first.player.toLowerCase().compareTo(second.player.toLowerCase());
    });
    return result;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'game': game,
    'format': format,
    'host': host,
    'maxParticipants': maxParticipants,
    'lanHosted': lanHosted,
    'closed': closed,
    'participants': participants,
    'participantProfileIds': participantProfileIds,
    'started': started,
    'rounds':
        rounds
            .map((round) => round.map((match) => match.toJson()).toList())
            .toList(),
  };

  factory TournamentService.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final game = json['game'];
    final format = json['format'];
    final host = json['host'];
    final maxParticipants = json['maxParticipants'];
    final lanHosted = json['lanHosted'];
    final closed = json['closed'];
    final players = json['participants'];
    final rawProfileIds = json['participantProfileIds'];
    final started = json['started'];
    final rawRounds = json['rounds'];
    if (id is! String ||
        name is! String ||
        game is! String ||
        format is! String ||
        (host != null && host is! String) ||
        (maxParticipants != null && maxParticipants is! int) ||
        (lanHosted != null && lanHosted is! bool) ||
        (closed != null && closed is! bool) ||
        players is! List ||
        players.any((player) => player is! String) ||
        (rawProfileIds != null &&
            (rawProfileIds is! Map<String, dynamic> ||
                rawProfileIds.values.any((value) => value is! String))) ||
        started is! bool ||
        rawRounds is! List) {
      throw const FormatException('Invalid saved tournament.');
    }
    final tournament = TournamentService(
      id: id,
      name: name,
      game: game,
      format: format,
      host: host as String?,
      maxParticipants: maxParticipants as int? ?? 32,
      lanHosted: lanHosted as bool? ?? false,
      closed: closed as bool? ?? false,
      players: players.cast<String>(),
      participantProfileIds:
          (rawProfileIds as Map<String, dynamic>?)?.cast<String, String>() ??
          const {},
    );
    tournament.started = started;
    for (final rawRound in rawRounds) {
      if (rawRound is! List ||
          rawRound.any((match) => match is! Map<String, dynamic>)) {
        throw const FormatException('Invalid saved tournament bracket.');
      }
      tournament.rounds.add(
        rawRound
            .cast<Map<String, dynamic>>()
            .map(TournamentMatch.fromJson)
            .toList(),
      );
    }
    return tournament;
  }

  static Future<List<TournamentService>> loadSaved() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_storageKey);
    if (encoded == null) return [];
    final decoded = jsonDecode(encoded);
    if (decoded is! List ||
        decoded.any((item) => item is! Map<String, dynamic>)) {
      throw const FormatException('Saved tournaments are malformed.');
    }
    return decoded
        .cast<Map<String, dynamic>>()
        .map(TournamentService.fromJson)
        .toList();
  }

  static Future<void> saveAll(List<TournamentService> tournaments) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _storageKey,
      jsonEncode(tournaments.map((tournament) => tournament.toJson()).toList()),
    );
  }

  static String _cleanName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ');
}
