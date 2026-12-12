import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engines/checkers_engine.dart';

class CheckersBoard extends StatefulWidget {
  const CheckersBoard({
    super.key,
    required this.board,
    required this.legalMoves,
    required this.selectedSquare,
    required this.lastMove,
    required this.interactive,
    required this.onSquareTap,
    this.animationsEnabled = true,
  });

  final List<int> board;
  final List<CheckersMove> legalMoves;
  final int? selectedSquare;
  final CheckersMove? lastMove;
  final bool interactive;
  final ValueChanged<int> onSquareTap;
  final bool animationsEnabled;

  @override
  State<CheckersBoard> createState() => _CheckersBoardState();
}

class _CheckersBoardState extends State<CheckersBoard> {
  static const _gold = Color(0xFFFFD978);
  static const _lightSquare = Color(0xFFF0E5D2);
  static const _darkSquare = Color(0xFF34313B);

  Map<int, String> _pieceIds = {};
  int _nextPieceId = 0;
  final List<_FadingPiece> _fadingPieces = [];
  int _nextFadeId = 0;

  @override
  void initState() {
    super.initState();
    _assignInitialPieceIds();
  }

  @override
  void didUpdateWidget(covariant CheckersBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animationsEnabled &&
        widget.lastMove != null &&
        (widget.lastMove!.from != oldWidget.lastMove?.from ||
            widget.lastMove!.to != oldWidget.lastMove?.to)) {
      for (final index in widget.lastMove!.captures) {
        final capturedPiece = oldWidget.board[index];
        if (capturedPiece != 0 && widget.board[index] == 0) {
          _fadingPieces.add(_FadingPiece(index, capturedPiece, _nextFadeId++));
        }
      }
    }

    final nextIds = <int, String>{};
    final move = widget.lastMove;
    final movingId = move == null ? null : _pieceIds[move.from];
    if (move != null && movingId != null && widget.board[move.to] != 0) {
      nextIds[move.to] = movingId;
    }
    for (var index = 0; index < widget.board.length; index++) {
      if (widget.board[index] == 0 || nextIds.containsKey(index)) continue;
      if (oldWidget.board[index] == widget.board[index]) {
        final oldId = _pieceIds[index];
        if (oldId != null) nextIds[index] = oldId;
      }
    }
    for (var index = 0; index < widget.board.length; index++) {
      if (widget.board[index] != 0) {
        nextIds.putIfAbsent(index, () => 'checkers-piece-${_nextPieceId++}');
      }
    }
    _pieceIds = nextIds;
  }

  void _assignInitialPieceIds() {
    _pieceIds = {
      for (var index = 0; index < widget.board.length; index++)
        if (widget.board[index] != 0) index: 'checkers-piece-${_nextPieceId++}',
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = math.min(constraints.maxWidth, constraints.maxHeight);
      if (!side.isFinite || side <= 0) return const SizedBox.shrink();
      final frameInset = math.max(5.0, side * 0.018);

      return SizedBox.square(
        key: const ValueKey('checkers-board'),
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
                          for (var column = 0; column < 8; column++)
                            _buildSquare(row, column, cell),
                        for (final fadingPiece in _fadingPieces)
                          _buildFadingPiece(fadingPiece, cell),
                        for (
                          var index = 0;
                          index < widget.board.length;
                          index++
                        )
                          if (widget.board[index] != 0)
                            _buildPiece(index, widget.board[index], cell),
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

  Widget _buildSquare(int row, int column, double cell) {
    final index = row * 8 + column;
    final playable = (row + column).isOdd;
    final piece = widget.board[index];
    final selected = index == widget.selectedSquare;
    final lastMove =
        index == widget.lastMove?.from || index == widget.lastMove?.to;
    final legalMoves =
        widget.selectedSquare == null
            ? const <CheckersMove>[]
            : widget.legalMoves
                .where(
                  (move) =>
                      move.from == widget.selectedSquare && move.to == index,
                )
                .toList();
    final mandatorySources =
        widget.legalMoves
            .where((move) => move.captures.isNotEmpty)
            .map((move) => move.from)
            .toSet();
    final base = playable ? _darkSquare : _lightSquare;
    final overlay =
        selected
            ? const Color(0xA8C49838)
            : lastMove
            ? const Color(0x54FFCF62)
            : null;
    final squareColor =
        overlay == null ? base : Color.alphaBlend(overlay, base);

    return Positioned(
      left: column * cell,
      top: row * cell,
      width: cell,
      height: cell,
      child: GestureDetector(
        key: ValueKey('checkers-square-$index'),
        behavior: HitTestBehavior.opaque,
        onTap:
            playable && widget.interactive
                ? () => widget.onSquareTap(index)
                : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(squareColor, Colors.white, playable ? 0.12 : 0.08)!,
                squareColor,
                Color.lerp(squareColor, Colors.black, 0.14)!,
              ],
            ),
            border: Border.all(
              color: Colors.black.withValues(alpha: playable ? 0.22 : 0.12),
              width: 0.5,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (legalMoves.isNotEmpty)
                _legalMoveMarker(
                  cell,
                  index,
                  piece != 0,
                  legalMoves.first.captures.isNotEmpty,
                ),
              if (mandatorySources.contains(index))
                Positioned(
                  right: cell * 0.08,
                  top: cell * 0.08,
                  child: Container(
                    key: ValueKey('checkers-mandatory-$index'),
                    width: cell * 0.16,
                    height: cell * 0.16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFFF765F),
                      border: Border.all(color: const Color(0xFFFFE7A0)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFFFF624F,
                          ).withValues(alpha: 0.65),
                          blurRadius: cell * 0.16,
                        ),
                      ],
                    ),
                  ),
                ),
              if ((row == 7 || column == 0) && piece == 0)
                Positioned(
                  left: cell * 0.08,
                  top: cell * 0.04,
                  child: IgnorePointer(
                    child: Text(
                      row == 7
                          ? String.fromCharCode('a'.codeUnitAt(0) + column)
                          : '${8 - row}',
                      style: TextStyle(
                        color:
                            playable
                                ? const Color(0xFFD8CBB7)
                                : const Color(0xFF6D5E4B),
                        fontSize: cell * 0.14,
                        fontWeight: FontWeight.w800,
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

  Widget _legalMoveMarker(
    double cell,
    int square,
    bool hasPiece,
    bool mandatory,
  ) {
    if (hasPiece || mandatory) {
      return Container(
        key: ValueKey('checkers-capture-target-$square'),
        width: cell * 0.82,
        height: cell * 0.82,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFFFF765F),
            width: math.max(2, cell * 0.055),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF624F).withValues(alpha: 0.38),
              blurRadius: cell * 0.2,
            ),
          ],
        ),
      );
    }
    return Container(
      key: ValueKey('checkers-legal-target-$square'),
      width: cell * 0.22,
      height: cell * 0.22,
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: 0.88),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF6C4A20), width: 1),
        boxShadow: [
          BoxShadow(
            color: _gold.withValues(alpha: 0.44),
            blurRadius: cell * 0.2,
          ),
        ],
      ),
    );
  }

  Widget _buildPiece(int index, int piece, double cell) {
    final row = index ~/ 8;
    final column = index % 8;
    final selected = index == widget.selectedSquare;
    final mustCapture = widget.legalMoves.any(
      (move) => move.from == index && move.captures.isNotEmpty,
    );
    return AnimatedPositioned(
      key: ValueKey(_pieceIds[index]),
      duration:
          widget.animationsEnabled
              ? const Duration(milliseconds: 240)
              : Duration.zero,
      curve: Curves.easeInOutCubic,
      left: column * cell + cell * 0.09,
      top: row * cell + cell * 0.09,
      width: cell * 0.82,
      height: cell * 0.82,
      child: IgnorePointer(
        child: Semantics(
          label:
              '${piece > 0 ? 'Red' : 'Black'}${piece.abs() == 2 ? ' king' : ''} checker',
          child: _CheckersDisc(
            squareIndex: index,
            piece: piece,
            selected: selected,
            mustCapture: mustCapture,
            animationsEnabled: widget.animationsEnabled,
          ),
        ),
      ),
    );
  }

  Widget _buildFadingPiece(_FadingPiece fadingPiece, double cell) {
    final row = fadingPiece.index ~/ 8;
    final column = fadingPiece.index % 8;
    return Positioned(
      left: column * cell + cell * 0.09,
      top: row * cell + cell * 0.09,
      width: cell * 0.82,
      height: cell * 0.82,
      child: TweenAnimationBuilder<double>(
        key: ValueKey('checkers-capture-fade-${fadingPiece.id}'),
        tween: Tween(begin: 1, end: 0),
        duration:
            widget.animationsEnabled
                ? const Duration(milliseconds: 220)
                : Duration.zero,
        onEnd: () {
          if (!mounted || !_fadingPieces.contains(fadingPiece)) return;
          setState(() => _fadingPieces.remove(fadingPiece));
        },
        builder:
            (context, opacity, child) =>
                Opacity(opacity: opacity, child: child),
        child: _CheckersDisc(
          squareIndex: fadingPiece.index,
          piece: fadingPiece.piece,
          animationsEnabled: widget.animationsEnabled,
        ),
      ),
    );
  }
}

class _FadingPiece {
  const _FadingPiece(this.index, this.piece, this.id);

  final int index;
  final int piece;
  final int id;
}

class _CheckersDisc extends StatelessWidget {
  const _CheckersDisc({
    required this.squareIndex,
    required this.piece,
    this.selected = false,
    this.mustCapture = false,
    this.animationsEnabled = true,
  });

  final int squareIndex;
  final int piece;
  final bool selected;
  final bool mustCapture;
  final bool animationsEnabled;

  @override
  Widget build(BuildContext context) {
    final red = piece > 0;
    final king = piece.abs() == 2;
    final base = red ? const Color(0xFFC84550) : const Color(0xFF29252F);
    final rim = red ? const Color(0xFFFFAAA0) : const Color(0xFFB7A7C9);
    return AnimatedScale(
      scale: selected ? 1.08 : 1,
      duration:
          animationsEnabled ? const Duration(milliseconds: 150) : Duration.zero,
      curve: Curves.easeOut,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(base, Colors.white, 0.28)!,
              base,
              Color.lerp(base, Colors.black, 0.34)!,
            ],
          ),
          border: Border.all(
            color:
                selected || mustCapture
                    ? _CheckersBoardState._gold
                    : rim.withValues(alpha: 0.9),
            width: selected ? 2.4 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.48),
              blurRadius: 4,
              offset: const Offset(0, 3),
            ),
            if (selected || mustCapture)
              BoxShadow(
                color: const Color(0xFFFFC83D).withValues(alpha: 0.52),
                blurRadius: 9,
                spreadRadius: 1,
              ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(base, Colors.white, 0.22)!,
                  base,
                  Color.lerp(base, Colors.black, 0.25)!,
                ],
              ),
              border: Border.all(color: Colors.black.withValues(alpha: 0.24)),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: const Alignment(-0.4, -0.5),
                  child: FractionallySizedBox(
                    widthFactor: 0.32,
                    heightFactor: 0.14,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.48),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration:
                      animationsEnabled
                          ? const Duration(milliseconds: 220)
                          : Duration.zero,
                  switchInCurve: Curves.elasticOut,
                  transitionBuilder:
                      (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                  child:
                      king
                          ? Icon(
                            key: ValueKey('checkers-king-crown-$squareIndex'),
                            Icons.workspace_premium_rounded,
                            size: 20,
                            color: const Color(0xFFFFD978),
                            shadows: [
                              Shadow(
                                color: Colors.black.withValues(alpha: 0.72),
                                blurRadius: 3,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          )
                          : SizedBox(
                            key: ValueKey('checkers-man-$squareIndex'),
                            width: 0,
                            height: 0,
                          ),
                ),
                if (mustCapture)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFF765F),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
