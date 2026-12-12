import 'dart:math';

class LudoMove {
  const LudoMove(this.player, this.token, this.from, this.to);

  final int player;
  final int token;
  final int from;
  final int to;

  Map<String, Object> toJson() => {
    'player': player,
    'token': token,
    'from': from,
    'to': to,
  };
}

class LudoEngine {
  LudoEngine({
    this.playerCount = 4,
    Random? random,
    Map<int, String> sideOwners = const {},
  }) : _random = random ?? Random(),
       sideOwners = Map<int, String>.of(sideOwners) {
    if (playerCount < 2 || playerCount > 4) {
      throw ArgumentError('Ludo supports 2–4 human-controlled sides.');
    }
    _validateOwners(this.sideOwners);
    reset();
  }

  final int playerCount;
  final Random _random;
  final Map<int, String> sideOwners;
  late List<List<int>> tokens;
  int turn = 0;
  int? dice;
  int? lastRoll;
  bool finished = false;
  int? winner;

  static const _startOffsets = {
    2: [0, 26],
    3: [0, 17, 34],
    4: [0, 13, 26, 39],
  };

  static const _safeSquares = {0, 8, 13, 21, 26, 34, 39, 47};

  void _validateOwners(Map<int, String> owners) {
    for (final entry in owners.entries) {
      if (entry.key < 0 ||
          entry.key >= playerCount ||
          entry.value.trim().isEmpty) {
        throw ArgumentError(
          'Each side owner must reference a valid side and player.',
        );
      }
    }
  }

  void assignSideOwner(int side, String playerId) {
    if (side < 0 || side >= playerCount || playerId.trim().isEmpty) {
      throw ArgumentError('A valid side and player identity are required.');
    }
    sideOwners[side] = playerId;
  }

  bool canControlSide(int side, String playerId) =>
      side >= 0 &&
      side < playerCount &&
      sideOwners[side] != null &&
      sideOwners[side] == playerId;

  int startOffset(int player) => _startOffsets[playerCount]![player];

  int trackPosition(int player, int progress) =>
      (startOffset(player) + progress) % 52;

  bool isSafeSquare(int trackIndex) => _safeSquares.contains(trackIndex);

  void reset() {
    tokens = List.generate(playerCount, (_) => List<int>.filled(4, -1));
    turn = 0;
    dice = null;
    lastRoll = null;
    finished = false;
    winner = null;
  }

  int roll() {
    if (finished) throw StateError('Game has finished.');
    if (dice != null) {
      throw StateError(
        'Play a legal move or pass the turn before rolling again.',
      );
    }
    dice = _random.nextInt(6) + 1;
    lastRoll = dice;
    return dice!;
  }

  List<LudoMove> legalMoves() {
    if (dice == null || finished) return [];
    final moves = <LudoMove>[];
    for (var token = 0; token < 4; token++) {
      final position = tokens[turn][token];
      final destination = position == -1 ? 0 : position + dice!;
      if (position == -1 && dice == 6) {
        moves.add(LudoMove(turn, token, -1, 0));
      } else if (position >= 0 && position < 57 && destination <= 57) {
        moves.add(LudoMove(turn, token, position, destination));
      }
    }
    return moves;
  }

  bool passTurn() {
    if (finished || dice == null || legalMoves().isNotEmpty) return false;
    dice = null;
    turn = (turn + 1) % playerCount;
    return true;
  }

  bool applyOwnedAction({
    required String playerId,
    required Map<String, dynamic> action,
  }) {
    if (finished || !canControlSide(turn, playerId)) return false;
    switch (action['action']) {
      case 'roll':
        if (dice != null) return false;
        roll();
        if (legalMoves().isEmpty) passTurn();
        return true;
      case 'move':
        final player = action['player'];
        final token = action['token'];
        final from = action['from'];
        final to = action['to'];
        if (player is! int ||
            token is! int ||
            from is! int ||
            to is! int ||
            player != turn) {
          return false;
        }
        return play(LudoMove(player, token, from, to));
    }
    return false;
  }

  bool play(LudoMove move) {
    final legalMove = legalMoves().where(
      (candidate) =>
          candidate.player == move.player &&
          candidate.token == move.token &&
          candidate.from == move.from &&
          candidate.to == move.to,
    );
    if (legalMove.isEmpty) return false;

    final selected = legalMove.first;
    tokens[turn][selected.token] = selected.to;
    final captured = _captureOpponents(selected.to);

    if (tokens[turn].every((position) => position == 57)) {
      finished = true;
      winner = turn;
    }

    final extraTurn = dice == 6 || captured;
    dice = null;
    if (!extraTurn && !finished) turn = (turn + 1) % playerCount;
    return true;
  }

  bool _captureOpponents(int progress) {
    if (progress <= 0 || progress >= 57) return false;
    final landing = trackPosition(turn, progress);
    if (isSafeSquare(landing)) return false;

    var captured = false;
    for (var side = 0; side < playerCount; side++) {
      if (side == turn) continue;
      for (var token = 0; token < 4; token++) {
        final otherProgress = tokens[side][token];
        if (otherProgress >= 0 &&
            otherProgress < 52 &&
            trackPosition(side, otherProgress) == landing) {
          tokens[side][token] = -1;
          captured = true;
        }
      }
    }
    return captured;
  }

  Map<String, Object?> toJson() => {
    'playerCount': playerCount,
    'tokens': tokens,
    'turn': turn,
    'dice': dice,
    'lastRoll': lastRoll,
    'finished': finished,
    'winner': winner,
    'sideOwners': sideOwners.map((side, owner) => MapEntry('$side', owner)),
  };

  factory LudoEngine.fromJson(Map<String, dynamic> json, {Random? random}) {
    final count = (json['playerCount'] as num?)?.toInt();
    if (count == null || count < 2 || count > 4) {
      throw const FormatException('Invalid Ludo player count.');
    }
    final rawTokens = json['tokens'];
    if (rawTokens is! List ||
        rawTokens.length != count ||
        rawTokens.any(
          (side) =>
              side is! List ||
              side.length != 4 ||
              side.any(
                (position) =>
                    position is! int || position < -1 || position > 57,
              ),
        )) {
      throw const FormatException('Invalid Ludo token state.');
    }
    final rawOwners = json['sideOwners'];
    final owners = <int, String>{};
    if (rawOwners is Map) {
      for (final entry in rawOwners.entries) {
        final side = int.tryParse(entry.key.toString());
        if (side == null || entry.value is! String) {
          throw const FormatException('Invalid Ludo side ownership.');
        }
        owners[side] = entry.value as String;
      }
    }
    final engine = LudoEngine(
      playerCount: count,
      random: random,
      sideOwners: owners,
    );
    final turn = (json['turn'] as num?)?.toInt();
    final dice = (json['dice'] as num?)?.toInt();
    final lastRoll = (json['lastRoll'] as num?)?.toInt();
    final winner = (json['winner'] as num?)?.toInt();
    final finished = json['finished'];
    if (turn == null ||
        turn < 0 ||
        turn >= count ||
        (dice != null && (dice < 1 || dice > 6)) ||
        (lastRoll != null && (lastRoll < 1 || lastRoll > 6)) ||
        (winner != null && (winner < 0 || winner >= count)) ||
        finished is! bool) {
      throw const FormatException('Invalid Ludo match state.');
    }
    engine
      ..tokens =
          rawTokens
              .map<List<int>>((side) => List<int>.from(side as List))
              .toList()
      ..turn = turn
      ..dice = dice
      ..lastRoll = lastRoll ?? dice
      ..finished = finished
      ..winner = winner;
    return engine;
  }
}
