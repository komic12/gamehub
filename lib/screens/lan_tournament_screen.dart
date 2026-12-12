import 'dart:async';

import 'package:flutter/material.dart';

import '../engines/checkers_engine.dart';
import '../engines/chess_engine.dart';
import '../engines/ludo_engine.dart';
import '../models/lan_room.dart';
import '../models/player_experience.dart';
import '../services/lan_game_service.dart';
import '../services/player_experience_service.dart';
import '../services/tournament_service.dart';
import 'game_board_screen.dart';

class LanTournamentScreen extends StatefulWidget {
  const LanTournamentScreen({
    super.key,
    required this.tournament,
    required this.onChanged,
    required this.service,
    required this.isHost,
    required this.localPlayerId,
    this.experienceService,
    this.currentProfileId,
  });

  final TournamentService tournament;
  final Future<void> Function() onChanged;
  final LanGameService service;
  final bool isHost;
  final String? localPlayerId;
  final PlayerExperienceService? experienceService;
  final String? currentProfileId;

  @override
  State<LanTournamentScreen> createState() => _LanTournamentScreenState();
}

class _LanTournamentScreenState extends State<LanTournamentScreen> {
  late TournamentService _tournament;
  late List<LanJoinRequest> _pendingRequests;
  StreamSubscription<Map<String, dynamic>>? _messages;
  String? _message;
  String? _activeMatchRoute;
  bool _working = false;

  LanGameService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    _tournament = widget.tournament;
    _pendingRequests = _service.pendingRequests;
    _messages = _service.messages.listen(_handleNetworkMessage);
  }

  @override
  void dispose() {
    unawaited(_messages?.cancel());
    super.dispose();
  }

  void _handleNetworkMessage(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type'];
    if (type == 'join_request' || type == 'join_request_disconnected') {
      setState(() => _pendingRequests = _service.pendingRequests);
      return;
    }
    if (type == 'friend_request') {
      final requestId = event['requestId'];
      final playerId = event['playerId'];
      final username = event['username'];
      final experience = widget.experienceService;
      if (experience != null &&
          requestId is String &&
          playerId is String &&
          username is String) {
        unawaited(
          _saveIncomingFriendRequest(experience, requestId, playerId, username),
        );
      }
      return;
    }
    if (type == 'friend_request_result') {
      if (event['accepted'] == true &&
          event['hostProfileId'] is String &&
          widget.experienceService != null) {
        unawaited(
          _saveAcceptedFriend(
            event['hostProfileId'] as String,
            (event['hostUsername'] ?? 'Host').toString(),
          ),
        );
      } else if (mounted) {
        setState(
          () =>
              _message =
                  (event['reason'] ?? 'The friend request was declined.')
                      .toString(),
        );
      }
      return;
    }
    if (type == 'tournament_state' && !widget.isHost) {
      final state = event['state'];
      if (state is Map<String, dynamic>) {
        try {
          setState(() {
            _tournament = TournamentService.fromJson(state);
            _message = null;
          });
          unawaited(_recordTournamentHistoryIfComplete());
        } on FormatException {
          setState(
            () => _message = 'The tournament update could not be opened.',
          );
        }
      }
      return;
    }
    if (type == 'join_result' &&
        !widget.isHost &&
        event['accepted'] == true &&
        event['tournamentState'] is Map<String, dynamic>) {
      try {
        setState(() {
          _tournament = TournamentService.fromJson(
            Map<String, dynamic>.from(
              event['tournamentState'] as Map<String, dynamic>,
            ),
          );
          _message = 'Reconnected to the tournament.';
        });
      } on FormatException {
        setState(() => _message = 'The tournament update could not be opened.');
      }
      return;
    }
    if (type == 'tournament_match_start' && !widget.isHost) {
      unawaited(_openIncomingMatch(event));
      return;
    }
    if (type == 'player_left' &&
        widget.isHost &&
        !_tournament.started &&
        event['username'] is String) {
      final removed = _tournament.removeParticipant(
        event['username'] as String,
      );
      setState(() {
        _pendingRequests = _service.pendingRequests;
        if (removed) _message = '${event['username']} left the tournament.';
      });
      if (removed) unawaited(_persistAndBroadcast());
      return;
    }
    if (type == 'room_state' ||
        type == 'player_joined' ||
        type == 'player_disconnected' ||
        type == 'player_reconnected') {
      setState(() => _pendingRequests = _service.pendingRequests);
      return;
    }
    if (type == 'connection_lost' || type == 'room_closed') {
      setState(() {
        _message =
            (event['reason'] ??
                    (type == 'room_closed'
                        ? 'The host closed this tournament.'
                        : 'Connection to the tournament host was lost.'))
                .toString();
      });
    }
  }

  Future<void> _persistAndBroadcast() async {
    try {
      if (widget.isHost) {
        _service.broadcastTournamentState(_tournament.toJson());
      }
      await widget.onChanged();
    } on Object catch (_) {
      if (mounted) {
        setState(() => _message = 'Could not update the tournament.');
      }
    }
  }

  bool _containsParticipant(String username) => _tournament.participants.any(
    (participant) => participant.toLowerCase() == username.toLowerCase(),
  );

  Future<void> _acceptRequest(LanJoinRequest request) async {
    if (_working || !widget.isHost) return;
    setState(() {
      _working = true;
      _message = null;
    });
    final added = !_containsParticipant(request.username);
    if (added &&
        !_tournament.addParticipant(
          request.username,
          profileId: request.profileId,
        )) {
      setState(() {
        _working = false;
        _message =
            'Tournament is full or this display name is already registered.';
      });
      _service.rejectPlayer(
        request.playerId,
        reason:
            'Tournament is full or this display name is already registered.',
      );
      return;
    }
    final accepted = _service.acceptPlayer(
      request.playerId,
      tournamentState: _tournament.toJson(),
    );
    if (!accepted) {
      if (added) _tournament.removeParticipant(request.username);
      setState(() {
        _working = false;
        _pendingRequests = _service.pendingRequests;
        _message =
            'The request could not be accepted. Check room capacity and status.';
      });
      return;
    }
    setState(() {
      _pendingRequests = _service.pendingRequests;
      _working = false;
    });
    await _persistAndBroadcast();
  }

  void _rejectRequest(LanJoinRequest request) {
    _service.rejectPlayer(request.playerId);
    setState(() => _pendingRequests = _service.pendingRequests);
  }

  Future<void> _removeParticipant(String username) async {
    final player = _service.players.cast<LanRoomPlayer?>().firstWhere(
      (candidate) =>
          candidate?.username.toLowerCase() == username.toLowerCase(),
      orElse: () => null,
    );
    if (!_tournament.removeParticipant(username)) return;
    if (player != null && !player.isHost) {
      await _service.removePlayer(player.id);
    }
    await _persistAndBroadcast();
    if (mounted) setState(() {});
  }

  Future<void> _startTournament() async {
    if (_working || !widget.isHost) return;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      if (!_tournament.started) _tournament.start();
      _service.startTournament(state: _tournament.toJson());
      await _persistAndBroadcast();
      if (mounted) {
        setState(() {
          _working = false;
          _message = null;
        });
      }
    } on Object catch (_) {
      if (mounted) {
        setState(() {
          _working = false;
          _message = 'The tournament could not be opened.';
        });
      }
    }
  }

  Future<void> _reconnect() async {
    if (_working || widget.isHost || !_service.canReconnect) return;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      if (!await _service.reconnect()) {
        throw StateError(
          _service.lastJoinError ?? 'Could not reconnect to the host.',
        );
      }
      final state = _service.tournamentState;
      if (state == null) {
        throw StateError('The host did not send the current tournament state.');
      }
      setState(() {
        _tournament = TournamentService.fromJson(state);
        _message = 'Reconnected to the tournament.';
      });
    } on Object catch (_) {
      if (mounted) setState(() => _message = 'Connection Lost');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _closeTournament() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Close tournament?'),
            content: const Text(
              'Players will be disconnected and the tournament will be marked closed.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep open'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Close tournament'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;
    _tournament.close();
    await _persistAndBroadcast();
    await _service.stop();
    if (mounted) {
      setState(() => _message = 'Tournament closed by the host.');
    }
  }

  Map<String, dynamic> _initialState(
    TournamentMatch match,
    String playerAId,
    String playerBId,
  ) {
    final owners =
        _tournament.game == 'Ludo'
            ? {'0': playerAId, '1': playerAId, '2': playerBId, '3': playerBId}
            : {'0': playerAId, '1': playerBId};
    final engine = switch (_tournament.game) {
      'Chess' => ChessEngine().toJson(),
      'Checkers' => CheckersEngine().toJson(),
      'Ludo' =>
        LudoEngine(
          playerCount: 4,
          sideOwners: {0: playerAId, 1: playerAId, 2: playerBId, 3: playerBId},
        ).toJson(),
      _ => throw StateError('Unsupported tournament game.'),
    };
    return {'game': _tournament.game, 'engine': engine, 'sideOwners': owners};
  }

  LanRoomPlayer? _playerForName(String username) {
    for (final player in _service.players) {
      if (player.username.toLowerCase() == username.toLowerCase()) {
        return player;
      }
    }
    return null;
  }

  Map<String, String> _playerNames() => {
    for (final player in _service.players) player.id: player.username,
  };

  Future<void> _playMatch(TournamentMatch match) async {
    if (_working || !widget.isHost || match.complete || match.isBye) return;
    final playerA = _playerForName(match.playerA);
    final playerB = _playerForName(match.playerB);
    if (playerA == null ||
        playerB == null ||
        !playerA.connected ||
        !playerB.connected) {
      setState(
        () => _message = 'Both match participants must be available nearby.',
      );
      return;
    }
    try {
      final initialState = _initialState(match, playerA.id, playerB.id);
      _service.startTournamentMatch(
        matchId: match.id,
        initialState: initialState,
        assignedPlayerIds: [playerA.id, playerB.id],
      );
      await _openMatchRoute(
        matchId: match.id,
        initialState: initialState,
        playerNames: _playerNames(),
      );
    } on Object catch (error) {
      if (mounted) setState(() => _message = 'Could not start match: $error');
    }
  }

  Future<void> _openIncomingMatch(Map<String, dynamic> event) async {
    final matchId = event['matchId'];
    final state = event['initialState'];
    final players = event['players'];
    if (matchId is! String ||
        state is! Map<String, dynamic> ||
        players is! List) {
      setState(() => _message = 'The host sent an invalid match setup.');
      return;
    }
    final names = <String, String>{};
    for (final rawPlayer in players) {
      if (rawPlayer is Map<String, dynamic> &&
          rawPlayer['id'] is String &&
          rawPlayer['username'] is String) {
        names[rawPlayer['id'] as String] = rawPlayer['username'] as String;
      }
    }
    await _openMatchRoute(
      matchId: matchId,
      initialState: state,
      playerNames: names,
    );
  }

  Future<void> _openMatchRoute({
    required String matchId,
    required Map<String, dynamic> initialState,
    required Map<String, String> playerNames,
  }) async {
    if (_activeMatchRoute != null || !mounted) return;
    _activeMatchRoute = matchId;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder:
              (_) => GameBoardScreen(
                gameName: _tournament.game,
                initialState: initialState,
                playerNames: playerNames,
                service: _service,
                localPlayerId: widget.localPlayerId,
                isHost: widget.isHost,
                isTournamentMatch: true,
                tournamentMatchId: matchId,
                tournamentId: _tournament.id,
                tournamentName: _tournament.name,
                playerProfileIds: {
                  for (final player in _service.players)
                    if (player.profileId != null) player.id: player.profileId!,
                },
                currentProfileId: widget.currentProfileId,
                experienceService: widget.experienceService,
                onTournamentMatchComplete:
                    widget.isHost
                        ? (result) =>
                            _recordAuthoritativeResult(matchId, result)
                        : null,
              ),
        ),
      );
    } finally {
      _activeMatchRoute = null;
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _recordAuthoritativeResult(String matchId, String result) async {
    final accepted =
        result == 'Draw'
            ? _tournament.recordDraw(matchId)
            : _tournament.recordWinner(matchId, result);
    final drawReplay =
        result == 'Draw' &&
        _tournament.format == TournamentService.singleElimination;
    if (!accepted && !drawReplay) {
      if (mounted) {
        setState(
          () =>
              _message =
                  'The engine result did not match this tournament fixture.',
        );
      }
      return;
    }
    try {
      _service.completeTournamentMatch(
        matchId: matchId,
        result: result,
        state: _tournament.toJson(),
      );
      await widget.onChanged();
      await _recordTournamentHistoryIfComplete();
      if (mounted) {
        setState(
          () =>
              _message =
                  drawReplay
                      ? 'The elimination match was drawn. Start a replay.'
                      : 'Verified result recorded: $result.',
        );
      }
    } on Object catch (error) {
      if (mounted) setState(() => _message = 'Could not record match: $error');
    }
  }

  Future<void> _saveIncomingFriendRequest(
    PlayerExperienceService experience,
    String requestId,
    String profileId,
    String username,
  ) async {
    try {
      await experience.receiveFriendRequest(
        FriendRequest(
          id: requestId,
          playerId: profileId,
          username: username,
          receivedAt: DateTime.now(),
        ),
      );
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted)
        setState(() => _message = 'Could not save friend request: $error');
    }
  }

  Future<void> _saveAcceptedFriend(String id, String username) async {
    try {
      final experience = widget.experienceService!;
      if (!experience.friends.containsKey(id)) {
        await experience.addFriend(id, username: username);
      }
      if (mounted)
        setState(() => _message = 'Friend request accepted by $username.');
    } catch (error) {
      if (mounted) setState(() => _message = 'Could not save friend: $error');
    }
  }

  Future<void> _respondToFriendRequest(
    FriendRequest request, {
    required bool accepted,
  }) async {
    try {
      if (!_service.respondToFriendRequest(request.id, accepted: accepted)) {
        await widget.experienceService?.rejectFriendRequest(request.id);
        throw StateError('That player is no longer available.');
      }
      if (accepted) {
        await widget.experienceService!.acceptFriendRequest(request.id);
      } else {
        await widget.experienceService!.rejectFriendRequest(request.id);
      }
      if (mounted) {
        setState(
          () =>
              _message =
                  accepted
                      ? 'Friend request accepted.'
                      : 'Friend request declined.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    }
  }

  Future<void> _requestHostFriendship(LanRoomPlayer host) async {
    try {
      if (host.profileId == null) {
        throw StateError('The host is not sharing a GameHub ID.');
      }
      final localPlayer =
          _service.players
              .where((player) => player.id == widget.localPlayerId)
              .firstOrNull;
      _service.sendFriendRequest(
        profileId: widget.currentProfileId ?? '',
        username: localPlayer?.username ?? 'Player',
      );
      if (mounted)
        setState(() => _message = 'Friend request sent to the host.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    }
  }

  Future<void> _inviteSavedFriend() async {
    final experience = widget.experienceService;
    if (experience == null || experience.friends.isEmpty) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder:
          (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: Text('Invite a saved friend')),
                for (final friend in experience.friends.entries)
                  ListTile(
                    title: Text(friend.value),
                    subtitle: Text(friend.key),
                    onTap: () => Navigator.pop(context, friend.key),
                  ),
              ],
            ),
          ),
    );
    if (selected == null || !mounted) return;
    try {
      _service.inviteFriend(selected);
      setState(() => _message = 'Tournament invitation sent nearby.');
    } catch (error) {
      setState(() => _message = error.toString());
    }
  }

  Future<void> _recordTournamentHistoryIfComplete() async {
    final experience = widget.experienceService;
    if (experience == null || !_tournament.isComplete) return;
    final participants = <ExperienceParticipant>[];
    final idsByName = <String, String>{};
    for (final name in _tournament.participants) {
      final roomPlayer = _playerForName(name);
      final id =
          roomPlayer?.id == widget.localPlayerId &&
                  widget.currentProfileId != null
              ? widget.currentProfileId!
              : roomPlayer?.profileId ??
                  _tournament.profileIdFor(name) ??
                  (roomPlayer == null
                      ? 'lan:${_service.roomId ?? _tournament.id}:$name'
                      : 'lan:${_service.roomId ?? _tournament.id}:${roomPlayer.id}');
      idsByName[name] = id;
      participants.add(ExperienceParticipant(id: id, username: name));
    }
    if (participants.map((participant) => participant.id).toSet().length !=
        participants.length) {
      throw StateError('Tournament participants have conflicting player IDs.');
    }
    await experience.recordTournamentCompletion(
      TournamentRecord(
        id: _tournament.id,
        name: _tournament.name,
        game: _tournament.game,
        completedAt: DateTime.now(),
        participants: participants,
        championIds: [
          for (final champion in _tournament.champions) idsByName[champion]!,
        ],
      ),
    );
  }

  bool get _canStartTournament {
    if (!widget.isHost || !_service.canStartTournament) return false;
    final connectedNames =
        _service.players
            .where((player) => player.connected)
            .map((player) => player.username.toLowerCase())
            .toSet();
    return connectedNames.length == _tournament.participants.length &&
        _tournament.participants.every(
          (name) => connectedNames.contains(name.toLowerCase()),
        );
  }

  bool _isConnected(String username) =>
      _playerForName(username)?.connected == true;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_tournament.name),
      actions: [
        if (widget.isHost && !_tournament.closed)
          IconButton(
            tooltip: 'Close tournament',
            onPressed: _working ? null : _closeTournament,
            icon: const Icon(Icons.cancel_outlined),
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        _detailsCard(),
        if (!widget.isHost &&
            !_service.isClientConnected &&
            _service.canReconnect)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: _working ? null : _reconnect,
              icon: const Icon(Icons.wifi_find),
              label: const Text('Reconnect and restore tournament'),
            ),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              _message!,
              style: const TextStyle(color: Colors.orangeAccent),
            ),
          ),
        _participantsCard(),
        if (widget.isHost && _pendingRequests.isNotEmpty) _requestsCard(),
        if (widget.isHost &&
            widget.experienceService?.incomingFriendRequests.isNotEmpty == true)
          _friendRequestsCard(),
        if (widget.isHost && !_tournament.closed && !_tournament.isComplete)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.icon(
              onPressed:
                  _working || !_canStartTournament ? null : _startTournament,
              icon: const Icon(Icons.play_arrow),
              label: Text(
                _tournament.started
                    ? 'Resume tournament after reconnect'
                    : 'Start tournament',
              ),
            ),
          ),
        if (_tournament.started) ...[
          if (_tournament.format == TournamentService.roundRobin)
            _standingsCard(),
          for (
            var roundIndex = 0;
            roundIndex < _tournament.rounds.length;
            roundIndex++
          )
            _roundCard(roundIndex),
        ],
        if (_tournament.champion != null)
          Card(
            color: const Color(0xFF3D2B0D),
            child: ListTile(
              leading: const Icon(
                Icons.workspace_premium,
                color: Color(0xFFFFC83D),
              ),
              title: Text(
                _tournament.champions.length > 1 ? 'Co-champions' : 'Champion',
              ),
              subtitle: Text(_tournament.champion!),
            ),
          ),
      ],
    ),
  );

  Widget _detailsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_tournament.game} • ${_formatLabel(_tournament.format)}',
            style: const TextStyle(
              color: Color(0xFFFFC83D),
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _tournament.closed
                ? 'Tournament closed'
                : _tournament.isComplete
                ? 'Tournament complete'
                : _tournament.started
                ? 'Tournament in progress'
                : _tournament.isFull
                ? 'Registration full'
                : 'Registration open',
          ),
          Text(
            'Host: ${_tournament.host} • '
            '${_tournament.participants.length}/${_tournament.maxParticipants} players',
          ),
          if (widget.isHost && _service.inviteCode != null)
            SelectableText(
              'Room code: ${_service.inviteCode}',
              style: const TextStyle(
                color: Color(0xFFFFC83D),
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
          if (widget.isHost &&
              widget.experienceService != null &&
              widget.experienceService!.friends.isNotEmpty)
            OutlinedButton.icon(
              onPressed:
                  widget.experienceService!.settings.shareProfileOnLan &&
                          widget.experienceService!.settings.lanDiscoverable
                      ? _inviteSavedFriend
                      : null,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Invite a saved friend'),
            ),
        ],
      ),
    ),
  );

  Widget _participantsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'APPROVED PARTICIPANTS',
            style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.6),
          ),
          for (var index = 0; index < _tournament.participants.length; index++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text('${index + 1}')),
              title: Text(_tournament.participants[index]),
              subtitle: Text(
                _isConnected(_tournament.participants[index])
                    ? 'Connected'
                    : 'Disconnected — waiting to reconnect',
              ),
              trailing: _participantActions(_tournament.participants[index]),
            ),
        ],
      ),
    ),
  );

  Widget _requestsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'JOIN REQUESTS',
            style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.6),
          ),
          for (final request in _pendingRequests)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(request.username),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    tooltip: 'Accept request',
                    onPressed: _working ? null : () => _acceptRequest(request),
                    icon: const Icon(
                      Icons.check_circle_outline,
                      color: Colors.greenAccent,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reject request',
                    onPressed: _working ? null : () => _rejectRequest(request),
                    icon: const Icon(
                      Icons.cancel_outlined,
                      color: Colors.redAccent,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  Widget _friendRequestsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'FRIEND REQUESTS',
            style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.6),
          ),
          for (final request
              in widget.experienceService!.incomingFriendRequests)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(request.username),
              subtitle: const Text('Request from this tournament lobby'),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    tooltip: 'Accept friend request',
                    onPressed:
                        () => _respondToFriendRequest(request, accepted: true),
                    icon: const Icon(
                      Icons.check_circle_outline,
                      color: Colors.greenAccent,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reject friend request',
                    onPressed:
                        () => _respondToFriendRequest(request, accepted: false),
                    icon: const Icon(
                      Icons.cancel_outlined,
                      color: Colors.redAccent,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  Widget? _participantActions(String username) {
    final player = _playerForName(username);
    if (widget.isHost &&
        !_tournament.started &&
        username.toLowerCase() != _tournament.host.toLowerCase()) {
      return IconButton(
        tooltip: 'Remove participant',
        onPressed: _working ? null : () => _removeParticipant(username),
        icon: const Icon(Icons.person_remove_alt_1),
      );
    }
    if (!widget.isHost &&
        player?.isHost == true &&
        player?.profileId != null &&
        widget.currentProfileId != null &&
        widget.experienceService != null) {
      return IconButton(
        tooltip: 'Send friend request to host',
        onPressed:
            widget.experienceService!.friends.containsKey(player!.profileId)
                ? null
                : () => _requestHostFriendship(player),
        icon: const Icon(Icons.person_add_alt_1),
      );
    }
    return null;
  }

  Widget _roundCard(int roundIndex) {
    final matches = _tournament.rounds[roundIndex];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'ROUND ${roundIndex + 1}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
            for (final match in matches)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  match.isBye
                      ? '${match.playerA} • bye'
                      : '${match.playerA}  vs  ${match.playerB}',
                ),
                subtitle: Text(
                  match.complete
                      ? match.winner == 'Draw'
                          ? 'Draw'
                          : 'Winner: ${match.winner}'
                      : match.isBye
                      ? 'Advanced automatically'
                      : 'Match ${match.id}',
                ),
                trailing:
                    match.isBye || match.complete
                        ? const Icon(
                          Icons.check_circle,
                          color: Colors.greenAccent,
                        )
                        : widget.isHost && _tournament.started
                        ? IconButton(
                          tooltip: 'Start match',
                          onPressed: _working ? null : () => _playMatch(match),
                          icon: const Icon(Icons.play_circle_outline),
                        )
                        : const Icon(Icons.wifi, color: Color(0xFFC9BDD5)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _standingsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'STANDINGS • WIN 3 POINTS, DRAW 1 POINT',
            style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          for (final standing in _tournament.standings)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(standing.player),
              subtitle: Text(
                '${standing.wins} wins • ${standing.draws} draws • ${standing.losses} losses',
              ),
              trailing: Text(
                '${standing.points} pts',
                style: const TextStyle(color: Color(0xFFFFC83D)),
              ),
            ),
        ],
      ),
    ),
  );
}

String _formatLabel(String format) =>
    format == TournamentService.roundRobin
        ? 'Round robin'
        : 'Single elimination';
