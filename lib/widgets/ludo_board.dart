import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engines/ludo_engine.dart';

class LudoBoard extends StatelessWidget {
  const LudoBoard({
    super.key,
    required this.engine,
    required this.legalMoves,
    required this.animationVersions,
    required this.interactive,
    required this.onMove,
    required this.onTokenAnimationEnd,
    this.animationsEnabled = true,
  });

  final LudoEngine engine;
  final List<LudoMove> legalMoves;
  final Map<String, int> animationVersions;
  final bool interactive;
  final ValueChanged<LudoMove> onMove;
  final void Function(String tokenId, int version) onTokenAnimationEnd;
  final bool animationsEnabled;

  static String tokenId(int side, int token) => '$side-$token';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = math.min(constraints.maxWidth, constraints.maxHeight);
      if (!side.isFinite || side <= 0) return const SizedBox.shrink();

      final frameInset = math.max(5.0, side * 0.018);
      final surfaceSize = side - frameInset * 2;
      final surface = Size.square(surfaceSize);
      final painter = _LudoBoardPainter(engine: engine, legalMoves: legalMoves);
      final cell = surfaceSize / 15;
      final tokenSize = cell * 0.82;

      return SizedBox.square(
        dimension: side,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(side * 0.055),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFE6A3), Color(0xFF9A6A20), Color(0xFF482B18)],
              stops: [0, 0.24, 1],
            ),
            border: Border.all(color: const Color(0xFFFFD978), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.42),
                blurRadius: side * 0.055,
                offset: Offset(0, side * 0.035),
              ),
              BoxShadow(
                color: const Color(0xFFFFD978).withValues(alpha: 0.2),
                blurRadius: side * 0.025,
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(frameInset),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(side * 0.035),
              child: Stack(
                key: const ValueKey('ludo-board'),
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(painter: painter, isComplex: true),
                    ),
                  ),
                  for (var player = 0; player < engine.playerCount; player++)
                    for (var token = 0; token < 4; token++)
                      _buildToken(
                        player,
                        token,
                        surface,
                        cell,
                        tokenSize,
                        painter,
                      ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _buildToken(
    int player,
    int token,
    Size surface,
    double cell,
    double tokenSize,
    _LudoBoardPainter painter,
  ) {
    final id = tokenId(player, token);
    final progress = engine.tokens[player][token];
    final center = painter.tokenCenter(player, token, progress, surface);
    final matchingMoves = legalMoves.where(
      (candidate) => candidate.player == player && candidate.token == token,
    );
    final move = matchingMoves.isEmpty ? null : matchingMoves.first;
    final canMove = interactive && move != null;
    final animationVersion = animationVersions[id];

    return AnimatedPositioned(
      key: ValueKey('ludo-token-position-$id'),
      duration:
          animationsEnabled ? const Duration(milliseconds: 360) : Duration.zero,
      curve: Curves.easeInOutCubic,
      left: center.dx - tokenSize / 2,
      top: center.dy - tokenSize / 2,
      width: tokenSize,
      height: tokenSize,
      onEnd:
          animationVersion == null
              ? null
              : () => onTokenAnimationEnd(id, animationVersion),
      child: IgnorePointer(
        ignoring: !canMove,
        child: Semantics(
          button: true,
          enabled: canMove,
          label:
              '${_LudoBoardPainter._sideNames[player]} token ${token + 1}'
              '${move != null ? ', legal move' : ''}',
          child: GestureDetector(
            onTap: canMove ? () => onMove(move) : null,
            child: _LudoToken(
              number: token + 1,
              color: _LudoBoardPainter.colors[player],
              highlighted: move != null,
              animationsEnabled: animationsEnabled,
            ),
          ),
        ),
      ),
    );
  }
}

class _LudoToken extends StatelessWidget {
  const _LudoToken({
    required this.number,
    required this.color,
    required this.highlighted,
    required this.animationsEnabled,
  });

  final int number;
  final Color color;
  final bool highlighted;
  final bool animationsEnabled;

  @override
  Widget build(BuildContext context) {
    final top = Color.lerp(color, Colors.white, 0.38)!;
    final bottom = Color.lerp(color, Colors.black, 0.24)!;
    return AnimatedScale(
      scale: highlighted ? 1.08 : 1,
      duration:
          animationsEnabled ? const Duration(milliseconds: 160) : Duration.zero,
      curve: Curves.easeOut,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, 0.3)!, bottom],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.42),
              blurRadius: 4,
              offset: const Offset(0, 3),
            ),
            if (highlighted)
              BoxShadow(
                color: const Color(0xFFFFC83D).withValues(alpha: 0.72),
                blurRadius: 9,
                spreadRadius: 1,
              ),
          ],
          border: Border.all(
            color: highlighted ? const Color(0xFFFFE7A0) : Colors.white,
            width: highlighted ? 2.2 : 1.2,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(2.4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [top, color, bottom],
                stops: const [0, 0.42, 1],
              ),
              border: Border.all(color: Colors.black.withValues(alpha: 0.22)),
            ),
            child: Stack(
              children: [
                Align(
                  alignment: const Alignment(-0.38, -0.5),
                  child: FractionallySizedBox(
                    widthFactor: 0.32,
                    heightFactor: 0.19,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: FittedBox(
                    child: Text(
                      '$number',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        shadows: [
                          Shadow(
                            color: Colors.black54,
                            blurRadius: 2,
                            offset: Offset(0, 1),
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
      ),
    );
  }
}

class LudoDice extends StatelessWidget {
  const LudoDice({
    super.key,
    required this.value,
    required this.enabled,
    required this.onTap,
    this.animationsEnabled = true,
  });

  final int? value;
  final bool enabled;
  final VoidCallback onTap;
  final bool animationsEnabled;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label:
        enabled
            ? value == null
                ? 'Roll the dice'
                : 'Roll the dice. Last result $value'
            : value == null
            ? 'Dice unavailable'
            : 'Dice shows $value',
    child: GestureDetector(
      key: const ValueKey('ludo-dice-button'),
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration:
            animationsEnabled
                ? const Duration(milliseconds: 180)
                : Duration.zero,
        width: 76,
        height: 76,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFE7A0), Color(0xFFB87A20), Color(0xFF5A3218)],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 8,
              offset: const Offset(0, 5),
            ),
            if (enabled)
              BoxShadow(
                color: const Color(0xFFFFC83D).withValues(alpha: 0.26),
                blurRadius: 14,
              ),
          ],
          border: Border.all(color: const Color(0xFFFFE7A0), width: 1.1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: AnimatedSwitcher(
            duration:
                animationsEnabled
                    ? const Duration(milliseconds: 180)
                    : Duration.zero,
            transitionBuilder:
                (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: animation, child: child),
                ),
            child: CustomPaint(
              key: ValueKey(value ?? 0),
              size: const Size.square(64),
              painter: _LudoDicePainter(value ?? 1),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LudoDicePainter extends CustomPainter {
  const _LudoDicePainter(this.value);

  final int value;

  @override
  void paint(Canvas canvas, Size size) {
    final face = Offset.zero & size;
    final radius = size.shortestSide * 0.2;
    final rrect = RRect.fromRectAndRadius(face, Radius.circular(radius));
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFF1E9DC), Color(0xFFD8CCBB)],
        ).createShader(face),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = const Color(0xFFB88A28).withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawLine(
      Offset(size.width * 0.18, size.height * 0.12),
      Offset(size.width * 0.7, size.height * 0.12),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.8)
        ..strokeWidth = size.shortestSide * 0.035
        ..strokeCap = StrokeCap.round,
    );

    final positions = switch (value) {
      1 => const [Offset(0.5, 0.5)],
      2 => const [Offset(0.28, 0.28), Offset(0.72, 0.72)],
      3 => const [Offset(0.28, 0.28), Offset(0.5, 0.5), Offset(0.72, 0.72)],
      4 => const [
        Offset(0.28, 0.28),
        Offset(0.72, 0.28),
        Offset(0.28, 0.72),
        Offset(0.72, 0.72),
      ],
      5 => const [
        Offset(0.28, 0.28),
        Offset(0.72, 0.28),
        Offset(0.5, 0.5),
        Offset(0.28, 0.72),
        Offset(0.72, 0.72),
      ],
      _ => const [
        Offset(0.28, 0.25),
        Offset(0.72, 0.25),
        Offset(0.28, 0.5),
        Offset(0.72, 0.5),
        Offset(0.28, 0.75),
        Offset(0.72, 0.75),
      ],
    };
    final pipRadius = size.shortestSide * 0.07;
    for (final position in positions) {
      final center = Offset(
        position.dx * size.width,
        position.dy * size.height,
      );
      canvas.drawCircle(
        center.translate(0, pipRadius * 0.24),
        pipRadius * 1.12,
        Paint()..color = const Color(0xFF17111F).withValues(alpha: 0.22),
      );
      canvas.drawCircle(
        center,
        pipRadius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.4),
            colors: [Color(0xFF554568), Color(0xFF21172C)],
          ).createShader(Rect.fromCircle(center: center, radius: pipRadius)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LudoDicePainter oldDelegate) =>
      oldDelegate.value != value;
}

class _LudoBoardPainter extends CustomPainter {
  _LudoBoardPainter({required this.engine, required List<LudoMove> legalMoves})
    : _tokenSnapshot =
          engine.tokens.map((tokens) => List<int>.of(tokens)).toList(),
      _legalMoves = List<LudoMove>.of(legalMoves);

  final LudoEngine engine;
  final List<List<int>> _tokenSnapshot;
  final List<LudoMove> _legalMoves;

  static const colors = [
    Color(0xFFD84343),
    Color(0xFF37A86B),
    Color(0xFFF0C13E),
    Color(0xFF5280D8),
  ];

  static const _sideNames = ['Red', 'Green', 'Yellow', 'Blue'];

  static const _track = <(int, int)>[
    (6, 1),
    (6, 2),
    (6, 3),
    (6, 4),
    (6, 5),
    (5, 6),
    (4, 6),
    (3, 6),
    (2, 6),
    (1, 6),
    (0, 6),
    (0, 7),
    (0, 8),
    (1, 8),
    (2, 8),
    (3, 8),
    (4, 8),
    (5, 8),
    (6, 9),
    (6, 10),
    (6, 11),
    (6, 12),
    (6, 13),
    (6, 14),
    (7, 14),
    (8, 14),
    (8, 13),
    (8, 12),
    (8, 11),
    (8, 10),
    (8, 9),
    (9, 8),
    (10, 8),
    (11, 8),
    (12, 8),
    (13, 8),
    (14, 8),
    (14, 7),
    (14, 6),
    (13, 6),
    (12, 6),
    (11, 6),
    (10, 6),
    (9, 6),
    (8, 5),
    (8, 4),
    (8, 3),
    (8, 2),
    (8, 1),
    (8, 0),
    (7, 0),
    (6, 0),
  ];

  static const _homeLanes = [
    [(7, 1), (7, 2), (7, 3), (7, 4), (7, 5)],
    [(1, 7), (2, 7), (3, 7), (4, 7), (5, 7)],
    [(7, 13), (7, 12), (7, 11), (7, 10), (7, 9)],
    [(13, 7), (12, 7), (11, 7), (10, 7), (9, 7)],
  ];

  static const _startOffsets = [0, 13, 26, 39];
  static const _safeSquares = [0, 8, 13, 21, 26, 34, 39, 47];
  static const _clusterOffsets = [
    Offset(-0.15, -0.15),
    Offset(0.15, -0.15),
    Offset(-0.15, 0.15),
    Offset(0.15, 0.15),
  ];

  List<List<Offset>> _homeSlots(Size size) {
    final cell = size.width / 15;
    return [
      [
        Offset(cell * 1.7, cell * 10.7),
        Offset(cell * 4.3, cell * 10.7),
        Offset(cell * 1.7, cell * 13.3),
        Offset(cell * 4.3, cell * 13.3),
      ],
      [
        Offset(cell * 10.7, cell * 1.7),
        Offset(cell * 13.3, cell * 1.7),
        Offset(cell * 10.7, cell * 4.3),
        Offset(cell * 13.3, cell * 4.3),
      ],
      [
        Offset(cell * 10.7, cell * 10.7),
        Offset(cell * 13.3, cell * 10.7),
        Offset(cell * 10.7, cell * 13.3),
        Offset(cell * 13.3, cell * 13.3),
      ],
      [
        Offset(cell * 1.7, cell * 1.7),
        Offset(cell * 4.3, cell * 1.7),
        Offset(cell * 1.7, cell * 4.3),
        Offset(cell * 4.3, cell * 4.3),
      ],
    ];
  }

  Rect _centerRect(Size size) {
    final cell = size.width / 15;
    return Rect.fromLTWH(cell * 6, cell * 6, cell * 3, cell * 3);
  }

  Offset tokenCenter(int side, int token, int progress, Size size) {
    final cell = size.width / 15;
    if (progress < 0) return _homeSlots(size)[side][token];
    if (progress < 52) {
      final trackIndex = engine.trackPosition(side, progress);
      final (row, col) = _track[trackIndex];
      final base = Offset((col + 0.5) * cell, (row + 0.5) * cell);
      final stacked = <(int, int)>[];
      for (var player = 0; player < engine.playerCount; player++) {
        for (var piece = 0; piece < 4; piece++) {
          final position = engine.tokens[player][piece];
          if (position >= 0 &&
              position < 52 &&
              engine.trackPosition(player, position) == trackIndex) {
            stacked.add((player, piece));
          }
        }
      }
      if (stacked.length > 1) {
        final index = stacked.indexOf((side, token));
        if (index >= 0) {
          final offset = _clusterOffsets[index % _clusterOffsets.length];
          return base + Offset(offset.dx * cell, offset.dy * cell);
        }
      }
      return base;
    }
    if (progress < 57) {
      final (row, col) = _homeLanes[side][progress - 52];
      return Offset((col + 0.5) * cell, (row + 0.5) * cell);
    }

    final center = _centerRect(size);
    final finished = <(int, int)>[];
    for (var player = 0; player < engine.playerCount; player++) {
      for (var piece = 0; piece < 4; piece++) {
        if (engine.tokens[player][piece] == 57) finished.add((player, piece));
      }
    }
    final index = finished.indexOf((side, token));
    final offset = index < 0 ? Offset.zero : _clusterOffsets[index % 4];
    final shift = Offset(offset.dx * cell * 0.72, offset.dy * cell * 0.72);
    return switch (side) {
      0 => Offset(center.left + cell * 0.5, center.center.dy) + shift,
      1 => Offset(center.center.dx, center.top + cell * 0.5) + shift,
      2 => Offset(center.right - cell * 0.5, center.center.dy) + shift,
      _ => Offset(center.center.dx, center.bottom - cell * 0.5) + shift,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15;
    final boardRect = Offset.zero & size;
    canvas.drawRect(
      boardRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFBF4), Color(0xFFE6DCCF), Color(0xFFD2C5B5)],
        ).createShader(boardRect),
    );

    final yardRects = [
      Rect.fromLTWH(0, cell * 9, cell * 6, cell * 6),
      Rect.fromLTWH(cell * 9, 0, cell * 6, cell * 6),
      Rect.fromLTWH(cell * 9, cell * 9, cell * 6, cell * 6),
      Rect.fromLTWH(0, 0, cell * 6, cell * 6),
    ];
    for (var side = 0; side < 4; side++) {
      _drawYard(canvas, yardRects[side], side, cell);
    }

    for (final (row, col) in _track) {
      final index = _track.indexOf((row, col));
      final rect = Rect.fromLTWH(
        col * cell + cell * 0.035,
        row * cell + cell * 0.035,
        cell * 0.93,
        cell * 0.93,
      );
      final startSide = _startOffsets.indexOf(index);
      final tileColor =
          startSide >= 0
              ? Color.lerp(colors[startSide], Colors.white, 0.68)!
              : const Color(0xFFF8F3EA);
      _drawRaisedTile(canvas, rect, tileColor, cell);
    }

    for (var side = 0; side < 4; side++) {
      for (final (row, col) in _homeLanes[side]) {
        final rect = Rect.fromLTWH(
          col * cell + cell * 0.035,
          row * cell + cell * 0.035,
          cell * 0.93,
          cell * 0.93,
        );
        _drawRaisedTile(
          canvas,
          rect,
          Color.lerp(colors[side], Colors.white, 0.56)!,
          cell,
        );
      }
    }

    for (final safe in _safeSquares) {
      final (row, col) = _track[safe];
      final center = Offset((col + 0.5) * cell, (row + 0.5) * cell);
      canvas.drawCircle(
        center,
        cell * 0.29,
        Paint()..color = const Color(0xFFEBCB7A).withValues(alpha: 0.56),
      );
      canvas.drawCircle(
        center,
        cell * 0.29,
        Paint()
          ..color = const Color(0xFFB38A3A).withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.035,
      );
      _drawStar(canvas, center, cell * 0.19, const Color(0xFF73521B));
    }

    _drawCenter(canvas, _centerRect(size), cell);
    _drawHomeLabels(canvas, cell);
    for (final slots in _homeSlots(size)) {
      for (final center in slots) {
        _drawSocket(canvas, center, cell * 0.43);
      }
    }

    for (final move in _legalMoves) {
      final source = tokenCenter(move.player, move.token, move.from, size);
      final target = tokenCenter(move.player, move.token, move.to, size);
      _drawLegalMarker(canvas, source, cell * 0.48);
      _drawLegalMarker(canvas, target, cell * 0.36);
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        boardRect.deflate(cell * 0.08),
        Radius.circular(cell * 0.28),
      ),
      Paint()
        ..color = const Color(0xFF594739).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.07,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        boardRect.deflate(cell * 0.14),
        Radius.circular(cell * 0.23),
      ),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.68)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.025,
    );
  }

  void _drawYard(Canvas canvas, Rect rect, int side, double cell) {
    final color = colors[side];
    final outer = RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.18));
    canvas.drawShadow(
      Path()..addRRect(outer),
      Colors.black.withValues(alpha: 0.28),
      cell * 0.17,
      true,
    );
    canvas.drawRRect(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(color, Colors.white, 0.3)!,
            color,
            Color.lerp(color, Colors.black, 0.19)!,
          ],
        ).createShader(rect),
    );

    final inset = rect.deflate(cell * 0.86);
    final plate = RRect.fromRectAndRadius(inset, Radius.circular(cell * 0.28));
    canvas.drawShadow(
      Path()..addRRect(plate),
      Colors.black.withValues(alpha: 0.24),
      cell * 0.12,
      true,
    );
    canvas.drawRRect(
      plate,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFEFA), Color(0xFFF2EBDD), Color(0xFFE2D6C5)],
        ).createShader(inset),
    );
    canvas.drawRRect(
      plate,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.07,
    );
    canvas.drawRRect(
      plate.deflate(cell * 0.11),
      Paint()
        ..color = color.withValues(alpha: 0.56)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.045,
    );
  }

  void _drawRaisedTile(Canvas canvas, Rect rect, Color color, double cell) {
    final radius = Radius.circular(cell * 0.09);
    final shadow = RRect.fromRectAndRadius(
      rect.shift(Offset(0, cell * 0.035)),
      radius,
    );
    canvas.drawRRect(shadow, Paint()..color = const Color(0xFFB6A998));
    final face = rect.shift(Offset(0, -cell * 0.025));
    final faceRRect = RRect.fromRectAndRadius(face, radius);
    canvas.drawRRect(
      faceRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(color, Colors.white, 0.38)!,
            color,
            Color.lerp(color, Colors.black, 0.1)!,
          ],
        ).createShader(face),
    );
    canvas.drawRRect(
      faceRRect,
      Paint()
        ..color = const Color(0xFF988B7B).withValues(alpha: 0.62)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.025,
    );
    canvas.drawLine(
      Offset(face.left + cell * 0.12, face.top + cell * 0.08),
      Offset(face.right - cell * 0.12, face.top + cell * 0.08),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..strokeWidth = cell * 0.025
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawCenter(Canvas canvas, Rect rect, double cell) {
    final outer = RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.16));
    canvas.drawShadow(
      Path()..addRRect(outer),
      Colors.black.withValues(alpha: 0.38),
      cell * 0.2,
      true,
    );
    canvas.drawRRect(
      outer,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF513A5D), Color(0xFF21182C)],
        ).createShader(rect),
    );

    final points = [
      [rect.center, Offset(rect.left, rect.center.dy), rect.topLeft],
      [rect.center, Offset(rect.center.dx, rect.top), rect.topRight],
      [rect.center, Offset(rect.right, rect.center.dy), rect.bottomRight],
      [rect.center, Offset(rect.center.dx, rect.bottom), rect.bottomLeft],
    ];
    for (var side = 0; side < 4; side++) {
      final path =
          Path()
            ..moveTo(points[side][0].dx, points[side][0].dy)
            ..lineTo(points[side][1].dx, points[side][1].dy)
            ..lineTo(points[side][2].dx, points[side][2].dy)
            ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(colors[side], Colors.white, 0.25)!,
              colors[side],
              Color.lerp(colors[side], Colors.black, 0.19)!,
            ],
          ).createShader(rect),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.025,
      );
    }

    canvas.drawCircle(
      rect.center,
      cell * 0.35,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFFE6A0), Color(0xFFBB842C), Color(0xFF5A3719)],
        ).createShader(
          Rect.fromCircle(center: rect.center, radius: cell * 0.35),
        ),
    );
    canvas.drawCircle(
      rect.center,
      cell * 0.28,
      Paint()..color = const Color(0xFF34233F),
    );
    _drawStar(canvas, rect.center, cell * 0.22, const Color(0xFFFFD978));
  }

  void _drawHomeLabels(Canvas canvas, double cell) {
    final labels = [
      (0, Offset(cell * 3, cell * 9.48)),
      (1, Offset(cell * 12, cell * 0.52)),
      (2, Offset(cell * 12, cell * 9.48)),
      (3, Offset(cell * 3, cell * 0.52)),
    ];
    for (final (side, center) in labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: _sideNames[side].toUpperCase(),
          style: TextStyle(
            color: side == 2 ? const Color(0xFF392811) : Colors.white,
            fontSize: cell * 0.29,
            fontWeight: FontWeight.w900,
            letterSpacing: cell * 0.025,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: side == 2 ? 0.08 : 0.42),
                blurRadius: cell * 0.06,
                offset: Offset(0, cell * 0.025),
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
      );
    }
  }

  void _drawSocket(Canvas canvas, Offset center, double radius) {
    canvas.drawCircle(
      center.translate(0, radius * 0.12),
      radius,
      Paint()..color = const Color(0xFF9F9384).withValues(alpha: 0.6),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFCCC1B2), Color(0xFFEFE6DA), Color(0xFFBFB3A4)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawCircle(
      center,
      radius * 0.82,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.08,
    );
  }

  void _drawLegalMarker(Canvas canvas, Offset center, double radius) {
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0xFFFFC83D).withValues(alpha: 0.19),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFFC28C22).withValues(alpha: 0.82)
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.12,
    );
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (var point = 0; point < 10; point++) {
      final distance = point.isEven ? radius : radius * 0.46;
      final angle = -math.pi / 2 + point * math.pi / 5;
      final offset = Offset(
        center.dx + math.cos(angle) * distance,
        center.dy + math.sin(angle) * distance,
      );
      if (point == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    path.close();
    canvas.drawShadow(
      path,
      Colors.black.withValues(alpha: 0.28),
      radius * 0.2,
      true,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _LudoBoardPainter oldDelegate) {
    if (oldDelegate.engine != engine ||
        oldDelegate.engine.dice != engine.dice ||
        oldDelegate.engine.turn != engine.turn ||
        oldDelegate.engine.finished != engine.finished ||
        oldDelegate.engine.winner != engine.winner ||
        oldDelegate._legalMoves.length != _legalMoves.length) {
      return true;
    }
    for (var side = 0; side < engine.playerCount; side++) {
      for (var token = 0; token < 4; token++) {
        if (oldDelegate._tokenSnapshot[side][token] !=
            _tokenSnapshot[side][token]) {
          return true;
        }
      }
    }
    for (var index = 0; index < _legalMoves.length; index++) {
      final before = oldDelegate._legalMoves[index];
      final after = _legalMoves[index];
      if (before.player != after.player ||
          before.token != after.token ||
          before.from != after.from ||
          before.to != after.to) {
        return true;
      }
    }
    return false;
  }
}
