import 'dart:math';

import 'package:chess/chess.dart' as chess;

/// Legal chess rules are delegated to the chess package (including castling,
/// en-passant, promotion, check and checkmate).
class ChessEngine {
  static const difficultySearchDepths = {'Easy': 0, 'Medium': 3, 'Hard': 5};

  ChessEngine();

  chess.Chess game = chess.Chess();

  String get fen => game.fen;
  bool get isGameOver => game.game_over;
  bool get isCheckmate => game.in_checkmate;
  bool get isDraw => game.in_draw;
  List<dynamic> get legalMoves => game.moves();
  List<Map<String, dynamic>> get detailedLegalMoves =>
      List<Map<String, dynamic>>.from(game.moves({'verbose': true}));
  List<String> get moveHistory =>
      game.getHistory().whereType<String>().toList();
  bool get isWhiteTurn => fen.split(' ')[1] == 'w';

  bool playSan(String san) => game.move(san);

  String chooseCpuMove(String difficulty, [Random? random]) {
    if (!difficultySearchDepths.containsKey(difficulty)) {
      throw ArgumentError.value(difficulty, 'difficulty', 'Unknown level.');
    }

    final moves = detailedLegalMoves;
    if (moves.isEmpty) throw StateError('No legal chess moves.');
    if (difficulty == 'Easy') {
      final rng = random ?? Random();
      final ranked =
          moves
              .map((move) => (move, _easyMoveScore(move) + rng.nextInt(240)))
              .toList()
            ..sort((a, b) => b.$2.compareTo(a.$2));
      return ranked.first.$1['san'] as String;
    }

    final search = _ChessSearch(
      game,
      maxDepth: difficultySearchDepths[difficulty]!,
      timeLimit:
          difficulty == 'Hard'
              ? const Duration(milliseconds: 900)
              : const Duration(milliseconds: 450),
    );
    return search.chooseMove(moves);
  }

  int _easyMoveScore(Map<String, dynamic> move) {
    final captured = move['captured'];
    final flags = move['flags']?.toString() ?? '';
    final san = move['san']?.toString() ?? '';
    return (captured == null ? 0 : _pieceValue(captured.toString()) * 10) +
        (flags.contains('p') ? 800 : 0) +
        (san.contains('#') ? 5000 : 0) +
        (san.contains('+') ? 45 : 0);
  }

  factory ChessEngine.fromJson(Map<String, dynamic> json) {
    final rawMoves = json['history'];
    if (rawMoves is! List || rawMoves.any((move) => move is! String)) {
      throw const FormatException('Invalid chess match history.');
    }
    final engine = ChessEngine();
    for (final move in rawMoves.cast<String>()) {
      if (!engine.playSan(move)) {
        throw const FormatException('Chess match contains an illegal move.');
      }
    }
    if (json['fen'] is String && engine.fen != json['fen']) {
      throw const FormatException('Chess snapshot does not match its history.');
    }
    return engine;
  }

  Map<String, Object> toJson() => {
    'fen': fen,
    'history': moveHistory,
    'gameOver': isGameOver,
    'checkmate': isCheckmate,
    'draw': isDraw,
  };
}

String chooseChessComputerMove(Map<String, Object?> request) {
  final rawEngine = request['engine'];
  final difficulty = request['difficulty'];
  final seed = request['seed'];
  if (rawEngine is! Map || difficulty is! String || seed is! int) {
    throw const FormatException('Invalid computer-move request.');
  }
  final engine = ChessEngine.fromJson(Map<String, dynamic>.from(rawEngine));
  return engine.chooseCpuMove(difficulty, Random(seed));
}

class _ChessSearch {
  _ChessSearch(this.game, {required this.maxDepth, required Duration timeLimit})
    : _deadline = DateTime.now().add(timeLimit);

  final chess.Chess game;
  final int maxDepth;
  final DateTime _deadline;
  int _nodes = 0;

  String chooseMove(List<Map<String, dynamic>> rootMoves) {
    final ordered = _orderMoves(rootMoves);
    var bestMove = ordered.first['san'] as String;
    final maximizing = game.turn == chess.Color.WHITE;

    for (var depth = 1; depth <= maxDepth; depth++) {
      var iterationBest = bestMove;
      var iterationScore = maximizing ? -_infinity : _infinity;
      var alpha = -_infinity;
      var beta = _infinity;
      try {
        for (final move in ordered) {
          final san = move['san'] as String;
          if (!game.move(san)) {
            throw StateError('Generated computer move is not legal: $san');
          }
          late final int score;
          try {
            score = _search(depth - 1, alpha, beta, 1);
          } finally {
            game.undo();
          }
          if ((maximizing && score > iterationScore) ||
              (!maximizing && score < iterationScore)) {
            iterationScore = score;
            iterationBest = san;
          }
          if (maximizing) {
            alpha = max(alpha, iterationScore);
          } else {
            beta = min(beta, iterationScore);
          }
        }
        bestMove = iterationBest;
      } on _SearchTimedOut {
        break;
      }
    }
    return bestMove;
  }

  int _search(int depth, int alpha, int beta, int ply) {
    _checkTime();
    if (game.in_checkmate) {
      return game.turn == chess.Color.WHITE
          ? -_mateScore + ply
          : _mateScore - ply;
    }
    if (game.in_draw) return 0;
    if (depth == 0) return _evaluatePosition();

    final maximizing = game.turn == chess.Color.WHITE;
    final moves = _orderMoves(
      List<Map<String, dynamic>>.from(game.moves({'verbose': true})),
    );
    if (maximizing) {
      var best = -_infinity;
      for (final move in moves) {
        final san = move['san'] as String;
        if (!game.move(san)) {
          throw StateError('Generated computer move is not legal: $san');
        }
        late final int score;
        try {
          score = _search(depth - 1, alpha, beta, ply + 1);
        } finally {
          game.undo();
        }
        best = max(best, score);
        alpha = max(alpha, best);
        if (beta <= alpha) break;
      }
      return best;
    }

    var best = _infinity;
    for (final move in moves) {
      final san = move['san'] as String;
      if (!game.move(san)) {
        throw StateError('Generated computer move is not legal: $san');
      }
      late final int score;
      try {
        score = _search(depth - 1, alpha, beta, ply + 1);
      } finally {
        game.undo();
      }
      best = min(best, score);
      beta = min(beta, best);
      if (beta <= alpha) break;
    }
    return best;
  }

  List<Map<String, dynamic>> _orderMoves(List<Map<String, dynamic>> moves) {
    moves.sort((first, second) {
      final score = _moveOrderScore(second) - _moveOrderScore(first);
      if (score != 0) return score;
      return (first['san'] as String).compareTo(second['san'] as String);
    });
    return moves;
  }

  int _moveOrderScore(Map<String, dynamic> move) {
    final flags = move['flags']?.toString() ?? '';
    final captured = move['captured'];
    final san = move['san']?.toString() ?? '';
    final from = move['from'] as String;
    final movingPiece = game.board[_indexFromAlgebraic(from)]?.type.name;
    final captureScore =
        captured == null
            ? 0
            : _pieceValue(captured.toString()) * 16 -
                _pieceValue(movingPiece ?? 'p');
    return captureScore +
        (flags.contains('p') ? 850 : 0) +
        (flags.contains('k') || flags.contains('q') ? 35 : 0) +
        (san.contains('#') ? 100000 : 0) +
        (san.contains('+') ? 80 : 0);
  }

  int _evaluatePosition() {
    var nonKingMaterial = 0;
    for (var square = 0; square < 128; square++) {
      if ((square & 0x88) != 0) {
        square += 7;
        continue;
      }
      final piece = game.board[square];
      if (piece != null && piece.type.name != 'k') {
        nonKingMaterial += _pieceValue(piece.type.name);
      }
    }

    var score = 0;
    for (var square = 0; square < 128; square++) {
      if ((square & 0x88) != 0) {
        square += 7;
        continue;
      }
      final piece = game.board[square];
      if (piece == null) continue;

      final white = piece.color == chess.Color.WHITE;
      final sign = white ? 1 : -1;
      final type = piece.type.name;
      final value = _pieceValue(type);
      score += sign * value;

      final file = square & 7;
      final rank = square >> 4;
      final centerDistance = (file * 2 - 7).abs() + (rank * 2 - 7).abs();
      if (type == 'n' || type == 'b') {
        score += sign * (14 - centerDistance) * 3;
      } else if (type == 'p') {
        final advancement = white ? 6 - rank : rank - 1;
        score += sign * advancement * 5;
      } else if (type == 'r' && _isOpenFile(file, white)) {
        score += sign * 12;
      }

      if (type == 'k') {
        if (game.king_attacked(piece.color)) score -= sign * 42;
        if (nonKingMaterial > 2600 && rank == (white ? 7 : 0)) {
          score += sign * (file == 1 || file == 2 || file == 6 ? 18 : 0);
          score += sign * _kingPawnShelter(file, rank, white) * 5;
        } else if (nonKingMaterial <= 2600) {
          score += sign * (14 - centerDistance) * 4;
        }
      }
    }
    return score;
  }

  int _kingPawnShelter(int kingFile, int kingRank, bool white) {
    var shelter = 0;
    for (var square = 0; square < 128; square++) {
      if ((square & 0x88) != 0) {
        square += 7;
        continue;
      }
      final piece = game.board[square];
      if (piece == null || piece.type.name != 'p') continue;
      if ((piece.color == chess.Color.WHITE) != white) continue;
      final file = square & 7;
      final rank = square >> 4;
      final ahead = white ? rank < kingRank : rank > kingRank;
      if (ahead &&
          (file - kingFile).abs() <= 1 &&
          (rank - kingRank).abs() <= 2) {
        shelter++;
      }
    }
    return shelter;
  }

  bool _isOpenFile(int file, bool white) {
    for (var rank = 0; rank < 8; rank++) {
      final piece = game.board[rank * 16 + file];
      if (piece?.type.name == 'p' &&
          (piece!.color == chess.Color.WHITE) == white) {
        return false;
      }
    }
    return true;
  }

  int _indexFromAlgebraic(String square) {
    final file = square.codeUnitAt(0) - 97;
    final rank = int.parse(square[1]);
    return (8 - rank) * 16 + file;
  }

  void _checkTime() {
    _nodes++;
    if (_nodes % 64 == 0 && DateTime.now().isAfter(_deadline)) {
      throw const _SearchTimedOut();
    }
  }
}

const _infinity = 1000000000;
const _mateScore = 1000000;

int _pieceValue(String piece) => switch (piece.toLowerCase()) {
  'p' => 100,
  'n' => 320,
  'b' => 330,
  'r' => 500,
  'q' => 900,
  'k' => 0,
  _ => 0,
};

class _SearchTimedOut implements Exception {
  const _SearchTimedOut();
}
