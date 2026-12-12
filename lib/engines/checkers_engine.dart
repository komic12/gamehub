import 'dart:math';

class CheckersMove {
  const CheckersMove(this.from, this.to, {this.captures = const []});
  final int from, to;
  final List<int> captures;
  Map<String, Object> toJson() => {
    'from': from,
    'to': to,
    'captures': captures,
  };
}

class CheckersEngine {
  static const difficultySearchDepths = {'Easy': 0, 'Medium': 4, 'Hard': 8};

  // 0 empty, 1/2 red man/king, -1/-2 black man/king.
  List<int> board = List<int>.filled(64, 0);
  int turn = 1;
  bool finished = false;
  String result = '';
  int? _forcedFrom;
  int _pliesWithoutProgress = 0;
  final Map<String, int> _positionCounts = {};

  CheckersEngine() {
    reset();
  }

  void reset() {
    board = List<int>.filled(64, 0);
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 8; c++) {
        if ((r + c).isOdd) board[r * 8 + c] = -1;
      }
    }
    for (var r = 5; r < 8; r++) {
      for (var c = 0; c < 8; c++) {
        if ((r + c).isOdd) board[r * 8 + c] = 1;
      }
    }
    turn = 1;
    finished = false;
    result = '';
    _forcedFrom = null;
    _pliesWithoutProgress = 0;
    _positionCounts
      ..clear()
      ..[_positionKey()] = 1;
  }

  int _row(int i) => i ~/ 8;
  int _col(int i) => i % 8;
  bool _inside(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  List<CheckersMove> legalMoves({int? side}) {
    final player = side ?? turn;
    final simple = <CheckersMove>[], captures = <CheckersMove>[];
    final first = _forcedFrom != null && player == turn ? _forcedFrom! : 0;
    final last = _forcedFrom != null && player == turn ? first + 1 : 64;
    for (var i = first; i < last; i++) {
      final piece = board[i];
      if (piece == 0 || piece.sign != player) continue;
      final moves = _movesFrom(i, player);
      simple.addAll(moves.where((move) => move.captures.isEmpty));
      captures.addAll(moves.where((move) => move.captures.isNotEmpty));
    }
    return captures.isNotEmpty ? captures : simple;
  }

  List<CheckersMove> _movesFrom(int i, int player) {
    final simple = <CheckersMove>[];
    final captures = <CheckersMove>[];
    final piece = board[i];
    if (piece == 0 || piece.sign != player) return simple;
    final dirs = piece.abs() == 2 ? [-1, 1] : (player == 1 ? [-1] : [1]);
    for (final dr in dirs) {
      for (final dc in [-1, 1]) {
        final r = _row(i) + dr, c = _col(i) + dc;
        if (!_inside(r, c)) continue;
        final to = r * 8 + c;
        if (board[to] == 0) {
          simple.add(CheckersMove(i, to));
        } else if (board[to].sign == -player) {
          final rr = r + dr, cc = c + dc;
          if (_inside(rr, cc) && board[rr * 8 + cc] == 0) {
            captures.add(CheckersMove(i, rr * 8 + cc, captures: [to]));
          }
        }
      }
    }
    return captures.isNotEmpty ? captures : simple;
  }

  bool play(CheckersMove move) {
    if (finished) return false;
    final legal = legalMoves();
    final selected =
        legal
            .where(
              (m) =>
                  m.from == move.from &&
                  m.to == move.to &&
                  _sameCaptures(m.captures, move.captures),
            )
            .firstOrNull;
    if (selected == null) return false;
    var piece = board[move.from];
    final wasCapture = selected.captures.isNotEmpty;
    board[move.from] = 0;
    for (final captured in selected.captures) {
      board[captured] = 0;
    }
    final wasPromoted =
        piece == 1 && _row(move.to) == 0 || piece == -1 && _row(move.to) == 7;
    if (piece == 1 && _row(move.to) == 0) piece = 2;
    if (piece == -1 && _row(move.to) == 7) piece = -2;
    board[move.to] = piece;

    _pliesWithoutProgress =
        wasCapture || wasPromoted ? 0 : _pliesWithoutProgress + 1;
    if (wasCapture &&
        !wasPromoted &&
        _movesFrom(move.to, turn).any((next) => next.captures.isNotEmpty)) {
      _forcedFrom = move.to;
      return true;
    }

    _forcedFrom = null;
    turn = -turn;
    final red = board.where((p) => p > 0).length;
    final black = board.where((p) => p < 0).length;
    if (red == 0 || black == 0) {
      finished = true;
      result =
          red == 0
              ? 'Black wins'
              : black == 0
              ? 'Red wins'
              : (turn == 1 ? 'Black wins' : 'Red wins');
      return true;
    }
    if (legalMoves().isEmpty) {
      finished = true;
      result = turn == 1 ? 'Black wins' : 'Red wins';
      return true;
    }

    final key = _positionKey();
    _positionCounts[key] = (_positionCounts[key] ?? 0) + 1;
    if (_positionCounts[key]! >= 3 || _pliesWithoutProgress >= 80) {
      finished = true;
      result = 'Draw';
    }
    return true;
  }

  String _positionKey() => '${board.join(',')}:$turn';

  bool _sameCaptures(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) return false;
    }
    return true;
  }

  CheckersMove chooseCpuMove(String difficulty, [Random? random]) {
    if (!difficultySearchDepths.containsKey(difficulty)) {
      throw ArgumentError.value(difficulty, 'difficulty', 'Unknown level.');
    }

    final moves = legalMoves();
    if (moves.isEmpty) throw StateError('No legal moves');
    if (difficulty == 'Easy') {
      final rng = random ?? Random();
      final ranked =
          moves
              .map((move) => (move, _easyMoveScore(move) + rng.nextInt(120)))
              .toList()
            ..sort((first, second) => second.$2.compareTo(first.$2));
      return ranked.first.$1;
    }

    return _CheckersSearch(
      maxDepth: difficultySearchDepths[difficulty]!,
      timeLimit:
          difficulty == 'Hard'
              ? const Duration(milliseconds: 800)
              : const Duration(milliseconds: 350),
    ).chooseMove(this, moves);
  }

  int _easyMoveScore(CheckersMove move) {
    final piece = board[move.from];
    final promotes =
        piece == 1 && _row(move.to) == 0 || piece == -1 && _row(move.to) == 7;
    final center = 6 - (_row(move.to) - 3).abs() - (_col(move.to) - 3).abs();
    return move.captures.length * 200 + (promotes ? 100 : 0) + center * 2;
  }

  Map<String, Object?> toJson() => {
    'board': List<int>.of(board),
    'turn': turn,
    'finished': finished,
    'result': result,
    'forcedFrom': _forcedFrom,
    'pliesWithoutProgress': _pliesWithoutProgress,
    'positionCounts': Map<String, int>.of(_positionCounts),
  };

  factory CheckersEngine.fromJson(Map<String, dynamic> json) {
    final rawBoard = json['board'];
    final turn = json['turn'];
    final finished = json['finished'];
    final result = json['result'];
    final forcedFrom = json['forcedFrom'];
    final noProgress = json['pliesWithoutProgress'];
    final rawCounts = json['positionCounts'];
    if (rawBoard is! List ||
        rawBoard.length != 64 ||
        rawBoard.any((piece) => piece is! int || piece < -2 || piece > 2) ||
        (turn != 1 && turn != -1) ||
        finished is! bool ||
        result is! String ||
        (forcedFrom != null &&
            (forcedFrom is! int || forcedFrom < 0 || forcedFrom > 63)) ||
        noProgress is! int ||
        noProgress < 0 ||
        rawCounts is! Map ||
        rawCounts.entries.any(
          (entry) => entry.key is! String || entry.value is! int,
        )) {
      throw const FormatException('Invalid checkers match state.');
    }
    return CheckersEngine()
      ..board = List<int>.from(rawBoard)
      ..turn = turn as int
      ..finished = finished
      ..result = result
      .._forcedFrom = forcedFrom as int?
      .._pliesWithoutProgress = noProgress
      .._positionCounts.addAll(
        rawCounts.map((key, value) => MapEntry(key as String, value as int)),
      );
  }
}

Map<String, Object?> chooseCheckersComputerMove(Map<String, Object?> request) {
  final rawEngine = request['engine'];
  final difficulty = request['difficulty'];
  final seed = request['seed'];
  if (rawEngine is! Map || difficulty is! String || seed is! int) {
    throw const FormatException('Invalid computer-move request.');
  }
  final engine = CheckersEngine.fromJson(Map<String, dynamic>.from(rawEngine));
  return engine.chooseCpuMove(difficulty, Random(seed)).toJson();
}

class _CheckersSearch {
  _CheckersSearch({required this.maxDepth, required Duration timeLimit})
    : _deadline = DateTime.now().add(timeLimit);

  static const _mateScore = 1000000;
  static const _infinity = 2000000;

  final int maxDepth;
  final DateTime _deadline;

  CheckersMove chooseMove(
    CheckersEngine position,
    List<CheckersMove> rootMoves,
  ) {
    final moves = _orderMoves(position, rootMoves);
    var bestMove = moves.first;
    final maximizing = position.turn == -1;
    for (var depth = 1; depth <= maxDepth; depth++) {
      var iterationBest = bestMove;
      var iterationScore = maximizing ? -_infinity : _infinity;
      var alpha = -_infinity;
      var beta = _infinity;
      try {
        for (final move in moves) {
          final child = _applyMove(position, move);
          final score = _search(child, depth - 1, alpha, beta, 1);
          if ((maximizing && score > iterationScore) ||
              (!maximizing && score < iterationScore)) {
            iterationScore = score;
            iterationBest = move;
          }
          if (maximizing) {
            alpha = max(alpha, iterationScore);
          } else {
            beta = min(beta, iterationScore);
          }
        }
        bestMove = iterationBest;
      } on _CheckersSearchTimedOut {
        break;
      }
    }
    return bestMove;
  }

  int _search(
    CheckersEngine position,
    int depth,
    int alpha,
    int beta,
    int ply,
  ) {
    _checkTime();
    if (position.finished) return _terminalScore(position, ply);

    final moves = position.legalMoves();
    if (moves.isEmpty) {
      return position.turn == -1 ? -_mateScore + ply : _mateScore - ply;
    }
    if (depth <= 0 && position._forcedFrom == null) {
      return _evaluate(position);
    }

    final maximizing = position.turn == -1;
    final orderedMoves = _orderMoves(position, moves);
    if (maximizing) {
      var best = -_infinity;
      for (final move in orderedMoves) {
        final child = _applyMove(position, move);
        best = max(best, _search(child, depth - 1, alpha, beta, ply + 1));
        alpha = max(alpha, best);
        if (beta <= alpha) break;
      }
      return best;
    }

    var best = _infinity;
    for (final move in orderedMoves) {
      final child = _applyMove(position, move);
      best = min(best, _search(child, depth - 1, alpha, beta, ply + 1));
      beta = min(beta, best);
      if (beta <= alpha) break;
    }
    return best;
  }

  int _terminalScore(CheckersEngine position, int ply) {
    if (position.result == 'Black wins') return _mateScore - ply;
    if (position.result == 'Red wins') return -_mateScore + ply;
    return 0;
  }

  int _evaluate(CheckersEngine position) {
    var score = 0;
    final redMoves = position.legalMoves(side: 1);
    final blackMoves = position.legalMoves(side: -1);
    final redThreats = redMoves.expand((move) => move.captures).toSet();
    final blackThreats = blackMoves.expand((move) => move.captures).toSet();

    for (var square = 0; square < 64; square++) {
      final piece = position.board[square];
      if (piece == 0) continue;

      final black = piece < 0;
      final king = piece.abs() == 2;
      final row = square ~/ 8;
      final column = square % 8;
      final sign = black ? 1 : -1;
      final advancement = black ? row : 7 - row;
      final center = max(0, 6 - (row - 3).abs() - (column - 3).abs());
      score += sign * ((king ? 190 : 100) + advancement * 4 + center * 3);

      if (black && blackThreats.contains(square)) {
        score -= king ? 32 : 22;
      } else if (!black && redThreats.contains(square)) {
        score += king ? 32 : 22;
      }
    }
    score += (blackMoves.length - redMoves.length) * 3;
    return score;
  }

  List<CheckersMove> _orderMoves(
    CheckersEngine position,
    List<CheckersMove> moves,
  ) {
    final scored = [
      for (final move in moves) (move, _moveOrderScore(position, move)),
    ]..sort((first, second) => second.$2.compareTo(first.$2));
    return scored.map((entry) => entry.$1).toList();
  }

  int _moveOrderScore(CheckersEngine position, CheckersMove move) {
    final piece = position.board[move.from];
    final promotes =
        piece == 1 && move.to ~/ 8 == 0 || piece == -1 && move.to ~/ 8 == 7;
    final center = max(
      0,
      6 - (move.to ~/ 8 - 3).abs() - (move.to % 8 - 3).abs(),
    );
    var score = move.captures.length * 300 + center * 4;
    if (promotes) score += 200;
    final child = _applyMove(position, move);
    if (!child.finished && child.turn == position.turn) score += 180;
    return score;
  }

  CheckersEngine _applyMove(CheckersEngine position, CheckersMove move) {
    final child = CheckersEngine.fromJson(position.toJson());
    if (!child.play(move)) {
      throw StateError('Generated computer move is not legal.');
    }
    return child;
  }

  void _checkTime() {
    if (DateTime.now().isAfter(_deadline)) throw _CheckersSearchTimedOut();
  }
}

class _CheckersSearchTimedOut implements Exception {}
