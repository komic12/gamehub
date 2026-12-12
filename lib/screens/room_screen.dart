import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../engines/checkers_engine.dart';
import '../engines/chess_engine.dart';
import '../engines/ludo_engine.dart';
import '../models/lan_room.dart';
import '../models/player_experience.dart';
import '../services/lan_game_service.dart';
import '../services/player_experience_service.dart';
import 'game_board_screen.dart';

class RoomScreen extends StatefulWidget {
  const RoomScreen({
    super.key,
    required this.gameName,
    required this.username,
    required this.isHost,
    this.service,
    this.profileId,
    this.experienceService,
    this.initialPeer,
  });

  final String gameName;
  final String username;
  final bool isHost;
  final LanGameService? service;
  final String? profileId;
  final PlayerExperienceService? experienceService;
  final LanPeer? initialPeer;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  late final _service = widget.service ?? LanGameService();
  final _codeController = TextEditingController();
  final _usernameController = TextEditingController();
  List<LanRoomPlayer> _players = [];
  List<LanJoinRequest> _pendingRequests = [];
  final Map<int, String> _ludoSideOwners = {};
  List<String> _ludoAssignmentMembers = [];
  List<LanPeer> _peers = [];
  LanPeer? _selectedPeer;
  StreamSubscription<List<LanPeer>>? _peerSubscription;
  StreamSubscription<Map<String, dynamic>>? _messageSubscription;
  String? _inviteCode;
  String? _error;
  String? _sessionStatus;
  int _maxPlayers = 2;
  bool _working = false;
  bool _connected = false;
  bool _awaitingApproval = false;
  bool _gameOpened = false;

  @override
  void initState() {
    super.initState();
    _usernameController.text = widget.username;
    _selectedPeer = widget.initialPeer;
    if (widget.initialPeer != null) {
      _codeController.text = widget.initialPeer!.inviteCode;
    }
    _peerSubscription = _service.peers.listen((peers) {
      if (mounted) setState(() => _peers = peers);
    });
    _messageSubscription = _service.messages.listen(_handleMessage);
    if (!widget.isHost) {
      _startDiscovery();
      if (widget.initialPeer != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_joinRoom());
        });
      }
    }
  }

  void _handleMessage(Map<String, dynamic> message) {
    if (!mounted) return;
    if (message['type'] == 'friend_request') {
      final experience = widget.experienceService;
      final requestId = message['requestId'];
      final playerId = message['playerId'];
      final username = message['username'];
      if (experience != null &&
          requestId is String &&
          playerId is String &&
          username is String) {
        unawaited(
          experience.receiveFriendRequest(
            FriendRequest(
              id: requestId,
              playerId: playerId,
              username: username,
              receivedAt: DateTime.now(),
            ),
          ),
        );
      }
    }
    setState(() {
      switch (message['type']) {
        case 'join_request':
          _pendingRequests = _service.pendingRequests;
        case 'join_request_disconnected':
          final requestId = message['requestId']?.toString();
          _pendingRequests.removeWhere(
            (request) => request.playerId == requestId,
          );
        case 'player_joined':
        case 'room_state':
          _players = _service.players;
          _pendingRequests = _service.pendingRequests;
          _syncLudoSideOwners();
        case 'player_left':
        case 'player_disconnected':
          _players = _service.players;
          _syncLudoSideOwners();
        case 'join_pending':
          _awaitingApproval = true;
        case 'player_rejected':
          _pendingRequests = _service.pendingRequests;
        case 'host_state':
          if (message['state'] is Map &&
              (message['state'] as Map)['status'] == 'started') {
            _sessionStatus = 'Host started the session.';
          }
        case 'game_start':
          _sessionStatus = 'Game started.';
          if (!widget.isHost && message['initialState'] is Map) {
            final state = Map<String, dynamic>.from(
              message['initialState'] as Map,
            );
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _openGameBoard(state);
            });
          }
        case 'connection_lost':
          _connected = false;
          _error =
              (message['reason'] ?? 'The host disconnected from this room.')
                  .toString();
        case 'join_result':
          _awaitingApproval = false;
          if (message['accepted'] == true) {
            _connected = true;
            _players = _service.players;
          } else {
            _error =
                (message['reason'] ?? 'The host rejected the join request.')
                    .toString();
          }
        case 'friend_request_sent':
          _sessionStatus = 'Friend request sent to the room host.';
        case 'friend_request_result':
          if (message['accepted'] == true &&
              message['hostProfileId'] is String &&
              widget.experienceService != null) {
            unawaited(
              _saveAcceptedFriend(
                message['hostProfileId'] as String,
                (message['hostUsername'] ?? 'Host').toString(),
              ),
            );
          } else if (message['accepted'] == false) {
            _sessionStatus =
                (message['reason'] ?? 'The friend request was declined.')
                    .toString();
          }
      }
    });
  }

  Future<void> _saveAcceptedFriend(String id, String username) async {
    try {
      if (!widget.experienceService!.friends.containsKey(id)) {
        await widget.experienceService!.addFriend(id, username: username);
      }
      if (mounted) {
        setState(
          () => _sessionStatus = 'Friend request accepted by $username.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save friend: $error');
    }
  }

  Future<void> _startDiscovery() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _service.startDiscovery(
        username: _usernameController.text,
        profileId:
            widget.experienceService?.settings.shareProfileOnLan == true
                ? widget.profileId
                : null,
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not scan for nearby games. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _createRoom() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final code = await _service.startHost(
        username: _usernameController.text,
        game: widget.gameName,
        maxPlayers: _maxPlayers,
        profileId:
            widget.experienceService?.settings.shareProfileOnLan == true
                ? widget.profileId
                : null,
        discoverable:
            widget.experienceService?.settings.lanDiscoverable ?? true,
      );
      if (!mounted) return;
      setState(() {
        _inviteCode = code;
        _players = _service.players;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to Create Room. Please Try Again.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _joinRoom() async {
    final code = _codeController.text.trim().toUpperCase();
    var peer =
        _selectedPeer ??
        _peers
            .where(
              (candidate) =>
                  candidate.game == widget.gameName &&
                  candidate.inviteCode.toUpperCase() == code,
            )
            .firstOrNull;
    if (code.length != 6 || !RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter a valid six-character room code.');
      return;
    }
    if (_usernameController.text.trim().isEmpty) {
      setState(() => _error = 'Enter a username before joining.');
      return;
    }
    if (peer == null) {
      setState(() {
        _error = 'No matching host found. Discover a host or scan its QR code.';
      });
      return;
    }
    if (peer.protocolVersion != LanGameService.protocol) {
      setState(
        () =>
            _error = 'This invitation is from an incompatible GameHub version.',
      );
      return;
    }
    if (peer.game != widget.gameName || peer.inviteCode.toUpperCase() != code) {
      setState(
        () => _error = 'That room code does not match this game or host.',
      );
      return;
    }

    setState(() {
      _working = true;
      _error = null;
      _selectedPeer = peer;
    });
    try {
      final accepted = await _service.join(
        peer: peer,
        inviteCode: code,
        game: widget.gameName,
        username: _usernameController.text,
        profileId:
            widget.experienceService?.settings.shareProfileOnLan == true
                ? widget.profileId
                : null,
        shareProfileOnLan:
            widget.experienceService?.settings.shareProfileOnLan ?? true,
      );
      if (!mounted) return;
      setState(() {
        _connected = accepted;
        if (!accepted && _error == null) {
          _error =
              _service.lastJoinError ??
              'The room is unavailable. Please try another game.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to Join. Please Try Again.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _scanCode() async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => const _RoomCodeScanner(),
    );
    if (code == null || !mounted) return;
    final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(code);
      if (decoded is! Map<String, dynamic> || decoded['app'] != 'GameHub') {
        throw const FormatException('Not a GameHub room QR code.');
      }
      data = decoded;
    } on FormatException {
      setState(() => _error = 'That QR invitation could not be opened.');
      return;
    }
    if (data['protocolVersion'] != LanGameService.protocol) {
      setState(
        () => _error = 'This QR invitation is not compatible with this app.',
      );
      return;
    }
    if (data['game'] != widget.gameName) {
      setState(() => _error = 'This QR code is for a different game.');
      return;
    }
    final inviteCode = data['inviteCode'];
    final roomId = data['roomId'];
    final port = data['port'];
    final hostAddresses =
        (data['hostAddresses'] as List?)?.whereType<String>().toList() ??
        const <String>[];
    if (inviteCode is! String ||
        !RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(inviteCode) ||
        roomId is! String ||
        roomId.isEmpty ||
        port is! int ||
        port < 1 ||
        port > 65535 ||
        hostAddresses.isEmpty ||
        hostAddresses.any((value) {
          final address = InternetAddress.tryParse(value);
          return address == null;
        })) {
      setState(() => _error = 'This QR invitation could not be opened.');
      return;
    }
    _codeController.text = inviteCode;
    _selectedPeer = LanPeer(
      username: (data['hostUsername'] ?? 'Host').toString(),
      address: hostAddresses.first,
      port: port,
      game: widget.gameName,
      inviteCode: inviteCode,
      roomId: roomId,
      hostAddresses: hostAddresses,
      protocolVersion: data['protocolVersion'] as int,
    );
    setState(() => _error = null);
  }

  void _setReady() {
    try {
      final ownPlayerId =
          _service.isHost ? _service.hostPlayerId : _service.clientPlayerId;
      final isReady =
          _players
              .where((player) => player.id == ownPlayerId)
              .firstOrNull
              ?.ready ??
          false;
      _service.setReady(!isReady);
    } on StateError {
      setState(() => _error = 'Ready status could not be changed.');
    }
  }

  void _syncLudoSideOwners() {
    if (widget.gameName != 'Ludo') return;
    final members =
        _players
            .where((player) => player.connected)
            .map((player) => player.id)
            .toList();
    if (members.length == _ludoAssignmentMembers.length &&
        members.every(_ludoAssignmentMembers.contains)) {
      return;
    }
    _ludoAssignmentMembers = members;
    _ludoSideOwners.clear();
    if (members.isEmpty) return;
    final host = _service.hostPlayerId ?? members.first;
    if (members.length == 1) {
      for (var side = 0; side < 4; side++) {
        _ludoSideOwners[side] = host;
      }
    } else if (members.length == 2) {
      _ludoSideOwners
        ..[0] = host
        ..[1] = host
        ..[2] = members[1]
        ..[3] = members[1];
    } else if (members.length == 3) {
      _ludoSideOwners
        ..[0] = host
        ..[1] = host
        ..[2] = members[1]
        ..[3] = members[2];
    } else {
      for (var side = 0; side < 4; side++) {
        _ludoSideOwners[side] = members[side];
      }
    }
  }

  bool get _isReady {
    final ownPlayerId =
        _service.isHost ? _service.hostPlayerId : _service.clientPlayerId;
    return _players
            .where((player) => player.id == ownPlayerId)
            .firstOrNull
            ?.ready ??
        false;
  }

  Future<void> _closeRoom() async {
    await _service.stop();
    if (mounted) Navigator.of(context).pop();
  }

  void _startSession() {
    try {
      final connectedPlayers =
          _service.players.where((player) => player.connected).toList();
      if (connectedPlayers.length < 2) {
        throw StateError('At least two connected human players are required.');
      }
      final sideOwners = <int, String>{};
      if (widget.gameName == 'Ludo') {
        _syncLudoSideOwners();
        if (_ludoSideOwners.length != 4 ||
            _ludoSideOwners.values.any(
              (playerId) =>
                  !connectedPlayers.any((player) => player.id == playerId),
            )) {
          throw StateError('Assign all four Ludo sides to connected players.');
        }
        sideOwners.addAll(_ludoSideOwners);
      } else {
        sideOwners
          ..[0] = connectedPlayers[0].id
          ..[1] = connectedPlayers[1].id;
      }
      final engine = switch (widget.gameName) {
        'Chess' => ChessEngine().toJson(),
        'Checkers' => CheckersEngine().toJson(),
        'Ludo' => LudoEngine(playerCount: 4, sideOwners: sideOwners).toJson(),
        _ => throw StateError('Unsupported game type.'),
      };
      final initialState = <String, dynamic>{
        'game': widget.gameName,
        'engine': engine,
        'sideOwners': {
          for (final entry in sideOwners.entries) '${entry.key}': entry.value,
        },
      };
      _service.startGame(initialState: initialState);
      setState(() {
        _players = _service.players;
        _sessionStatus = 'Game started.';
      });
      _openGameBoard(initialState);
    } on StateError catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _openGameBoard(Map<String, dynamic> initialState) {
    if (!mounted || _gameOpened) return;
    _gameOpened = true;
    final playerNames = {
      for (final player in _service.players) player.id: player.username,
    };
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute(
            builder:
                (_) => GameBoardScreen(
                  gameName: widget.gameName,
                  initialState: initialState,
                  playerNames: playerNames,
                  service: _service,
                  localPlayerId:
                      _service.isHost
                          ? _service.hostPlayerId
                          : _service.clientPlayerId,
                  isHost: _service.isHost,
                  playerProfileIds: {
                    for (final player in _service.players)
                      if (player.profileId != null)
                        player.id: player.profileId!,
                  },
                  currentProfileId: widget.profileId,
                  experienceService: widget.experienceService,
                ),
          ),
        )
        .whenComplete(() => _gameOpened = false);
  }

  void _acceptPlayer(String requestId) {
    _service.acceptPlayer(requestId);
    setState(() {
      _players = _service.players;
      _pendingRequests = _service.pendingRequests;
    });
  }

  void _rejectPlayer(String requestId) {
    _service.rejectPlayer(requestId);
    setState(() => _pendingRequests = _service.pendingRequests);
  }

  Future<void> _inviteSavedFriend() async {
    final service = widget.experienceService;
    if (service == null || service.friends.isEmpty) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder:
          (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: Text('Invite a saved friend')),
                for (final entry in service.friends.entries)
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1),
                    title: Text(entry.value),
                    subtitle: Text(entry.key),
                    onTap: () => Navigator.pop(context, entry.key),
                  ),
              ],
            ),
          ),
    );
    if (selected == null || !mounted) return;
    try {
      _service.inviteFriend(selected);
      setState(() => _sessionStatus = 'Invitation sent to nearby friends.');
    } on Object catch (_) {
      setState(
        () => _error = 'Unable to send the invitation. Please try again.',
      );
    }
  }

  Future<void> _requestHostFriendship(LanRoomPlayer host) async {
    try {
      if (host.profileId == null) {
        throw StateError('The host is not sharing a GameHub ID.');
      }
      _service.sendFriendRequest(
        profileId: widget.profileId ?? '',
        username: _usernameController.text,
      );
      setState(() => _sessionStatus = 'Friend request sent to the host.');
    } on Object catch (_) {
      setState(() => _error = 'Unable to request this friendship.');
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
              _sessionStatus =
                  accepted
                      ? 'Friend request accepted.'
                      : 'Friend request declined.',
        );
      }
    } on Object catch (_) {
      if (mounted)
        setState(() => _error = 'That friend request could not be updated.');
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    _usernameController.dispose();
    unawaited(_peerSubscription?.cancel());
    unawaited(_messageSubscription?.cancel());
    unawaited(_service.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${widget.gameName} room')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _roomHeader(context),
        const SizedBox(height: 18),
        if (widget.isHost) _hostContent(context) else _joinContent(context),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _messageCard(_error!, Icons.error_outline, Colors.redAccent),
        ],
        if (_sessionStatus != null) ...[
          const SizedBox(height: 12),
          _messageCard(
            _sessionStatus!,
            Icons.info_outline,
            const Color(0xFFFFC83D),
          ),
        ],
      ],
    ),
  );

  Widget _roomHeader(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(
            widget.isHost ? Icons.wifi_tethering : Icons.wifi_find,
            size: 48,
            color: const Color(0xFFFFC83D),
          ),
          const SizedBox(height: 10),
          Text(
            widget.isHost
                ? 'Host ${widget.gameName}'
                : 'Join ${widget.gameName}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            widget.isHost
                ? 'Create a room for friends nearby.'
                : 'Find Available Games.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    ),
  );

  Widget _hostContent(BuildContext context) {
    if (_inviteCode == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _usernameController,
                maxLength: 18,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Host username',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              if (widget.gameName == 'Ludo') ...[
                const Text('PLAYER SLOTS', style: TextStyle(letterSpacing: 1)),
                DropdownButtonFormField<int>(
                  initialValue: _maxPlayers,
                  items:
                      [2, 3, 4]
                          .map(
                            (count) => DropdownMenuItem(
                              value: count,
                              child: Text('$count human players'),
                            ),
                          )
                          .toList(),
                  onChanged:
                      (count) =>
                          setState(() => _maxPlayers = count ?? _maxPlayers),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton.icon(
                onPressed: _working ? null : _createRoom,
                icon:
                    _working
                        ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.add),
                label: const Text('Create room'),
              ),
            ],
          ),
        ),
      );
    }

    final occupied =
        _players.where((player) => player.connected).length +
        _pendingRequests.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text('ROOM CODE', style: TextStyle(letterSpacing: 1.4)),
                const SizedBox(height: 8),
                SelectableText(
                  _inviteCode!,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                    color: const Color(0xFFFFC83D),
                  ),
                ),
                const SizedBox(height: 14),
                if (_service.hostAddresses.isNotEmpty)
                  QrImageView(
                    data: jsonEncode({
                      'app': 'GameHub',
                      'protocolVersion': LanGameService.protocol,
                      'roomId': _service.roomId,
                      'game': widget.gameName,
                      'hostUsername': _usernameController.text.trim(),
                      'inviteCode': _inviteCode,
                      'hostAddresses': _service.hostAddresses,
                      'port': _service.hostPort,
                    }),
                    size: 190,
                    backgroundColor: Colors.white,
                  )
                else
                  const Text(
                    'This QR invite is unavailable right now. Nearby game discovery may still find the room.',
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 8),
                const SizedBox(height: 8),
                const Text(
                  'Ask the host to share the room code or QR invitation.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        if (_service.isHost &&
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
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'PLAYERS  $occupied/$_maxPlayers',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 8),
                for (final player in _players)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      child: Icon(
                        player.isHost
                            ? Icons.stars_outlined
                            : Icons.person_outline,
                      ),
                    ),
                    title: Text(player.username),
                    subtitle: Text(
                      !player.connected
                          ? 'Disconnected'
                          : player.ready
                          ? 'Ready'
                          : 'Not ready',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          player.connected ? Icons.wifi : Icons.wifi_off,
                          color:
                              player.connected
                                  ? Colors.greenAccent
                                  : Colors.orangeAccent,
                        ),
                        if (!player.isHost && player.connected)
                          IconButton(
                            tooltip: 'Remove player',
                            onPressed: () => _service.removePlayer(player.id),
                            icon: const Icon(Icons.person_remove_alt_1),
                          ),
                        if (!widget.isHost &&
                            player.isHost &&
                            player.connected &&
                            player.profileId != null &&
                            widget.experienceService != null)
                          IconButton(
                            tooltip: 'Send friend request to host',
                            onPressed:
                                widget.experienceService!.friends.containsKey(
                                      player.profileId,
                                    )
                                    ? null
                                    : () => _requestHostFriendship(player),
                            icon: const Icon(Icons.person_add_alt_1),
                          ),
                      ],
                    ),
                  ),
                if (_service.isHost && widget.experienceService != null)
                  for (final request
                      in widget.experienceService!.incomingFriendRequests)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        child: Icon(Icons.people_alt_outlined),
                      ),
                      title: Text(request.username),
                      subtitle: const Text('Nearby friend request'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: 'Accept friend request',
                            onPressed:
                                () => _respondToFriendRequest(
                                  request,
                                  accepted: true,
                                ),
                            icon: const Icon(
                              Icons.check_circle_outline,
                              color: Colors.greenAccent,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Reject friend request',
                            onPressed:
                                () => _respondToFriendRequest(
                                  request,
                                  accepted: false,
                                ),
                            icon: const Icon(
                              Icons.cancel_outlined,
                              color: Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                for (final request in _pendingRequests)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_add_alt_1),
                    ),
                    title: Text(request.username),
                    subtitle: const Text('Waiting for host approval'),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Approve player',
                          onPressed: () => _acceptPlayer(request.playerId),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            color: Colors.greenAccent,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Reject player',
                          onPressed: () => _rejectPlayer(request.playerId),
                          icon: const Icon(
                            Icons.cancel_outlined,
                            color: Colors.redAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (widget.gameName == 'Ludo' && _players.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'SIDE OWNERSHIP',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                    ),
                  ),
                  for (var side = 0; side < 4; side++)
                    DropdownButtonFormField<String>(
                      initialValue: _ludoSideOwners[side],
                      decoration: InputDecoration(
                        labelText:
                            const ['Red', 'Green', 'Yellow', 'Blue'][side],
                      ),
                      items:
                          _players
                              .where((player) => player.connected)
                              .map(
                                (player) => DropdownMenuItem(
                                  value: player.id,
                                  child: Text(player.username),
                                ),
                              )
                              .toList(),
                      onChanged: (playerId) {
                        if (playerId == null) return;
                        setState(() => _ludoSideOwners[side] = playerId);
                      },
                    ),
                ],
                if (occupied < _maxPlayers) ...[
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text('Waiting for players to join…'),
                    ],
                  ),
                ],
                OutlinedButton.icon(
                  onPressed: _setReady,
                  icon: Icon(
                    _isReady ? Icons.check_circle : Icons.circle_outlined,
                  ),
                  label: Text(_isReady ? 'Set not ready' : 'Mark host ready'),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _service.canStart ? _startSession : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start game'),
                ),
                TextButton(
                  onPressed: _closeRoom,
                  child: const Text('Close room'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _joinContent(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: TextField(
            controller: _usernameController,
            maxLength: 18,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Your username',
              border: OutlineInputBorder(),
              counterText: '',
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'ROOM CODE',
                      style: TextStyle(letterSpacing: 1),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _working ? null : _scanCode,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan QR'),
                  ),
                ],
              ),
              TextField(
                controller: _codeController,
                maxLength: 6,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'ABC234',
                  counterText: '',
                ),
                onChanged: (_) => setState(() => _selectedPeer = null),
              ),
              const SizedBox(height: 10),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _working ? null : _joinRoom,
                child: Text(
                  _awaitingApproval
                      ? 'Awaiting host approval…'
                      : _working
                      ? 'Connecting…'
                      : 'Request to join',
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'DISCOVERED HOSTS',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh discovery',
                    onPressed: _working ? null : _startDiscovery,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_peers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(
                        _working
                            ? 'Finding available games…'
                            : 'No hosts found. Enter a code after the host room appears, or scan its QR code.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              for (final peer in _peers.where(
                (peer) => peer.game == widget.gameName,
              ))
                Card(
                  color: _selectedPeer == peer ? const Color(0xFF34233F) : null,
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text(peer.username),
                    subtitle: Text(
                      '${peer.game}  •  ${peer.playerCount}/${peer.maxPlayers} players',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap:
                        () => setState(() {
                          _selectedPeer = peer;
                          _codeController.text = peer.inviteCode;
                          _error = null;
                        }),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (_connected) ...[
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'CONNECTED PLAYERS  ${_players.where((player) => player.connected).length}/${_service.maxPlayers}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.6,
                  ),
                ),
                for (final player in _players)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_outline),
                    title: Text(player.username),
                    subtitle: Text(
                      !player.connected
                          ? 'Disconnected'
                          : player.ready
                          ? 'Ready'
                          : 'Not ready',
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _setReady,
                  icon: Icon(
                    _isReady ? Icons.check_circle : Icons.circle_outlined,
                  ),
                  label: Text(_isReady ? 'Set not ready' : 'Mark ready'),
                ),
                TextButton(
                  onPressed: () async {
                    await _service.leaveRoom();
                    if (!mounted) return;
                    setState(() {
                      _connected = false;
                      _awaitingApproval = false;
                    });
                  },
                  child: const Text('Leave room'),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  Widget _messageCard(String message, IconData icon, Color color) => Card(
    child: ListTile(leading: Icon(icon, color: color), title: Text(message)),
  );
}

class _RoomCodeScanner extends StatefulWidget {
  const _RoomCodeScanner();

  @override
  State<_RoomCodeScanner> createState() => _RoomCodeScannerState();
}

class _RoomCodeScannerState extends State<_RoomCodeScanner> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Scan a GameHub room QR code'),
          ),
          Expanded(
            child: MobileScanner(
              onDetect: (capture) {
                if (_handled || capture.barcodes.isEmpty) return;
                final value = capture.barcodes.first.rawValue;
                if (value == null) return;
                _handled = true;
                Navigator.of(context).pop(value);
              },
            ),
          ),
        ],
      ),
    ),
  );
}
