import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engines/checkers_engine.dart';
import '../engines/chess_engine.dart';
import '../engines/ludo_engine.dart';
import '../models/player_experience.dart';
import '../services/lan_game_service.dart';
import '../services/player_experience_service.dart';
import '../widgets/chess_board.dart';
import '../widgets/checkers_board.dart';
import '../widgets/ludo_board.dart';

typedef SoloChessMoveSelector =
    Future<String> Function(Map<String, Object?> request);
typedef SoloCheckersMoveSelector =
    Future<Map<String, Object?>> Function(Map<String, Object?> request);

class GameBoardScreen extends StatefulWidget {
  const GameBoardScreen({
    super.key,
    required this.gameName,
    required this.initialState,
    required this.playerNames,
    this.service,
    this.localPlayerId,
    this.isHost = false,
    this.soloMode = false,
    this.soloDifficulty = 'Medium',
    this.soloMoveSelector,
    this.soloCheckersMoveSelector,
    this.isTournamentMatch = false,
    this.tournamentMatchId,
    this.onTournamentMatchComplete,
    this.playerProfileIds = const {},
    this.currentProfileId,
    this.experienceService,
    this.tournamentId,
    this.tournamentName,
  });

  const GameBoardScreen.local({
    super.key,
    required this.gameName,
    this.experienceService,
    this.currentProfileId,
  }) : initialState = null,
       playerNames = const {'local': 'Local players'},
       service = null,
       localPlayerId = 'local',
       isHost = true,
       soloMode = false,
       soloDifficulty = 'Medium',
       soloMoveSelector = null,
       soloCheckersMoveSelector = null,
       isTournamentMatch = false,
       tournamentMatchId = null,
       onTournamentMatchComplete = null,
       playerProfileIds = const {},
       tournamentId = null,
       tournamentName = null;

  const GameBoardScreen.localMatch({
    super.key,
    required this.gameName,
    required this.initialState,
    required this.playerNames,
    this.playerProfileIds = const {},
    this.experienceService,
    this.currentProfileId,
    this.tournamentId,
    this.tournamentName,
    this.tournamentMatchId,
    this.isTournamentMatch = false,
  }) : service = null,
       localPlayerId = 'local',
       isHost = true,
       soloMode = false,
       soloDifficulty = 'Medium',
       soloMoveSelector = null,
       soloCheckersMoveSelector = null,
       onTournamentMatchComplete = null;

  GameBoardScreen.solo({
    super.key,
    this.gameName = 'Chess',
    required String username,
    required this.soloDifficulty,
    this.experienceService,
    this.currentProfileId,
    this.soloMoveSelector,
    this.soloCheckersMoveSelector,
  }) : initialState = null,
       playerNames = {'human': username, 'computer': 'Computer'},
       service = null,
       localPlayerId = 'human',
       isHost = true,
       soloMode = true,
       isTournamentMatch = false,
       tournamentMatchId = null,
       onTournamentMatchComplete = null,
       playerProfileIds = const {},
       tournamentId = null,
       tournamentName = null;

  final String gameName;
  final Map<String, dynamic>? initialState;
  final Map<String, String> playerNames;
  final LanGameService? service;
  final String? localPlayerId;
  final bool isHost;
  final bool soloMode;
  final String soloDifficulty;
  final SoloChessMoveSelector? soloMoveSelector;
  final SoloCheckersMoveSelector? soloCheckersMoveSelector;
  final bool isTournamentMatch;
  final String? tournamentMatchId;
  final Future<void> Function(String result)? onTournamentMatchComplete;
  final Map<String, String> playerProfileIds;
  final String? currentProfileId;
  final PlayerExperienceService? experienceService;
  final String? tournamentId;
  final String? tournamentName;

  @override
  State<GameBoardScreen> createState() => _GameBoardScreenState();
}

class _GameBoardScreenState extends State<GameBoardScreen> {
  ChessEngine? _chess;
  CheckersEngine? _checkers;
  LudoEngine? _ludo;
  Map<int, String> _sideOwners = {};
  StreamSubscription<Map<String, dynamic>>? _messages;
  String? _selectedSquare;
  String? _lastChessFrom;
  String? _lastChessTo;
  int? _selectedCheckersSquare;
  CheckersMove? _lastCheckersMove;
  bool _checkersMustContinue = false;
  String? _message;
  bool _pendingAction = false;
  bool _cpuThinking = false;
  int _soloGeneration = 0;
  String? _soloResult;
  bool _tournamentResultSent = false;
  String _matchRecordId = 'local-${DateTime.now().microsecondsSinceEpoch}';
  String? _recordedMatchId;
  DateTime _startedAt = DateTime.now();
  int _requestSequence = 0;
  final Set<String> _processedRequests = {};
  final Map<String, int> _ludoAnimationVersions = {};
  int _nextLudoAnimationVersion = 0;

  bool get _localMode => widget.service == null;

  @override
  void initState() {
    super.initState();
    if (widget.initialState != null) {
      _loadSnapshot(widget.initialState!);
    } else {
      _loadDefaultState();
    }
    _messages = widget.service?.messages.listen(_handleNetworkMessage);
    unawaited(_recordCompletedMatch());
  }

  void _loadDefaultState() {
    if (widget.gameName == 'Chess') {
      _chess = ChessEngine();
    } else if (widget.gameName == 'Checkers') {
      _checkers = CheckersEngine();
    } else if (widget.gameName == 'Ludo') {
      _sideOwners = {for (var side = 0; side < 4; side++) side: 'local'};
      _ludo = LudoEngine(playerCount: 4, sideOwners: _sideOwners);
    }
    if (widget.soloMode) {
      _sideOwners = {0: 'human', 1: 'computer'};
    }
  }

  Map<String, dynamic> _map(Object? value) {
    if (value is! Map) throw const FormatException('Invalid game snapshot.');
    return Map<String, dynamic>.from(value);
  }

  Map<int, String> _ownersFrom(Object? value) {
    if (value is! Map) return {};
    return value.map<int, String>((key, owner) {
      final side = int.tryParse(key.toString());
      if (side == null || owner is! String || owner.isEmpty) {
        throw const FormatException('Invalid side owner.');
      }
      return MapEntry(side, owner);
    });
  }

  void _loadSnapshot(Map<String, dynamic> snapshot) {
    final previousLudoTokens =
        _ludo?.tokens.map((tokens) => List<int>.of(tokens)).toList();
    final previousChess = _chess;
    final previousCheckers = _checkers;
    final game = snapshot['game']?.toString() ?? widget.gameName;
    final engine = _map(snapshot['engine']);
    _sideOwners = _ownersFrom(snapshot['sideOwners']);
    if (game == 'Chess') {
      final restored = ChessEngine.fromJson(engine);
      if (previousChess != null &&
          restored.moveHistory.length > previousChess.moveHistory.length) {
        _rememberLastChessMove(previousChess, restored.moveHistory.last);
      }
      _chess = restored;
    } else if (game == 'Checkers') {
      final restored = CheckersEngine.fromJson(engine);
      if (previousCheckers != null) {
        _rememberLastCheckersMove(previousCheckers, restored);
      }
      _checkers = restored;
      final forcedFrom = restored.toJson()['forcedFrom'];
      _checkersMustContinue = forcedFrom is int;
      _selectedCheckersSquare = forcedFrom is int ? forcedFrom : null;
    } else if (game == 'Ludo') {
      _ludo = LudoEngine.fromJson(engine);
      _sideOwners = Map<int, String>.of(_ludo!.sideOwners);
    } else {
      throw const FormatException('Unsupported game snapshot.');
    }
    if (game == 'Ludo') _registerLudoTokenAnimations(previousLudoTokens);
  }

  void _rememberLastCheckersMove(
    CheckersEngine previous,
    CheckersEngine restored,
  ) {
    for (final move in previous.legalMoves()) {
      if (restored.board[move.from] == 0 &&
          restored.board[move.to] != 0 &&
          restored.board[move.to].sign == previous.turn &&
          move.captures.every((square) => restored.board[square] == 0)) {
        _lastCheckersMove = move;
        _checkersMustContinue =
            !restored.finished && restored.turn == previous.turn;
        _selectedCheckersSquare = _checkersMustContinue ? move.to : null;
        return;
      }
    }
  }

  void _rememberLastChessMove(ChessEngine previous, String san) {
    for (final move in previous.detailedLegalMoves) {
      if (move['san'] == san) {
        _setLastChessMove(move);
        return;
      }
    }
  }

  void _setLastChessMove(Map<String, dynamic> move) {
    _lastChessFrom = move['from'] as String?;
    _lastChessTo = move['to'] as String?;
  }

  void _registerLudoTokenAnimations(List<List<int>>? previousTokens) {
    if (previousTokens == null ||
        _ludo == null ||
        widget.experienceService?.settings.animations == false) {
      return;
    }
    for (var side = 0; side < _ludo!.playerCount; side++) {
      for (var token = 0; token < 4; token++) {
        if (side < previousTokens.length &&
            token < previousTokens[side].length &&
            previousTokens[side][token] != _ludo!.tokens[side][token]) {
          final id = LudoBoard.tokenId(side, token);
          _ludoAnimationVersions[id] = ++_nextLudoAnimationVersion;
        }
      }
    }
  }

  void _finishLudoTokenAnimation(String tokenId, int version) {
    if (!mounted || _ludoAnimationVersions[tokenId] != version) return;
    setState(() => _ludoAnimationVersions.remove(tokenId));
  }

  Map<String, dynamic> _snapshot() => {
    'game': widget.gameName,
    'engine': switch (widget.gameName) {
      'Chess' => _chess!.toJson(),
      'Checkers' => _checkers!.toJson(),
      'Ludo' => _ludo!.toJson(),
      _ => throw StateError('Unsupported game.'),
    },
    'sideOwners': {
      for (final entry in _sideOwners.entries) '${entry.key}': entry.value,
    },
  };

  void _handleNetworkMessage(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type'];
    if (type == 'connection_lost') {
      setState(() {
        _pendingAction = false;
        _message = 'Connection Lost';
      });
      return;
    }
    if (type == 'join_result' &&
        event['accepted'] == true &&
        event['snapshot'] is Map) {
      try {
        setState(() {
          _loadSnapshot(_map(event['snapshot']));
          _pendingAction = false;
          _message = 'Match restored from the host snapshot.';
        });
        unawaited(_recordCompletedMatch());
      } on FormatException {
        setState(() => _message = 'The game could not be restored.');
      }
      return;
    }
    if (type == 'game_state' && event['state'] is Map) {
      try {
        setState(() {
          _loadSnapshot(_map(event['state']));
          _pendingAction = false;
          _selectedSquare = null;
          _message = null;
        });
        unawaited(_recordCompletedMatch());
      } on FormatException {
        setState(
          () => _message = 'The game could not be restored. Please rejoin.',
        );
      }
      return;
    }
    if (type == 'game_move_request' && widget.isHost) {
      final action = event['action'];
      if (action is Map) {
        _applyHostRequest(
          event['playerId']?.toString() ?? '',
          Map<String, dynamic>.from(action),
        );
      }
      return;
    }
    if (type == 'action_rejected') {
      setState(() {
        _pendingAction = false;
        _message = 'That move could not be accepted.';
      });
    }
  }

  bool _ownsSide(int side) {
    if (_localMode) return true;
    return _sideOwners[side] == widget.localPlayerId;
  }

  int get _chessSide => _chess!.isWhiteTurn ? 0 : 1;
  int get _checkersSide => _checkers!.turn == 1 ? 0 : 1;

  bool get _canAct {
    if (_pendingAction) return false;
    if (widget.soloMode) {
      if (_cpuThinking || _soloResult != null) return false;
      if (_chess != null) {
        return !_chess!.isGameOver && _chess!.isWhiteTurn;
      }
      if (_checkers != null) {
        return !_checkers!.finished && _checkers!.turn == 1;
      }
      return false;
    }
    if (_chess != null) {
      return !_chess!.isGameOver && _ownsSide(_chessSide);
    }
    if (_checkers != null) {
      return !_checkers!.finished && _ownsSide(_checkersSide);
    }
    if (_ludo != null) {
      return !_ludo!.finished &&
          _ludoAnimationVersions.isEmpty &&
          _ownsSide(_ludo!.turn);
    }
    return false;
  }

  bool get _gameComplete =>
      _soloResult != null ||
      _chess?.isGameOver == true ||
      _checkers?.finished == true ||
      _ludo?.finished == true;

  String? get _resultName {
    if (_soloResult != null) return _soloResult;
    if (_chess != null) {
      if (_chess!.isDraw) return widget.soloMode ? 'Draw!' : 'Draw';
      if (!_chess!.isCheckmate) return null;
      if (widget.soloMode) {
        return _chess!.isWhiteTurn ? 'Computer won!' : 'You won!';
      }
      final winnerSide = _chess!.isWhiteTurn ? 1 : 0;
      return _playerNamesForSide(winnerSide);
    }
    if (_checkers != null) {
      if (!_checkers!.finished) return null;
      if (widget.soloMode) {
        if (_checkers!.result == 'Draw') return 'Draw!';
        return _checkers!.result == 'Red wins' ? 'You won!' : 'Computer won!';
      }
      if (_checkers!.result == 'Draw') return 'Draw';
      return _playerNamesForSide(_checkers!.result == 'Red wins' ? 0 : 1);
    }
    if (_ludo?.winner != null) {
      return _playerNamesForSide(_ludo!.winner!);
    }
    return null;
  }

  String _playerNamesForSide(int side) {
    final playerId = _sideOwners[side] ?? 'local';
    return widget.playerNames[playerId] ?? 'Player ${side + 1}';
  }

  String _sideName(int side) {
    final playerId = _sideOwners[side] ?? 'local';
    final playerName = widget.playerNames[playerId] ?? 'Player ${side + 1}';
    final label =
        widget.gameName == 'Ludo'
            ? const ['Red', 'Green', 'Yellow', 'Blue'][side]
            : widget.gameName == 'Chess'
            ? (side == 0 ? 'White' : 'Black')
            : (side == 0 ? 'Red' : 'Black');
    return '$label • $playerName';
  }

  String _requestId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_requestSequence++}';

  void _submitAction(Map<String, dynamic> action) {
    if (_localMode || widget.isHost) {
      final localLudoOwner =
          _localMode && action['kind'] == 'ludo' && _ludo != null
              ? _sideOwners[_ludo!.turn]
              : null;
      _applyGameAction(
        action,
        actorId: localLudoOwner ?? widget.localPlayerId ?? 'local',
      );
      return;
    }
    try {
      setState(() {
        _pendingAction = true;
        _message = null;
      });
      widget.service!.sendAction({'requestId': _requestId(), ...action});
    } on StateError catch (error) {
      setState(() {
        _pendingAction = false;
        _message = error.message;
      });
    }
  }

  void _applyHostRequest(String playerId, Map<String, dynamic> action) {
    final requestId = action['requestId']?.toString() ?? '';
    if (requestId.isEmpty || !_processedRequests.add(requestId)) {
      widget.service!.rejectAction(
        playerId: playerId,
        requestId: requestId,
        reason: 'Duplicate or invalid action identifier.',
      );
      return;
    }
    if (_processedRequests.length > 512) {
      _processedRequests.remove(_processedRequests.first);
    }
    final side = _activeSideForAction(action);
    if (side == null || _sideOwners[side] != playerId) {
      widget.service!.rejectAction(
        playerId: playerId,
        requestId: requestId,
        reason: 'This device is not assigned to the active side.',
      );
      return;
    }
    if (!_applyGameAction(action, broadcast: false, actorId: playerId)) {
      widget.service!.rejectAction(
        playerId: playerId,
        requestId: requestId,
        reason: 'That move is not legal in the current game state.',
      );
      return;
    }
    widget.service!.broadcastState(_snapshot());
  }

  int? _activeSideForAction(Map<String, dynamic> action) {
    switch (action['kind']) {
      case 'chess':
        return _chessSide;
      case 'checkers':
        return _checkersSide;
      case 'ludo':
        return _ludo?.turn;
    }
    return null;
  }

  bool _applyGameAction(
    Map<String, dynamic> action, {
    bool broadcast = true,
    String? actorId,
  }) {
    var changed = false;
    final previousLudoTokens =
        _ludo?.tokens.map((tokens) => List<int>.of(tokens)).toList();
    try {
      switch (action['kind']) {
        case 'chess':
          final san = action['san'];
          if (san is String && _chess != null) {
            final before = _chess!;
            Map<String, dynamic>? acceptedMove;
            for (final move in before.detailedLegalMoves) {
              if (move['san'] == san) {
                acceptedMove = move;
                break;
              }
            }
            changed = before.playSan(san);
            if (changed && acceptedMove != null) {
              _setLastChessMove(acceptedMove);
            }
          }
        case 'checkers':
          final from = action['from'];
          final to = action['to'];
          final captures = action['captures'];
          if (_checkers != null &&
              from is int &&
              from >= 0 &&
              from < _checkers!.board.length &&
              to is int &&
              to >= 0 &&
              to < _checkers!.board.length &&
              captures is List) {
            final engine = _checkers!;
            final move = CheckersMove(
              from,
              to,
              captures: captures.whereType<int>().toList(),
            );
            final beforeTurn = engine.turn;
            changed = engine.play(move);
            if (changed) {
              _lastCheckersMove = move;
              _checkersMustContinue =
                  !engine.finished && engine.turn == beforeTurn;
            }
          }
        case 'ludo':
          changed = _ludo!.applyOwnedAction(
            playerId: actorId ?? '',
            action: action,
          );
      }
      if (!changed) {
        if (action['kind'] == 'ludo' && mounted) {
          setState(() => _message = 'That roll or move is not available now.');
        }
        return false;
      }
      final startComputerMove =
          widget.soloMode &&
          ((_chess != null &&
                  action['kind'] == 'chess' &&
                  !_chess!.isGameOver &&
                  !_chess!.isWhiteTurn) ||
              (_checkers != null &&
                  action['kind'] == 'checkers' &&
                  !_checkers!.finished &&
                  _checkers!.turn == -1));
      if (mounted) {
        setState(() {
          _registerLudoTokenAnimations(previousLudoTokens);
          _pendingAction = false;
          _selectedSquare = null;
          _selectedCheckersSquare =
              action['kind'] == 'checkers' && _checkersMustContinue
                  ? _lastCheckersMove?.to
                  : null;
          _message = null;
        });
      }
      if (widget.experienceService?.settings.vibration == true &&
          actorId != 'computer') {
        unawaited(HapticFeedback.lightImpact());
      }
      unawaited(_recordCompletedMatch());
      if (widget.isTournamentMatch &&
          widget.isHost &&
          !_tournamentResultSent &&
          _gameComplete &&
          _resultName != null &&
          widget.onTournamentMatchComplete != null) {
        _tournamentResultSent = true;
        unawaited(widget.onTournamentMatchComplete!(_resultName!));
      }
      if (startComputerMove) unawaited(_runComputerMove());
      if (broadcast && widget.isHost && !_localMode) {
        widget.service!.broadcastState(_snapshot());
      }
      return true;
    } on StateError catch (error) {
      if (mounted) setState(() => _message = error.message);
      return false;
    }
  }

  void _playChessSquare(String square) {
    if (!_canAct) return;
    final selected = _selectedSquare;
    if (selected == null) {
      final canStart = _chess!.detailedLegalMoves.any(
        (move) => move['from'] == square,
      );
      if (canStart) setState(() => _selectedSquare = square);
      return;
    }
    final matching =
        _chess!.detailedLegalMoves
            .where((move) => move['from'] == selected && move['to'] == square)
            .toList();
    if (matching.isNotEmpty) {
      final move = matching.firstWhere(
        (candidate) => (candidate['san'] as String).contains('=Q'),
        orElse: () => matching.first,
      );
      _submitAction({'kind': 'chess', 'san': move['san']});
    } else {
      setState(() => _selectedSquare = null);
    }
  }

  Future<void> _runComputerMove() async {
    final chessTurn =
        _chess != null && !_chess!.isGameOver && !_chess!.isWhiteTurn;
    final checkersTurn =
        _checkers != null && !_checkers!.finished && _checkers!.turn == -1;
    if (!widget.soloMode ||
        !mounted ||
        _cpuThinking ||
        _soloResult != null ||
        (!chessTurn && !checkersTurn)) {
      return;
    }

    final generation = ++_soloGeneration;
    final engineState = _chess?.toJson() ?? _checkers!.toJson();
    final request = <String, Object?>{
      'engine': engineState,
      'difficulty': widget.soloDifficulty,
      'seed':
          _chess?.moveHistory.length ??
          (_checkers!.toJson()['pliesWithoutProgress'] as int),
    };
    setState(() {
      _cpuThinking = true;
      _message = null;
    });

    try {
      if (_chess != null) {
        final selector = widget.soloMoveSelector;
        final san =
            selector == null
                ? await compute(chooseChessComputerMove, request)
                : await selector(request);
        if (!mounted || generation != _soloGeneration) return;
        if (_chess!.isGameOver || _chess!.isWhiteTurn) {
          setState(() => _cpuThinking = false);
          return;
        }
        if (!_chess!.detailedLegalMoves.any((move) => move['san'] == san)) {
          throw StateError('The computer selected an illegal move.');
        }

        setState(() => _cpuThinking = false);
        if (!_applyGameAction({
          'kind': 'chess',
          'san': san,
        }, actorId: 'computer')) {
          throw StateError('The computer move could not be applied.');
        }
      } else {
        final selector = widget.soloCheckersMoveSelector;
        final move =
            selector == null
                ? await compute(chooseCheckersComputerMove, request)
                : await selector(request);
        if (!mounted || generation != _soloGeneration) return;
        if (_checkers == null || _checkers!.finished || _checkers!.turn != -1) {
          setState(() => _cpuThinking = false);
          return;
        }

        final from = move['from'];
        final to = move['to'];
        final captures = move['captures'];
        if (from is! int ||
            to is! int ||
            captures is! List ||
            captures.any((capture) => capture is! int)) {
          throw const FormatException('The computer returned an invalid move.');
        }
        final captureSquares = List<int>.from(captures);
        final legal = _checkers!.legalMoves().any(
          (candidate) =>
              candidate.from == from &&
              candidate.to == to &&
              candidate.captures.length == captureSquares.length &&
              candidate.captures.indexed.every(
                (entry) => entry.$2 == captureSquares[entry.$1],
              ),
        );
        if (!legal) throw StateError('The computer selected an illegal move.');

        setState(() => _cpuThinking = false);
        if (!_applyGameAction({
          'kind': 'checkers',
          'from': from,
          'to': to,
          'captures': captureSquares,
        }, actorId: 'computer')) {
          throw StateError('The computer move could not be applied.');
        }
      }
    } catch (error) {
      if (mounted && generation == _soloGeneration) {
        setState(() {
          _cpuThinking = false;
          _message = 'Computer could not complete its move: $error';
        });
      }
    }
  }

  Future<void> _recordCompletedMatch() async {
    final service = widget.experienceService;
    final result = _resultName;
    if (service == null ||
        !_gameComplete ||
        result == null ||
        _recordedMatchId == _matchRecordId) {
      return;
    }

    final runtimeIds = _sideOwners.values.toSet();
    if (runtimeIds.length < 2) return;
    final participants = <ExperienceParticipant>[];
    final identityByRuntimeId = <String, String>{};
    for (final runtimeId in runtimeIds) {
      final isComputer = runtimeId == 'computer';
      final profileId = _profileIdFor(runtimeId);
      if (profileId == null) return;
      final name = widget.playerNames[runtimeId] ?? runtimeId;
      identityByRuntimeId[runtimeId] = profileId;
      participants.add(
        ExperienceParticipant(
          id: profileId,
          username: name,
          isComputer: isComputer,
        ),
      );
    }
    if (participants.map((player) => player.id).toSet().length !=
        participants.length) {
      return;
    }
    final winnerRuntimeId = _winnerRuntimeId();
    final winnerId =
        winnerRuntimeId == null ? null : identityByRuntimeId[winnerRuntimeId];
    if (winnerRuntimeId != null && winnerId == null) return;
    final mode =
        widget.soloMode
            ? 'solo'
            : widget.isTournamentMatch
            ? 'tournament'
            : widget.service == null
            ? 'same_phone'
            : 'lan';
    final matchId =
        widget.service != null
            ? 'lan:${widget.service!.roomId}:${widget.tournamentMatchId ?? 'game'}'
            : widget.isTournamentMatch &&
                widget.tournamentId != null &&
                widget.tournamentMatchId != null
            ? 'tournament:${widget.tournamentId}:${widget.tournamentMatchId}'
            : _matchRecordId;

    _recordedMatchId = _matchRecordId;
    try {
      final unlocked = await service.recordMatch(
        MatchRecord(
          id: matchId,
          game: widget.gameName,
          mode: mode,
          participants: participants,
          startedAt: _startedAt,
          finishedAt: DateTime.now(),
          result: result,
          winnerId: winnerId,
          tournamentId: widget.isTournamentMatch ? widget.tournamentId : null,
          tournamentName:
              widget.isTournamentMatch ? widget.tournamentName : null,
        ),
      );
      if (unlocked.isNotEmpty &&
          mounted &&
          (widget.experienceService?.settings.achievementNotifications ??
              true)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Achievement unlocked: ${unlocked.map((item) => item.title).join(', ')}',
            ),
          ),
        );
      }
    } catch (error) {
      _recordedMatchId = null;
      if (mounted) {
        setState(() => _message = 'Could not save match result: $error');
      }
    }
  }

  String? _profileIdFor(String runtimeId) {
    if (runtimeId == 'computer')
      return 'computer:${widget.gameName.toLowerCase()}';
    if (runtimeId == widget.localPlayerId ||
        widget.soloMode && runtimeId == 'human') {
      return widget.currentProfileId;
    }
    final profileId = widget.playerProfileIds[runtimeId];
    if (profileId != null) return profileId;
    if (widget.service != null) {
      final roomId = widget.service!.roomId;
      if (roomId != null) return 'lan:$roomId:$runtimeId';
    }
    return null;
  }

  String? _winnerRuntimeId() {
    if (_soloResult != null) {
      if (_soloResult == 'Draw!') return null;
      return _soloResult == 'You won!' ? 'human' : 'computer';
    }
    if (_chess != null) {
      if (_chess!.isDraw) return null;
      if (!_chess!.isCheckmate) return null;
      return _sideOwners[_chess!.isWhiteTurn ? 1 : 0];
    }
    if (_checkers != null) {
      if (!_checkers!.finished || _checkers!.result == 'Draw') return null;
      return _sideOwners[_checkers!.result == 'Red wins' ? 0 : 1];
    }
    final winner = _ludo?.winner;
    return winner == null ? null : _sideOwners[winner];
  }

  void _closeCompletedGame() {
    final result =
        widget.isTournamentMatch && widget.service != null ? null : _resultName;
    Navigator.of(context).pop(result);
  }

  String get _completedGameButtonLabel {
    if (widget.isTournamentMatch && widget.service != null) {
      return 'Return to tournament';
    }
    return _resultName == 'Draw'
        ? 'Record draw'
        : 'Record ${_resultName ?? 'result'}';
  }

  Future<void> _restartSoloGame() async {
    if (!widget.soloMode) return;
    if (widget.experienceService?.settings.confirmBeforeRestart == true) {
      final restart = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: const Text('Restart this match?'),
              content: const Text(
                'The current match will end without being added to your history.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Continue playing'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Restart'),
                ),
              ],
            ),
      );
      if (restart != true || !mounted) return;
    }
    _soloGeneration++;
    setState(() {
      if (widget.gameName == 'Chess') {
        _chess = ChessEngine();
      } else {
        _checkers = CheckersEngine();
      }
      _selectedSquare = null;
      _selectedCheckersSquare = null;
      _lastCheckersMove = null;
      _checkersMustContinue = false;
      _lastChessFrom = null;
      _lastChessTo = null;
      _cpuThinking = false;
      _soloResult = null;
      _message = null;
      _matchRecordId = 'local-${DateTime.now().microsecondsSinceEpoch}';
      _recordedMatchId = null;
      _startedAt = DateTime.now();
    });
  }

  Future<void> _confirmSoloResignation() async {
    final resign = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Resign this match?'),
            content: const Text('This will count as a win for the computer.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep playing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Resign'),
              ),
            ],
          ),
    );
    if (resign == true && mounted) {
      _soloGeneration++;
      setState(() {
        _soloResult = 'Computer won!';
        _cpuThinking = false;
        _message = null;
      });
      unawaited(_recordCompletedMatch());
    }
  }

  void _playCheckersSquare(int square) {
    if (!_canAct) return;
    final engine = _checkers!;
    final legalMoves = engine.legalMoves();
    final selected = _selectedCheckersSquare;
    if (selected == null) {
      final canStart = legalMoves.any((move) => move.from == square);
      if (canStart) setState(() => _selectedCheckersSquare = square);
      return;
    }
    final move = legalMoves.where(
      (candidate) => candidate.from == selected && candidate.to == square,
    );
    if (move.isNotEmpty) {
      _submitAction({
        'kind': 'checkers',
        'from': move.first.from,
        'to': move.first.to,
        'captures': move.first.captures,
      });
    } else {
      final forcedChain =
          legalMoves.isNotEmpty &&
          legalMoves.every(
            (candidate) =>
                candidate.from == selected && candidate.captures.isNotEmpty,
          );
      setState(() => _selectedCheckersSquare = forcedChain ? selected : null);
    }
  }

  String _turnMessage() {
    if (widget.soloMode && _soloResult != null) return _soloResult!;
    if (_chess != null) {
      if (_chess!.isCheckmate) {
        return widget.soloMode ? _resultName! : 'Checkmate';
      }
      if (_chess!.isDraw) return widget.soloMode ? 'Draw!' : 'Draw';
      if (widget.soloMode && _cpuThinking) return 'Computer thinking…';
      if (widget.soloMode) {
        return _chess!.isWhiteTurn
            ? 'Your turn • White'
            : 'Computer to move • Black';
      }
      return '${_sideName(_chessSide)} to move${_chess!.game.in_check ? ' • Check' : ''}';
    }
    if (_checkers != null) {
      if (_checkers!.finished) {
        return widget.soloMode ? _resultName! : _checkers!.result;
      }
      if (widget.soloMode && _cpuThinking) return 'Computer thinking…';
      if (widget.soloMode) {
        if (_checkers!.turn == 1) {
          return _checkersMustContinue
              ? 'Your turn • Red • Continue capture'
              : 'Your turn • Red';
        }
        return _checkersMustContinue
            ? 'Computer thinking… • Continue capture'
            : 'Computer to move • Black';
      }
      return _checkersMustContinue
          ? '${_sideName(_checkersSide)} • Continue capture'
          : '${_sideName(_checkersSide)} to move';
    }
    final engine = _ludo!;
    return engine.finished
        ? '${_sideName(engine.winner!)} wins'
        : '${_sideName(engine.turn)} • ${engine.dice == null ? 'roll the dice' : 'rolled ${engine.dice}'}';
  }

  Future<void> _reconnect() async {
    setState(() {
      _pendingAction = true;
      _message = 'Reconnecting to the host…';
    });
    try {
      final restored = await widget.service!.reconnect();
      if (mounted && !restored) {
        setState(
          () =>
              _message =
                  widget.service!.lastJoinError ??
                  'The game could not be restored.',
        );
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) setState(() => _pendingAction = false);
    }
  }

  @override
  void dispose() {
    unawaited(_messages?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.soloMode
            ? '${widget.gameName} • Solo Play • ${widget.soloDifficulty}'
            : '${widget.gameName}${_localMode ? ' • Same phone' : ''}',
      ),
      actions: [
        if (widget.soloMode)
          IconButton(
            tooltip: 'Restart match',
            onPressed: _restartSoloGame,
            icon: const Icon(Icons.refresh_rounded),
          ),
      ],
    ),
    body: SafeArea(
      child:
          _ludo != null
              ? _ludoScreen()
              : _chess != null
              ? _chessScreen()
              : _checkers != null
              ? _checkersScreen()
              : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.flag, color: Color(0xFFFFC83D)),
                      title: Text(_turnMessage()),
                      subtitle: Text(
                        _localMode
                            ? 'Pass the device to the active side.'
                            : 'Waiting for the host to confirm.',
                      ),
                    ),
                  ),
                  if (widget.service != null &&
                      !widget.isHost &&
                      !widget.service!.isClientConnected &&
                      widget.service!.canReconnect)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: OutlinedButton.icon(
                        onPressed: _pendingAction ? null : _reconnect,
                        icon: const Icon(Icons.wifi_find),
                        label: const Text('Reconnect and restore match'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _message!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.orangeAccent),
                      ),
                    ),
                  if (_gameComplete)
                    FilledButton.icon(
                      onPressed:
                          () =>
                              widget.isTournamentMatch
                                  ? Navigator.of(context).pop()
                                  : Navigator.of(context).pop(_resultName),
                      icon: const Icon(Icons.emoji_events),
                      label: Text(
                        widget.isTournamentMatch
                            ? 'Return to tournament'
                            : _resultName == 'Draw'
                            ? 'Record draw'
                            : 'Record ${_resultName ?? 'result'}',
                      ),
                    ),
                ],
              ),
    ),
  );

  Map<String, String> _chessPieces() {
    final rows = _chess!.fen.split(' ')[0].split('/');
    final pieces = <String, String>{};
    for (var row = 0; row < 8; row++) {
      var file = 0;
      for (final item in rows[row].split('')) {
        final empty = int.tryParse(item);
        if (empty != null) {
          file += empty;
        } else {
          pieces['${String.fromCharCode(97 + file)}${8 - row}'] = item;
          file++;
        }
      }
    }
    return pieces;
  }

  Widget _chessScreen() => LayoutBuilder(
    builder: (context, constraints) {
      final isWide = constraints.maxWidth > constraints.maxHeight * 1.15;
      if (isWide) {
        final horizontalPadding = constraints.maxWidth < 620 ? 8.0 : 16.0;
        final panelWidth =
            constraints.maxWidth < 620
                ? constraints.maxWidth * 0.37
                : math.min(340.0, constraints.maxWidth * 0.29);
        final boardSize = math.max(
          0.0,
          math.min(
            constraints.maxHeight - 20,
            constraints.maxWidth - horizontalPadding * 2 - panelWidth - 16,
          ),
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Center(
                  child: SizedBox.square(
                    dimension: boardSize,
                    child: _chessBoard(),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: panelWidth,
                child: SingleChildScrollView(child: _chessPanel()),
              ),
            ],
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _chessPlayerCard(1),
            const SizedBox(height: 4),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth - 16,
                    maxHeight: constraints.maxHeight,
                  ),
                  child: _chessBoard(),
                ),
              ),
            ),
            const SizedBox(height: 4),
            _chessPlayerCard(0),
            const SizedBox(height: 4),
            _chessFooter(),
          ],
        ),
      );
    },
  );

  Widget _chessPanel() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _chessPlayerCard(1),
      const SizedBox(height: 8),
      _chessPlayerCard(0),
      const SizedBox(height: 8),
      _chessTurnCard(),
      _chessActions(),
    ],
  );

  Widget _chessFooter() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [_chessTurnCard(), _chessActions()],
  );

  Widget _chessPlayerCard(int side) {
    final white = side == 0;
    final active = !_gameComplete && _chessSide == side;
    final pieces = _chessPieces();
    final captured = _capturedChessPieces(pieces, white);
    final playerName =
        widget.soloMode
            ? (white ? widget.playerNames['human'] : 'Computer') ?? 'Player'
            : _playerNamesForSide(side);
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFF211A2B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(
          color:
              active
                  ? const Color(0xFFFFD978)
                  : const Color(0xFF59476B).withValues(alpha: 0.75),
          width: active ? 1.7 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 23,
              height: 23,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient:
                    white
                        ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFFFF8E9), Color(0xFFB7A58A)],
                        )
                        : const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF51475B), Color(0xFF17141B)],
                        ),
                border: Border.all(
                  color:
                      white ? const Color(0xFFFFD978) : const Color(0xFFB9A8C9),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 3,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                white ? Icons.circle : Icons.circle_outlined,
                size: 12,
                color: white ? const Color(0xFF4A3C2C) : Colors.white70,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${white ? 'White' : 'Black'} • $playerName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (captured.isNotEmpty)
                    Text(
                      'Captured  ${captured.join(' ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFD8CBB7),
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            if (active)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFD978),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFFD978).withValues(alpha: 0.26),
                      blurRadius: 7,
                    ),
                  ],
                ),
                child: Text(
                  widget.soloMode
                      ? (side == 0
                          ? 'YOUR TURN'
                          : _cpuThinking
                          ? 'THINKING'
                          : 'COMPUTER')
                      : _chess!.game.in_check
                      ? 'CHECK'
                      : 'TO MOVE',
                  style: const TextStyle(
                    color: Color(0xFF2C2233),
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<String> _capturedChessPieces(Map<String, String> pieces, bool white) {
    const startingCounts = {'q': 1, 'r': 2, 'b': 2, 'n': 2, 'p': 8};
    const pieceOrder = ['q', 'r', 'b', 'n', 'p'];
    final captured = <String>[];
    for (final type in pieceOrder) {
      final initialCount = startingCounts[type]!;
      final remaining =
          pieces.values
              .where(
                (piece) =>
                    piece.toLowerCase() == type &&
                    (piece == piece.toUpperCase()) != white,
              )
              .length;
      final glyph = switch (type) {
        'q' => white ? '♛' : '♕',
        'r' => white ? '♜' : '♖',
        'b' => white ? '♝' : '♗',
        'n' => white ? '♞' : '♘',
        _ => white ? '♟' : '♙',
      };
      for (var index = remaining; index < initialCount; index++) {
        captured.add(glyph);
      }
    }
    return captured;
  }

  Widget _chessTurnCard() => Card(
    margin: EdgeInsets.zero,
    color: const Color(0xFF211A2B),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.flag_rounded, color: Color(0xFFFFC83D), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _turnMessage(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                Text(
                  widget.soloMode
                      ? 'Solo Play • ${widget.soloDifficulty}'
                      : _localMode
                      ? 'Same-phone game'
                      : 'Waiting for the host to confirm.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFC9BDD5),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _chessActions() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
    runSpacing: 2,
    children: [
      TextButton.icon(
        onPressed: _showChessMoveHistory,
        icon: const Icon(Icons.history, size: 18),
        label: const Text('Move history'),
      ),
      if (widget.soloMode && !_gameComplete)
        TextButton.icon(
          onPressed: _confirmSoloResignation,
          icon: const Icon(Icons.flag_outlined, size: 18),
          label: const Text('Resign'),
        ),
      if (widget.soloMode)
        TextButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.exit_to_app, size: 18),
          label: const Text('Exit'),
        ),
      if (widget.soloMode &&
          !_gameComplete &&
          !_cpuThinking &&
          _chess != null &&
          !_chess!.isWhiteTurn)
        TextButton.icon(
          onPressed: () => unawaited(_runComputerMove()),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Retry computer'),
        ),
      if (_isDisconnectedClient)
        TextButton.icon(
          onPressed: _pendingAction ? null : _reconnect,
          icon: const Icon(Icons.wifi_find, size: 18),
          label: const Text('Reconnect'),
        ),
      if (widget.soloMode && _gameComplete)
        FilledButton.icon(
          onPressed: _restartSoloGame,
          icon: const Icon(Icons.replay, size: 18),
          label: const Text('Play again'),
        )
      else if (_gameComplete)
        FilledButton.icon(
          onPressed: _closeCompletedGame,
          icon: const Icon(Icons.emoji_events, size: 18),
          label: Text(_completedGameButtonLabel),
        ),
      if (_message != null)
        Text(
          _message!,
          style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
        ),
    ],
  );

  void _showChessMoveHistory() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF211A2B),
      showDragHandle: true,
      builder:
          (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Move history',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _chess!.moveHistory.isEmpty
                        ? 'No moves yet.'
                        : _chess!.moveHistory.join('  '),
                    style: const TextStyle(color: Color(0xFFE2D7E9)),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _chessBoard() {
    final pieces = _chessPieces();
    final legalTargets =
        _chess!.detailedLegalMoves
            .where((move) => move['from'] == _selectedSquare)
            .map((move) => move['to'] as String)
            .toSet();
    String? checkedKingSquare;
    if (_chess!.game.in_check) {
      final checkedKing = _chess!.isWhiteTurn ? 'K' : 'k';
      for (final entry in pieces.entries) {
        if (entry.value == checkedKing) {
          checkedKingSquare = entry.key;
          break;
        }
      }
    }
    return ChessBoard(
      pieces: pieces,
      selectedSquare: _selectedSquare,
      legalTargets: legalTargets,
      lastMoveFrom: _lastChessFrom,
      lastMoveTo: _lastChessTo,
      checkedKingSquare: checkedKingSquare,
      onSquareTap: _canAct ? _playChessSquare : (_) {},
      animationsEnabled: widget.experienceService?.settings.animations ?? true,
    );
  }

  Widget _checkersScreen() => LayoutBuilder(
    builder: (context, constraints) {
      final isWide = constraints.maxWidth > constraints.maxHeight * 1.15;
      if (isWide) {
        final horizontalPadding = constraints.maxWidth < 620 ? 8.0 : 16.0;
        final panelWidth =
            constraints.maxWidth < 620
                ? constraints.maxWidth * 0.37
                : math.min(340.0, constraints.maxWidth * 0.29);
        final boardSize = math.max(
          0.0,
          math.min(
            constraints.maxHeight - 20,
            constraints.maxWidth - horizontalPadding * 2 - panelWidth - 16,
          ),
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Center(
                  child: SizedBox.square(
                    dimension: boardSize,
                    child: _checkersBoard(),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: panelWidth,
                child: SingleChildScrollView(child: _checkersPanel()),
              ),
            ],
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _checkersPlayerCard(-1),
            const SizedBox(height: 4),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth - 16,
                    maxHeight: constraints.maxHeight,
                  ),
                  child: _checkersBoard(),
                ),
              ),
            ),
            const SizedBox(height: 4),
            _checkersPlayerCard(1),
            const SizedBox(height: 4),
            _checkersFooter(),
          ],
        ),
      );
    },
  );

  Widget _checkersPanel() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _checkersPlayerCard(-1),
      const SizedBox(height: 8),
      _checkersPlayerCard(1),
      const SizedBox(height: 8),
      _checkersStatusCard(),
      _checkersActions(),
    ],
  );

  Widget _checkersFooter() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [_checkersStatusCard(), _checkersActions()],
  );

  Widget _checkersPlayerCard(int side) {
    final red = side == 1;
    final active = !_checkers!.finished && _checkers!.turn == side;
    final opposingPieces =
        _checkers!.board.where((piece) => red ? piece < 0 : piece > 0).length;
    final captured = math.max(0, 12 - opposingPieces);
    final pieceColor = red ? const Color(0xFFC84550) : const Color(0xFF29252F);

    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFF211A2B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(
          color:
              active
                  ? const Color(0xFFFFD978)
                  : const Color(0xFF59476B).withValues(alpha: 0.75),
          width: active ? 1.7 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 23,
              height: 23,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(pieceColor, Colors.white, 0.28)!,
                    pieceColor,
                    Color.lerp(pieceColor, Colors.black, 0.3)!,
                  ],
                ),
                border: Border.all(
                  color:
                      red ? const Color(0xFFFFAAA0) : const Color(0xFFB7A7C9),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 3,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _sideName(red ? 0 : 1),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Captured $captured',
                    style: const TextStyle(
                      color: Color(0xFFD8CBB7),
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            if (active)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFD978),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFFD978).withValues(alpha: 0.26),
                      blurRadius: 7,
                    ),
                  ],
                ),
                child: Text(
                  widget.soloMode
                      ? (red
                          ? _checkersMustContinue
                              ? 'CHAIN'
                              : 'YOUR TURN'
                          : _cpuThinking
                          ? 'THINKING'
                          : 'COMPUTER')
                      : _checkersMustContinue
                      ? 'CHAIN'
                      : 'TO MOVE',
                  style: const TextStyle(
                    color: Color(0xFF2C2233),
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _checkersStatusCard() => Card(
    margin: EdgeInsets.zero,
    color: const Color(0xFF211A2B),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.flag_rounded, color: Color(0xFFFFC83D), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _turnMessage(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                Text(
                  widget.soloMode
                      ? 'Solo Play • ${widget.soloDifficulty}'
                      : _localMode
                      ? 'Same-phone game'
                      : 'Waiting for the host to confirm.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFC9BDD5),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _checkersActions() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
    runSpacing: 2,
    children: [
      if (_isDisconnectedClient)
        TextButton.icon(
          onPressed: _pendingAction ? null : _reconnect,
          icon: const Icon(Icons.wifi_find, size: 18),
          label: const Text('Reconnect'),
        ),
      if (widget.soloMode && !_gameComplete)
        TextButton.icon(
          onPressed: _confirmSoloResignation,
          icon: const Icon(Icons.flag_outlined, size: 18),
          label: const Text('Resign'),
        ),
      if (widget.soloMode)
        TextButton.icon(
          onPressed: () {
            _soloGeneration++;
            Navigator.of(context).pop();
          },
          icon: const Icon(Icons.exit_to_app, size: 18),
          label: const Text('Exit'),
        ),
      if (widget.soloMode &&
          !_gameComplete &&
          !_cpuThinking &&
          _checkers != null &&
          _checkers!.turn == -1)
        TextButton.icon(
          onPressed: () => unawaited(_runComputerMove()),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Retry computer'),
        ),
      if (widget.soloMode && _gameComplete)
        FilledButton.icon(
          onPressed: _restartSoloGame,
          icon: const Icon(Icons.replay, size: 18),
          label: const Text('Play again'),
        )
      else if (_gameComplete)
        FilledButton.icon(
          onPressed: _closeCompletedGame,
          icon: const Icon(Icons.emoji_events, size: 18),
          label: Text(_completedGameButtonLabel),
        ),
      if (_message != null)
        Text(
          _message!,
          style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
        ),
    ],
  );

  Widget _checkersBoard() {
    final engine = _checkers!;
    return CheckersBoard(
      board: List<int>.of(engine.board),
      legalMoves: engine.legalMoves(),
      selectedSquare: _selectedCheckersSquare,
      lastMove: _lastCheckersMove,
      interactive: _canAct,
      onSquareTap: _playCheckersSquare,
      animationsEnabled: widget.experienceService?.settings.animations ?? true,
    );
  }

  Widget _ludoScreen() => LayoutBuilder(
    builder: (context, constraints) {
      final isWide = constraints.maxWidth > constraints.maxHeight * 1.15;
      if (isWide) {
        final horizontalPadding = constraints.maxWidth < 620 ? 8.0 : 16.0;
        final panelWidth =
            constraints.maxWidth < 620
                ? constraints.maxWidth * 0.37
                : math.min(320.0, constraints.maxWidth * 0.29);
        final availableWidth =
            constraints.maxWidth - horizontalPadding * 2 - panelWidth - 12;
        final boardSize = math.max(
          0.0,
          math.min(availableWidth, constraints.maxHeight - 16),
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Center(
                  child: SizedBox.square(
                    dimension: boardSize,
                    child: _ludoBoard(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: panelWidth,
                child: SingleChildScrollView(child: _ludoPanel()),
              ),
            ],
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ludoStatusCard(),
            const SizedBox(height: 6),
            _ludoScoreSummary(),
            const SizedBox(height: 4),
            Expanded(
              child: Center(
                child: AspectRatio(aspectRatio: 1, child: _ludoBoard()),
              ),
            ),
            _ludoControls(),
            if (_isDisconnectedClient)
              OutlinedButton.icon(
                onPressed: _pendingAction ? null : _reconnect,
                icon: const Icon(Icons.wifi_find),
                label: const Text('Reconnect and restore match'),
              ),
            if (_message != null) _ludoMessage(),
            if (_gameComplete) _ludoResultButton(),
          ],
        ),
      );
    },
  );

  bool get _isDisconnectedClient =>
      widget.service != null &&
      !widget.isHost &&
      !widget.service!.isClientConnected &&
      widget.service!.canReconnect;

  Widget _ludoPanel() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _ludoStatusCard(),
      const SizedBox(height: 8),
      _ludoScoreSummary(),
      const SizedBox(height: 12),
      _ludoControls(),
      if (_isDisconnectedClient)
        OutlinedButton.icon(
          onPressed: _pendingAction ? null : _reconnect,
          icon: const Icon(Icons.wifi_find),
          label: const Text('Reconnect and restore match'),
        ),
      if (_message != null) _ludoMessage(),
      if (_gameComplete) _ludoResultButton(),
    ],
  );

  Widget _ludoStatusCard() {
    final subtitle =
        _localMode
            ? 'Pass the device to the active side.'
            : 'Waiting for the host to confirm.';
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFF211A2B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: const Color(0xFFB88A28).withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            const Icon(Icons.flag_rounded, color: Color(0xFFFFC83D), size: 25),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _turnMessage(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFC9BDD5),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ludoScoreSummary() => LayoutBuilder(
    builder: (context, constraints) {
      final itemWidth = math.max(0.0, (constraints.maxWidth - 8) / 2);
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (var side = 0; side < _ludo!.playerCount; side++)
            SizedBox(
              width: itemWidth,
              height: 32,
              child: Tooltip(
                message: _sideName(side),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF282132),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF59476B).withValues(alpha: 0.9),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color:
                                const [
                                  Color(0xFFD84343),
                                  Color(0xFF37A86B),
                                  Color(0xFFF0C13E),
                                  Color(0xFF5280D8),
                                ][side],
                            shape: BoxShape.circle,
                            boxShadow: const [
                              BoxShadow(color: Colors.black45, blurRadius: 2),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _sideName(side),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${_ludo!.tokens[side].where((position) => position == 57).length}/4',
                          style: const TextStyle(
                            color: Color(0xFFFFD978),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _ludoControls() {
    final engine = _ludo!;
    final legalMoves = engine.legalMoves();
    final canRoll = _canAct && engine.dice == null && !engine.finished;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            LudoDice(
              value: engine.dice ?? engine.lastRoll,
              enabled: canRoll,
              onTap: () => _submitAction({'kind': 'ludo', 'action': 'roll'}),
              animationsEnabled:
                  widget.experienceService?.settings.animations ?? true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child:
                  engine.dice == null
                      ? FilledButton.icon(
                        onPressed:
                            canRoll
                                ? () => _submitAction({
                                  'kind': 'ludo',
                                  'action': 'roll',
                                })
                                : null,
                        icon: const Icon(Icons.casino_outlined),
                        label: Text(
                          _canAct
                              ? 'Roll dice'
                              : 'Waiting for ${_sideName(engine.turn)}',
                        ),
                      )
                      : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          _canAct
                              ? 'Tap a highlighted token'
                              : 'Waiting for ${_sideName(engine.turn)}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFE7DCEC),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
            ),
          ],
        ),
        if (engine.dice != null && legalMoves.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final move in legalMoves)
                FilledButton(
                  onPressed: _canAct ? () => _playLudoMove(move) : null,
                  child: Text('Move token ${move.token + 1}'),
                ),
            ],
          ),
        ] else if (engine.dice != null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'No legal moves. Passing to the next side.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
      ],
    );
  }

  Widget _ludoBoard() => LudoBoard(
    engine: _ludo!,
    legalMoves: _ludo!.legalMoves(),
    animationVersions: _ludoAnimationVersions,
    interactive: _canAct,
    onMove: _playLudoMove,
    onTokenAnimationEnd: _finishLudoTokenAnimation,
    animationsEnabled: widget.experienceService?.settings.animations ?? true,
  );

  void _playLudoMove(LudoMove move) {
    _submitAction({'kind': 'ludo', 'action': 'move', ...move.toJson()});
  }

  Widget _ludoMessage() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      _message!,
      textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.orangeAccent),
    ),
  );

  Widget _ludoResultButton() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: FilledButton.icon(
      onPressed: _closeCompletedGame,
      icon: const Icon(Icons.emoji_events),
      label: Text(_completedGameButtonLabel),
    ),
  );
}
