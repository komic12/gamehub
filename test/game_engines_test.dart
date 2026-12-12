import 'dart:math';

import 'package:chess/chess.dart' as chess;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:gamehub_by_komic/engines/checkers_engine.dart';
import 'package:gamehub_by_komic/engines/chess_engine.dart';
import 'package:gamehub_by_komic/engines/ludo_engine.dart';

void main() {
  group('LudoEngine', () {
    test('requires a six to leave home and permits a six-entry move', () {
      final engine = LudoEngine(playerCount: 2);
      engine.dice = 5;
      expect(engine.legalMoves(), isEmpty);

      engine.dice = 6;
      expect(engine.legalMoves(), hasLength(4));
      expect(engine.play(engine.legalMoves().first), isTrue);
      expect(engine.tokens[0].first, 0);
      expect(engine.turn, 0);
    });

    test('captures an opponent and resets their token to home', () {
      final engine = LudoEngine(playerCount: 2);
      engine.tokens[0][0] = 1;
      engine.tokens[1][0] = 28;
      engine.dice = 1;

      expect(engine.play(engine.legalMoves().single), isTrue);
      expect(engine.tokens[1][0], -1);
      expect(engine.turn, 0, reason: 'Capturing grants an extra turn.');
    });

    test('uses correct side spacing and restores ownership from snapshots', () {
      expect(LudoEngine(playerCount: 2).startOffset(1), 26);
      expect(LudoEngine(playerCount: 3).startOffset(1), 17);
      expect(LudoEngine(playerCount: 4).startOffset(3), 39);

      final engine = LudoEngine(
        playerCount: 3,
        sideOwners: {0: 'host', 1: 'guest'},
      );
      engine.tokens[0][0] = 12;
      engine.turn = 1;
      engine.dice = 4;

      final restored = LudoEngine.fromJson(engine.toJson());
      expect(restored.tokens, engine.tokens);
      expect(restored.turn, 1);
      expect(restored.dice, 4);
      expect(restored.canControlSide(0, 'host'), isTrue);
      expect(restored.canControlSide(0, 'guest'), isFalse);
      expect(
        restored.applyOwnedAction(
          playerId: 'guest',
          action: {'action': 'roll'},
        ),
        isFalse,
      );
      expect(restored.dice, 4);

      final owned = LudoEngine(
        playerCount: 4,
        sideOwners: {0: 'host', 1: 'host', 2: 'guest', 3: 'guest'},
      )..dice = 6;
      final move = owned.legalMoves().first;
      expect(
        owned.applyOwnedAction(
          playerId: 'guest',
          action: {'action': 'move', ...move.toJson()},
        ),
        isFalse,
      );
      expect(
        owned.applyOwnedAction(
          playerId: 'host',
          action: {'action': 'move', ...move.toJson()},
        ),
        isTrue,
      );
    });

    test('declares a winner only after every token finishes exactly', () {
      final engine = LudoEngine(playerCount: 2);
      engine.tokens[0] = [57, 57, 57, 56];
      engine.dice = 1;
      final move = engine.legalMoves().single;

      expect(engine.play(move), isTrue);
      expect(engine.finished, isTrue);
      expect(engine.winner, 0);
    });

    test(
      'rejects forged moves and passes when the rolled value cannot move',
      () {
        final engine = LudoEngine(playerCount: 2);
        engine.tokens[0] = [56, 57, 57, 57];
        engine.dice = 6;

        expect(engine.play(const LudoMove(1, 0, 56, 57)), isFalse);
        expect(engine.passTurn(), isTrue);
        expect(engine.turn, 1);
        expect(engine.dice, isNull);
      },
    );

    test('repeated rolls remain available to each assigned active player', () {
      for (final owners in [
        {0: 'host', 1: 'host', 2: 'guest', 3: 'guest'},
        {0: 'host', 1: 'host', 2: 'guest', 3: 'third'},
        {0: 'host', 1: 'guest', 2: 'third', 3: 'fourth'},
      ]) {
        final engine = LudoEngine(
          playerCount: 4,
          random: Random(7),
          sideOwners: owners,
        );
        for (var side = 0; side < 4; side++) {
          engine.tokens[side][0] = 0;
        }

        for (var roll = 0; roll < 8; roll++) {
          final owner = owners[engine.turn]!;
          final otherOwner = owners.values.firstWhere(
            (candidate) => candidate != owner,
          );
          expect(
            engine.applyOwnedAction(
              playerId: otherOwner,
              action: const {'action': 'roll'},
            ),
            isFalse,
          );
          expect(
            engine.applyOwnedAction(
              playerId: owner,
              action: const {'action': 'roll'},
            ),
            isTrue,
          );
          expect(engine.dice, inInclusiveRange(1, 6));
          expect(engine.legalMoves(), isNotEmpty);
          expect(engine.play(engine.legalMoves().first), isTrue);
        }
      }
    });

    test('a no-move roll preserves its actual face after the turn passes', () {
      final engine = LudoEngine(
        playerCount: 2,
        random: Random(4),
        sideOwners: const {0: 'host', 1: 'guest'},
      );

      expect(
        engine.applyOwnedAction(
          playerId: 'host',
          action: const {'action': 'roll'},
        ),
        isTrue,
      );
      expect(engine.dice, isNull);
      expect(engine.turn, 1);
      expect(engine.lastRoll, inInclusiveRange(1, 6));

      final restored = LudoEngine.fromJson(engine.toJson());
      expect(restored.lastRoll, engine.lastRoll);
      expect(restored.turn, 1);
    });
  });

  group('ChessEngine', () {
    test('starts with 20 legal moves and rejects illegal SAN', () {
      final engine = ChessEngine();

      expect(engine.legalMoves, hasLength(20));
      expect(engine.playSan('e4'), isTrue);
      expect(engine.playSan('e5'), isTrue);
      expect(engine.playSan('Qh5'), isTrue);
      expect(engine.playSan('Qh8'), isFalse);
    });

    test('detects checkmate', () {
      final engine = ChessEngine();
      for (final move in ['f3', 'e5', 'g4', 'Qh4#']) {
        expect(engine.playSan(move), isTrue);
      }

      expect(engine.isGameOver, isTrue);
      expect(engine.isCheckmate, isTrue);
    });

    test('restores a legal game from its authoritative move history', () {
      final engine = ChessEngine();
      for (final move in ['e4', 'e5', 'Nf3']) {
        expect(engine.playSan(move), isTrue);
      }

      final restored = ChessEngine.fromJson(engine.toJson());
      expect(restored.fen, engine.fen);
      expect(restored.moveHistory, ['e4', 'e5', 'Nf3']);
    });

    test(
      'computer picks deterministic legal moves at all difficulty levels',
      () {
        for (final difficulty in ChessEngine.difficultySearchDepths.keys) {
          final engine = ChessEngine();
          final originalState = engine.toJson();
          final request = <String, Object?>{
            'engine': originalState,
            'difficulty': difficulty,
            'seed': 17,
          };

          final move = chooseChessComputerMove(request);

          expect(
            engine.detailedLegalMoves.any(
              (candidate) => candidate['san'] == move,
            ),
            isTrue,
          );
          expect(engine.toJson(), originalState);
          if (difficulty == 'Easy') {
            expect(chooseChessComputerMove(request), move);
          }
        }

        expect(ChessEngine.difficultySearchDepths['Easy'], 0);
        expect(
          ChessEngine.difficultySearchDepths['Medium'],
          lessThan(ChessEngine.difficultySearchDepths['Hard']!),
        );

        final searchedEngine = ChessEngine();
        final originalState = searchedEngine.toJson();
        final searchedMove = searchedEngine.chooseCpuMove('Medium', Random(17));
        expect(
          searchedEngine.detailedLegalMoves.any(
            (candidate) => candidate['san'] == searchedMove,
          ),
          isTrue,
        );
        expect(searchedEngine.toJson(), originalState);
      },
    );

    test('computer handles terminal positions and special legal moves', () {
      final checkmate = ChessEngine();
      for (final move in ['f3', 'e5', 'g4', 'Qh4#']) {
        expect(checkmate.playSan(move), isTrue);
      }
      expect(() => checkmate.chooseCpuMove('Easy'), throwsStateError);

      final stalemate =
          ChessEngine()
            ..game = chess.Chess.fromFEN('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
      expect(stalemate.isDraw, isTrue);
      expect(() => stalemate.chooseCpuMove('Easy'), throwsStateError);

      final castling =
          ChessEngine()
            ..game = chess.Chess.fromFEN(
              'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1',
            );
      expect(castling.legalMoves, contains('O-O'));
      expect(castling.legalMoves, contains('O-O-O'));

      final enPassant =
          ChessEngine()
            ..game = chess.Chess.fromFEN('4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1');
      expect(enPassant.legalMoves, contains('exd6'));

      final promotion =
          ChessEngine()
            ..game = chess.Chess.fromFEN('7k/P7/8/8/8/8/6K1/8 w - - 0 1');
      expect(
        promotion.legalMoves.where((move) => move.startsWith('a8=')),
        isNotEmpty,
      );
    });
  });

  group('CheckersEngine', () {
    test('red men move diagonally on playable squares', () {
      final engine = CheckersEngine();
      expect(
        engine.legalMoves().any((move) => move.from == 40 && move.to == 33),
        isTrue,
      );

      expect(engine.play(const CheckersMove(40, 33)), isTrue);
      expect(engine.board[40], 0);
      expect(engine.board[33], 1);
      expect(engine.turn, -1);
    });

    test('requires a capturing piece to complete its chained jump', () {
      final engine = CheckersEngine();
      engine.board =
          List<int>.filled(64, 0)
            ..[42] = 1
            ..[33] = -1
            ..[17] = -1;

      expect(engine.play(const CheckersMove(42, 24, captures: [33])), isTrue);
      expect(engine.turn, 1);
      final restored = CheckersEngine.fromJson(engine.toJson());
      final forcedMove = restored.legalMoves().single;
      expect(forcedMove.from, 24);
      expect(forcedMove.to, 10);
      expect(forcedMove.captures, [17]);
      expect(restored.play(const CheckersMove(24, 10, captures: [17])), isTrue);
      expect(restored.finished, isTrue);
      expect(restored.result, 'Red wins');
    });

    test('promotes a red man to a king on the far row', () {
      final engine = CheckersEngine()..board = List<int>.filled(64, 0);
      engine.board[10] = 1;
      engine.board[17] = -1;

      expect(engine.play(const CheckersMove(10, 1)), isTrue);
      expect(engine.board[1], 2);
      expect(engine.turn, -1);
    });

    test('kings move in both directions and black promotes at the far row', () {
      final kings =
          CheckersEngine()
            ..board = List<int>.filled(64, 0)
            ..board[26] = 2
            ..board[37] = -2;
      final redKingMoves = kings.legalMoves(side: 1);
      expect(
        redKingMoves.any((move) => move.from == 26 && move.to == 17),
        isTrue,
      );
      expect(
        redKingMoves.any((move) => move.from == 26 && move.to == 35),
        isTrue,
      );

      final blackPromotion =
          CheckersEngine()
            ..board = List<int>.filled(64, 0)
            ..board[49] = -1
            ..board[0] = 1
            ..turn = -1;
      expect(
        blackPromotion.legalMoves().any(
          (move) => move.from == 49 && move.to ~/ 8 == 7,
        ),
        isTrue,
      );
      final promotionMove = blackPromotion.legalMoves().first;
      expect(blackPromotion.play(promotionMove), isTrue);
      expect(blackPromotion.board[promotionMove.to], -2);
    });

    test(
      'computer selects legal moves at every difficulty without mutation',
      () {
        for (final difficulty in CheckersEngine.difficultySearchDepths.keys) {
          final engine = CheckersEngine();
          expect(engine.play(const CheckersMove(40, 33)), isTrue);
          final originalState = engine.toJson();
          final request = <String, Object?>{
            'engine': originalState,
            'difficulty': difficulty,
            'seed': 23,
          };

          final selected = chooseCheckersComputerMove(request);
          final move = CheckersMove(
            selected['from']! as int,
            selected['to']! as int,
            captures: List<int>.from(selected['captures']! as List),
          );

          expect(
            engine.legalMoves().any(
              (candidate) =>
                  candidate.from == move.from &&
                  candidate.to == move.to &&
                  candidate.captures.toString() == move.captures.toString(),
            ),
            isTrue,
          );
          expect(engine.toJson(), originalState);
          if (difficulty == 'Easy') {
            expect(chooseCheckersComputerMove(request), selected);
          }
        }

        expect(CheckersEngine.difficultySearchDepths['Easy'], 0);
        expect(
          CheckersEngine.difficultySearchDepths['Medium'],
          lessThan(CheckersEngine.difficultySearchDepths['Hard']!),
        );
      },
    );

    test(
      'Checkers move selector runs in an isolate and returns a legal move',
      () async {
        final engine = CheckersEngine()..play(const CheckersMove(40, 33));
        final request = <String, Object?>{
          'engine': engine.toJson(),
          'difficulty': 'Easy',
          'seed': 23,
        };

        final selected = await compute(chooseCheckersComputerMove, request);

        expect(
          engine.legalMoves().any(
            (move) =>
                move.from == selected['from'] &&
                move.to == selected['to'] &&
                move.captures.toString() ==
                    (selected['captures'] as List).toString(),
          ),
          isTrue,
        );
      },
    );

    test(
      'computer respects mandatory multi-jump captures and wins legally',
      () {
        final engine =
            CheckersEngine()
              ..board = List<int>.filled(64, 0)
              ..board[17] = -1
              ..board[26] = 1
              ..board[44] = 1
              ..turn = -1;

        final first = engine.chooseCpuMove('Hard', Random(5));
        expect(first.from, 17);
        expect(first.to, 35);
        expect(first.captures, [26]);
        expect(engine.play(first), isTrue);
        expect(engine.turn, -1);

        final second = engine.chooseCpuMove('Medium', Random(5));
        expect(second.from, 35);
        expect(second.to, 53);
        expect(second.captures, [44]);
        expect(engine.play(second), isTrue);
        expect(engine.finished, isTrue);
        expect(engine.result, 'Black wins');
      },
    );

    test('computer reports when its side has no legal moves', () {
      final blocked =
          CheckersEngine()
            ..board = List<int>.filled(64, 0)
            ..board[56] = -1
            ..turn = -1;

      expect(blocked.legalMoves(), isEmpty);
      expect(() => blocked.chooseCpuMove('Medium'), throwsStateError);
    });

    test('declares a draw when a position occurs three times', () {
      final engine = CheckersEngine();
      engine.board =
          List<int>.filled(64, 0)
            ..[42] = 2
            ..[21] = -2;

      for (var cycle = 0; cycle < 3 && !engine.finished; cycle++) {
        for (final fromTo in const [(42, 33), (21, 12), (33, 42), (12, 21)]) {
          final moves = engine.legalMoves();
          final move = moves.where(
            (candidate) =>
                candidate.from == fromTo.$1 && candidate.to == fromTo.$2,
          );
          expect(
            move,
            isNotEmpty,
            reason:
                'Missing ${fromTo.$1}->${fromTo.$2} on cycle $cycle; '
                'turn=${engine.turn}; moves=${moves.map((m) => '${m.from}->${m.to}')}',
          );
          engine.play(move.first);
          if (engine.finished) break;
        }
      }

      expect(engine.finished, isTrue);
      expect(engine.result, 'Draw');
    });
  });
}
