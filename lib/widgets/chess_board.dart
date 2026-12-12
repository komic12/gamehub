import 'dart:math' as math;

import 'package:flutter/material.dart';

class ChessBoard extends StatefulWidget {
  const ChessBoard({
    super.key,
    required this.pieces,
    required this.selectedSquare,
    required this.legalTargets,
    required this.lastMoveFrom,
    required this.lastMoveTo,
    required this.checkedKingSquare,
    required this.onSquareTap,
    this.animationsEnabled = true,
  });

  final Map<String, String> pieces;
  final String? selectedSquare;
  final Set<String> legalTargets;
  final String? lastMoveFrom;
  final String? lastMoveTo;
  final String? checkedKingSquare;
  final ValueChanged<String> onSquareTap;
  final bool animationsEnabled;

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> {
  static const _gold = Color(0xFFFFD978);
  static const _lightSquare = Color(0xFFF0E5D2);
  static const _darkSquare = Color(0xFF34313B);

  Map<String, String> _pieceIdsBySquare = {};
  int _nextPieceId = 0;

  @override
  void initState() {
    super.initState();
    _assignInitialPieceIds();
  }

  @override
  void didUpdateWidget(covariant ChessBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIds = <String, String>{};
    final movedId =
        widget.lastMoveFrom == null
            ? null
            : _pieceIdsBySquare[widget.lastMoveFrom];
    if (movedId != null &&
        widget.lastMoveTo != null &&
        widget.pieces.containsKey(widget.lastMoveTo)) {
      nextIds[widget.lastMoveTo!] = movedId;
    }

    for (final entry in widget.pieces.entries) {
      if (nextIds.containsKey(entry.key)) continue;
      if (oldWidget.pieces[entry.key] == entry.value) {
        final existingId = _pieceIdsBySquare[entry.key];
        if (existingId != null) nextIds[entry.key] = existingId;
      }
    }
    for (final square in widget.pieces.keys) {
      nextIds.putIfAbsent(square, () => 'chess-piece-${_nextPieceId++}');
    }
    _pieceIdsBySquare = nextIds;
  }

  void _assignInitialPieceIds() {
    _pieceIdsBySquare = {
      for (final square in widget.pieces.keys)
        square: 'chess-piece-${_nextPieceId++}',
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = math.min(constraints.maxWidth, constraints.maxHeight);
      if (!side.isFinite || side <= 0) return const SizedBox.shrink();
      final frameInset = math.max(5.0, side * 0.018);

      return SizedBox.square(
        key: const ValueKey('chess-board'),
        dimension: side,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(side * 0.045),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFE6A3), Color(0xFF92703C), Color(0xFF302A35)],
              stops: [0, 0.22, 1],
            ),
            border: Border.all(
              color: _gold.withValues(alpha: 0.88),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: side * 0.06,
                offset: Offset(0, side * 0.035),
              ),
              BoxShadow(
                color: _gold.withValues(alpha: 0.16),
                blurRadius: side * 0.025,
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(frameInset),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(side * 0.025),
              child: LayoutBuilder(
                builder: (context, innerConstraints) {
                  final innerSide = math.min(
                    innerConstraints.maxWidth,
                    innerConstraints.maxHeight,
                  );
                  final cell = innerSide / 8;
                  return SizedBox.square(
                    dimension: innerSide,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        for (var row = 0; row < 8; row++)
                          for (var file = 0; file < 8; file++)
                            _buildSquare(row, file, cell),
                        for (final entry in widget.pieces.entries)
                          _buildPiece(entry.key, entry.value, cell),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _buildSquare(int row, int file, double cell) {
    final square = '${String.fromCharCode(97 + file)}${8 - row}';
    final isLight = (row + file).isEven;
    final base = isLight ? _lightSquare : _darkSquare;
    final isSelected = square == widget.selectedSquare;
    final isLastMove =
        square == widget.lastMoveFrom || square == widget.lastMoveTo;
    final isChecked = square == widget.checkedKingSquare;
    final overlay =
        isChecked
            ? const Color(0xA8E33A48)
            : isSelected
            ? const Color(0xA8C49838)
            : isLastMove
            ? const Color(0x4CFFCF62)
            : null;
    final squareColor =
        overlay == null ? base : Color.alphaBlend(overlay, base);
    final hasPiece = widget.pieces.containsKey(square);
    final legalTarget = widget.legalTargets.contains(square);

    return Positioned(
      left: file * cell,
      top: row * cell,
      width: cell,
      height: cell,
      child: GestureDetector(
        key: ValueKey('chess-square-$square'),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSquareTap(square),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(squareColor, Colors.white, isLight ? 0.08 : 0.12)!,
                squareColor,
                Color.lerp(squareColor, Colors.black, 0.14)!,
              ],
            ),
            border: Border.all(
              color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.2),
              width: 0.5,
            ),
            boxShadow:
                isChecked
                    ? [
                      BoxShadow(
                        color: const Color(0xFFFF4455).withValues(alpha: 0.52),
                        blurRadius: cell * 0.42,
                        spreadRadius: cell * 0.03,
                      ),
                    ]
                    : null,
          ),
          child: Stack(
            children: [
              if (legalTarget)
                Center(
                  child:
                      hasPiece
                          ? Container(
                            key: ValueKey('chess-capture-target-$square'),
                            width: cell * 0.84,
                            height: cell * 0.84,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFC94F4D),
                                width: math.max(2, cell * 0.055),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFFC94F4D,
                                  ).withValues(alpha: 0.38),
                                  blurRadius: cell * 0.2,
                                ),
                              ],
                            ),
                          )
                          : Container(
                            key: ValueKey('chess-legal-target-$square'),
                            width: cell * 0.22,
                            height: cell * 0.22,
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF28232C,
                              ).withValues(alpha: isLight ? 0.42 : 0.5),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _gold.withValues(alpha: 0.78),
                                width: 1,
                              ),
                            ),
                          ),
                ),
              if ((row == 7 || file == 0) && !hasPiece)
                Positioned(
                  left: cell * 0.08,
                  top: cell * 0.04,
                  child: IgnorePointer(
                    child: Text(
                      row == 7 ? String.fromCharCode(97 + file) : '${8 - row}',
                      style: TextStyle(
                        color:
                            isLight
                                ? const Color(0xFF6D5E4B)
                                : const Color(0xFFD8CBB7),
                        fontSize: cell * 0.14,
                        fontWeight: FontWeight.w800,
                        shadows: [
                          Shadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 1,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPiece(String square, String piece, double cell) {
    final file = square.codeUnitAt(0) - 97;
    final row = 8 - int.parse(square[1]);
    final white = piece == piece.toUpperCase();
    final glyph = _glyph(piece);
    return AnimatedPositioned(
      key: ValueKey(_pieceIdsBySquare[square]),
      duration:
          widget.animationsEnabled
              ? const Duration(milliseconds: 220)
              : Duration.zero,
      curve: Curves.easeInOutCubic,
      left: file * cell + cell * 0.06,
      top: row * cell + cell * 0.035,
      width: cell * 0.88,
      height: cell * 0.93,
      child: IgnorePointer(
        child: Semantics(
          label: '${white ? 'White' : 'Black'} ${_pieceName(piece)}',
          child: Center(
            child: FittedBox(
              fit: BoxFit.contain,
              child: Text(
                glyph,
                style: TextStyle(
                  fontSize: cell * 0.94,
                  height: 1,
                  color:
                      white ? const Color(0xFFFFFCF4) : const Color(0xFF24212A),
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.72),
                      blurRadius: cell * 0.1,
                      offset: Offset(cell * 0.035, cell * 0.085),
                    ),
                    Shadow(
                      color:
                          white
                              ? const Color(0xFFFFD978).withValues(alpha: 0.75)
                              : const Color(0xFFB5A2C7).withValues(alpha: 0.52),
                      blurRadius: cell * 0.035,
                      offset: Offset(-cell * 0.025, -cell * 0.035),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _glyph(String piece) => switch (piece.toLowerCase()) {
    'k' => piece == 'k' ? '♚' : '♔',
    'q' => piece == 'q' ? '♛' : '♕',
    'r' => piece == 'r' ? '♜' : '♖',
    'b' => piece == 'b' ? '♝' : '♗',
    'n' => piece == 'n' ? '♞' : '♘',
    _ => piece == 'p' ? '♟' : '♙',
  };

  String _pieceName(String piece) => switch (piece.toLowerCase()) {
    'k' => 'king',
    'q' => 'queen',
    'r' => 'rook',
    'b' => 'bishop',
    'n' => 'knight',
    _ => 'pawn',
  };
}
