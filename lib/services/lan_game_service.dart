import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/lan_room.dart';
import 'session_protocol.dart';

String _randomId([int length = 16]) {
  const characters = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final random = Random.secure();
  return List.generate(
    length,
    (_) => characters[random.nextInt(characters.length)],
  ).join();
}

class LanPeer {
  const LanPeer({
    required this.username,
    required this.address,
    required this.port,
    required this.game,
    required this.inviteCode,
    this.playerCount = 1,
    this.maxPlayers = 4,
    this.roomId = '',
    this.hostAddresses = const [],
    this.hostProfileId,
    this.invitedProfileIds = const [],
    this.invitationExpiresAt,
    this.protocolVersion = 2,
  });

  final String username, address, game, inviteCode, roomId;
  final int port, playerCount, maxPlayers, protocolVersion;
  final List<String> hostAddresses;
  final String? hostProfileId;
  final List<String> invitedProfileIds;
  final DateTime? invitationExpiresAt;
}

class LanTournamentPeer {
  const LanTournamentPeer({
    required this.name,
    required this.hostUsername,
    required this.game,
    required this.format,
    required this.participantCount,
    required this.maxParticipants,
    required this.peer,
  });

  final String name;
  final String hostUsername;
  final String game;
  final String format;
  final int participantCount;
  final int maxParticipants;
  final LanPeer peer;

  bool get isFull => participantCount >= maxParticipants;
}

class LanGameService {
  static const discoveryPort = 45454;
  static const protocol = SessionProtocol.version;
  static const _heartbeatInterval = Duration(seconds: 5);
  static const _heartbeatTimeout = Duration(seconds: 20);
  static const _joinApprovalTimeout = Duration(minutes: 2);

  final _peers = <String, LanPeer>{};
  final _peerSeenAt = <String, DateTime>{};
  final _tournamentPeers = <String, LanTournamentPeer>{};
  final _tournamentPeerSeenAt = <String, DateTime>{};
  final _players = <String, LanRoomPlayer>{};
  final _resumeTokens = <String, String>{};
  final _pendingSockets = <String, Socket>{};
  final _pendingUsernames = <String, String>{};
  final _pendingProfileIds = <String, String?>{};
  final _pendingIdsBySocket = <Socket, String>{};
  final _pendingFriendRequests = <String, Socket>{};
  final _processedFriendRequests = <String>{};
  final _socketPlayerIds = <Socket, String>{};
  final _clientSockets = <String, Socket>{};
  final _lastClientSequences = <Socket, int>{};
  final _serverSequences = <Socket, int>{};
  final _lastSeenAt = <Socket, DateTime>{};
  final _clientSubscriptions = <Socket, StreamSubscription<String>>{};
  final _peerController = StreamController<List<LanPeer>>.broadcast();
  final _tournamentPeerController =
      StreamController<List<LanTournamentPeer>>.broadcast();
  final _messages = StreamController<Map<String, dynamic>>.broadcast();

  RawDatagramSocket? _udp;
  ServerSocket? _server;
  Socket? _client;
  StreamSubscription<String>? _clientSubscription;
  Timer? _announce;
  Timer? _peerExpiry;
  Timer? _clientHeartbeat;
  Timer? _hostHeartbeat;

  String? _inviteCode, _game, _username, _roomId, _hostPlayerId;
  String? _profileId, _lastJoinProfileId;
  final Set<String> _invitedProfileIds = {};
  DateTime? _invitationExpiresAt;
  String? _clientPlayerId;
  String? _clientResumeToken;
  LanPeer? _lastPeer;
  String? _lastJoinInviteCode, _lastJoinGame, _lastJoinUsername;
  bool _lastJoinShareProfile = true;
  Map<String, dynamic>? _authoritativeState;
  Map<String, dynamic>? _tournamentState;
  String? _tournamentId, _tournamentName, _tournamentFormat;
  String? _activeTournamentMatchId;
  List<String> _hostAddresses = [];
  int _maxPlayers = 4;
  int _clientSequence = 0;
  int _lastHostSequence = 0;
  String _roomStatus = 'lobby';
  String? _lastJoinError;
  DateTime? _lastHostMessage;
  bool _clientJoined = false;
  bool _clientJoinPending = false;
  bool _isTournamentRoom = false;
  bool _discoverable = true;
  bool _stopping = false;

  bool get isHost => _server != null;
  bool get isClientConnected => _clientJoined;
  bool get isClientJoinPending => _clientJoinPending;
  bool get canReconnect =>
      !isHost &&
      !_clientJoined &&
      _clientPlayerId != null &&
      _clientResumeToken != null &&
      _lastPeer != null &&
      _lastJoinInviteCode != null &&
      _lastJoinGame != null &&
      _lastJoinUsername != null;
  String? get inviteCode => _inviteCode;
  String? get roomId => _roomId;
  String? get clientPlayerId => _clientPlayerId;
  String? get hostPlayerId => _hostPlayerId;
  String? get profileId => _profileId;
  int get hostPort => _server?.port ?? 0;
  int get maxPlayers => _maxPlayers;
  String get roomStatus => _roomStatus;
  String? get lastJoinError => _lastJoinError;
  String? get tournamentId => _tournamentId;
  String? get tournamentName => _tournamentName;
  String? get tournamentFormat => _tournamentFormat;
  Map<String, dynamic>? get tournamentState =>
      _tournamentState == null
          ? null
          : Map<String, dynamic>.from(_tournamentState!);
  String? get activeTournamentMatchId => _activeTournamentMatchId;
  List<String> get hostAddresses => List.unmodifiable(_hostAddresses);

  int get connectedPlayerCount =>
      _players.values.where((player) => player.connected).length;
  List<LanRoomPlayer> get players => List.unmodifiable(_players.values);
  List<LanJoinRequest> get pendingRequests => List.unmodifiable(
    _pendingSockets.keys.map(
      (id) => LanJoinRequest(
        playerId: id,
        username: _pendingUsernames[id] ?? 'Player',
        profileId: _pendingProfileIds[id],
      ),
    ),
  );

  bool get canStart =>
      isHost &&
      _roomStatus == 'lobby' &&
      _pendingSockets.isEmpty &&
      connectedPlayerCount >= 2 &&
      _players.values
          .where((player) => player.connected)
          .every((player) => player.ready);
  bool get canStartTournament =>
      isHost &&
      _isTournamentRoom &&
      _roomStatus == 'lobby' &&
      _pendingSockets.isEmpty &&
      connectedPlayerCount >= 2 &&
      connectedPlayerCount == _players.length;

  Stream<List<LanPeer>> get peers => _peerController.stream;
  Stream<List<LanTournamentPeer>> get tournaments =>
      _tournamentPeerController.stream;
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  List<LanPeer> get currentPeers => List.unmodifiable(_peers.values);
  List<LanTournamentPeer> get currentTournaments =>
      List.unmodifiable(_tournamentPeers.values);

  String _code() {
    const characters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return List.generate(
      6,
      (_) => characters[random.nextInt(characters.length)],
    ).join();
  }

  Future<String> startHost({
    required String username,
    required String game,
    int maxPlayers = 4,
    String? profileId,
    bool discoverable = true,
  }) => _startHost(
    username: username,
    game: game,
    maxPlayers: maxPlayers,
    profileId: profileId,
    discoverable: discoverable,
  );

  Future<String> startTournamentHost({
    required String username,
    required String tournamentId,
    required String tournamentName,
    required String game,
    required String format,
    required int maxParticipants,
    required Map<String, dynamic> state,
    String? profileId,
    bool discoverable = true,
  }) {
    if (tournamentId.trim().isEmpty || tournamentName.trim().isEmpty) {
      throw ArgumentError('Tournament identity and name are required.');
    }
    return _startHost(
      username: username,
      game: game,
      maxPlayers: maxParticipants,
      profileId: profileId,
      discoverable: discoverable,
      tournamentId: tournamentId,
      tournamentName: tournamentName,
      tournamentFormat: format,
      tournamentState: state,
    );
  }

  Future<String> _startHost({
    required String username,
    required String game,
    required int maxPlayers,
    String? tournamentId,
    String? tournamentName,
    String? tournamentFormat,
    Map<String, dynamic>? tournamentState,
    String? profileId,
    bool discoverable = true,
  }) async {
    final isTournament = tournamentId != null;
    if (maxPlayers < 2 || maxPlayers > (isTournament ? 32 : 4)) {
      throw ArgumentError.value(
        maxPlayers,
        'maxPlayers',
        isTournament ? 'Must be between 2 and 32.' : 'Must be between 2 and 4.',
      );
    }
    await stop();
    _username = _cleanUsername(username);
    _profileId = _validProfileId(profileId) ? profileId : null;
    _discoverable = discoverable;
    _game = game;
    _maxPlayers = maxPlayers;
    _isTournamentRoom = isTournament;
    _tournamentId = tournamentId;
    _tournamentName = tournamentName;
    _tournamentFormat = tournamentFormat;
    _tournamentState =
        tournamentState == null
            ? null
            : Map<String, dynamic>.from(tournamentState);
    _inviteCode = _code();
    _roomId = _randomId(20);
    _hostPlayerId = _randomId();
    _roomStatus = 'lobby';
    _hostAddresses = await _findHostAddresses();
    _players[_hostPlayerId!] = LanRoomPlayer(
      id: _hostPlayerId!,
      username: _username!,
      isHost: true,
      ready: false,
      connected: true,
      profileId: _profileId,
    );

    _server = await ServerSocket.bind(InternetAddress.anyIPv4, 0, shared: true);
    _server!.listen(_accept);
    await _startDiscovery();
    _hostHeartbeat = Timer.periodic(_heartbeatInterval, (_) {
      final now = DateTime.now();
      for (final entry in _lastSeenAt.entries.toList()) {
        if (now.difference(entry.value) > _heartbeatTimeout) {
          entry.key.destroy();
          _markDisconnected(entry.key);
        }
      }
    });

    _messages.add({
      'type': 'room_created',
      'roomId': _roomId,
      'inviteCode': _inviteCode,
      'hostPlayerId': _hostPlayerId,
      'hostAddresses': hostAddresses,
      'port': hostPort,
      'game': _game,
      'maxPlayers': _maxPlayers,
      'players': players.map((player) => player.toJson()).toList(),
    });
    return _inviteCode!;
  }

  Future<void> startDiscovery({
    required String username,
    String? profileId,
  }) async {
    _username = _cleanUsername(username);
    _profileId = _validProfileId(profileId) ? profileId : null;
    await _startDiscovery();
  }

  bool inviteFriend(String profileId) {
    if (!isHost) throw StateError('Only a room host can send invitations.');
    if (!_discoverable) {
      throw StateError(
        'Enable LAN room discovery before sending an invitation.',
      );
    }
    if (_profileId == null) {
      throw StateError('Enable LAN profile sharing before inviting friends.');
    }
    if (!_validProfileId(profileId) || profileId == _profileId) {
      throw ArgumentError('Choose a valid, different GameHub player ID.');
    }
    _invitedProfileIds.add(profileId);
    _invitationExpiresAt = DateTime.now().add(const Duration(minutes: 10));
    _announceNow();
    return true;
  }

  String sendFriendRequest({
    required String profileId,
    required String username,
  }) {
    if (!isClientConnected || _clientPlayerId == null) {
      throw StateError('Join a room before requesting a friendship.');
    }
    if (!_validProfileId(profileId)) {
      throw ArgumentError('A valid GameHub player ID is required.');
    }
    final requestId = _randomId(24);
    _sendToHost('friend_request', {
      'requestId': requestId,
      'profileId': profileId,
      'username': _cleanUsername(username),
    });
    _messages.add({'type': 'friend_request_sent', 'requestId': requestId});
    return requestId;
  }

  bool respondToFriendRequest(String requestId, {required bool accepted}) {
    if (!isHost)
      throw StateError('Only the host can respond to friend requests.');
    final socket = _pendingFriendRequests.remove(requestId);
    if (socket == null) return false;
    final playerId = _socketPlayerIds[socket];
    final player = playerId == null ? null : _players[playerId];
    if (player == null) return false;
    _send(socket, 'friend_request_result', {
      'accepted': accepted,
      'requestId': requestId,
      'hostProfileId': _profileId,
      'hostUsername': _username,
    }, playerId: player.id);
    return true;
  }

  Future<List<String>> _findHostAddresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final addresses = <String>{};
    for (final networkInterface in interfaces) {
      for (final address in networkInterface.addresses) {
        if (address.type == InternetAddressType.IPv4 &&
            _isPrivateIpv4(address.address)) {
          addresses.add(address.address);
        }
      }
    }
    final sorted =
        addresses.toList()..sort(
          (first, second) =>
              _addressPriority(first).compareTo(_addressPriority(second)),
        );
    return sorted;
  }

  bool _isPrivateIpv4(String address) {
    final octets = address.split('.').map(int.tryParse).toList();
    if (octets.length != 4 || octets.any((octet) => octet == null)) {
      return false;
    }
    final first = octets[0]!;
    final second = octets[1]!;
    return first == 10 ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 192 && second == 168) ||
        (first == 100 && second >= 64 && second <= 127);
  }

  int _addressPriority(String address) {
    if (address.startsWith('192.168.')) return 0;
    if (address.startsWith('10.')) return 1;
    if (address.startsWith('172.')) return 2;
    return 3;
  }

  Future<void> _startDiscovery() async {
    if (_udp == null) {
      _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      _udp!.broadcastEnabled = true;
      _udp!.listen(_receiveDiscovery);
    }

    _announce?.cancel();
    _peerExpiry?.cancel();
    _peerExpiry = Timer.periodic(const Duration(seconds: 2), (_) {
      final expired =
          _peerSeenAt.entries
              .where(
                (entry) =>
                    DateTime.now().difference(entry.value) >
                    const Duration(seconds: 7),
              )
              .map((entry) => entry.key)
              .toList();
      for (final key in expired) {
        _peerSeenAt.remove(key);
        _peers.remove(key);
      }
      if (expired.isNotEmpty) _peerController.add(currentPeers);
      final expiredTournaments =
          _tournamentPeerSeenAt.entries
              .where(
                (entry) =>
                    DateTime.now().difference(entry.value) >
                    const Duration(seconds: 7),
              )
              .map((entry) => entry.key)
              .toList();
      for (final key in expiredTournaments) {
        _tournamentPeerSeenAt.remove(key);
        _tournamentPeers.remove(key);
      }
      if (expiredTournaments.isNotEmpty) {
        _tournamentPeerController.add(currentTournaments);
      }
    });
    _announce = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _announceNow(),
    );
    _announceNow();
  }

  void _announceNow() {
    if (_server != null && !_discoverable) return;
    final now = DateTime.now();
    if (_invitationExpiresAt != null && !_invitationExpiresAt!.isAfter(now)) {
      _invitedProfileIds.clear();
      _invitationExpiresAt = null;
    }
    final packet = utf8.encode(
      jsonEncode({
        'type': 'gamehub_discovery',
        'protocol': protocol,
        'roomType': _isTournamentRoom ? 'tournament' : 'game',
        'sessionId': _roomId ?? _hostPlayerId ?? _randomId(),
        'roomId': _roomId ?? '',
        'username': _username ?? 'Player',
        'profileId': _profileId,
        'port': _server?.port ?? 0,
        'game': _game ?? '',
        'inviteCode': _inviteCode ?? '',
        'playerCount': connectedPlayerCount,
        'maxPlayers': _maxPlayers,
        'addresses': _hostAddresses,
        'status': _roomStatus,
        'invitedProfileIds': _invitedProfileIds.toList(),
        'invitationExpiresAt': _invitationExpiresAt?.millisecondsSinceEpoch,
        if (_isTournamentRoom)
          'tournament': {
            'id': _tournamentId,
            'name': _tournamentName,
            'format': _tournamentFormat,
          },
      }),
    );
    _udp?.send(packet, InternetAddress('255.255.255.255'), discoveryPort);
  }

  void _receiveDiscovery(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _udp?.receive();
    if (datagram == null) return;
    try {
      final data =
          jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
      if (data['type'] != 'gamehub_discovery' ||
          data['protocol'] != protocol ||
          data['sessionId'] == (_roomId ?? _hostPlayerId)) {
        return;
      }
      final port = (data['port'] as num?)?.toInt() ?? 0;
      if (port <= 0 || data['status'] != 'lobby') return;
      final address = datagram.address.address;
      final advertisedAddresses =
          (data['addresses'] as List?)?.whereType<String>().toList() ??
          const <String>[];
      final invitationExpiry = data['invitationExpiresAt'];
      final expiresAt =
          invitationExpiry is int
              ? DateTime.fromMillisecondsSinceEpoch(invitationExpiry)
              : null;
      final invitedIds =
          (data['invitedProfileIds'] as List?)?.whereType<String>().toList() ??
          const <String>[];
      final peer = LanPeer(
        username: (data['username'] ?? 'Player').toString(),
        address: address,
        port: port,
        game: (data['game'] ?? '').toString(),
        inviteCode: (data['inviteCode'] ?? '').toString(),
        playerCount: (data['playerCount'] as num?)?.toInt() ?? 1,
        maxPlayers: (data['maxPlayers'] as num?)?.toInt() ?? 4,
        roomId: (data['roomId'] ?? '').toString(),
        hostAddresses: advertisedAddresses,
        hostProfileId:
            _validProfileId(data['profileId'] as String?)
                ? data['profileId'] as String
                : null,
        invitedProfileIds:
            expiresAt != null && expiresAt.isAfter(DateTime.now())
                ? invitedIds
                : const [],
        invitationExpiresAt: expiresAt,
        protocolVersion: (data['protocol'] as num?)?.toInt() ?? 0,
      );
      final key = '$address:$port';
      if (data['roomType'] == 'tournament') {
        final tournament = data['tournament'];
        if (tournament is! Map<String, dynamic> ||
            tournament['id'] is! String ||
            tournament['name'] is! String ||
            tournament['format'] is! String ||
            peer.game.isEmpty ||
            peer.maxPlayers < 2) {
          return;
        }
        final discovered = LanTournamentPeer(
          name: tournament['name'] as String,
          hostUsername: peer.username,
          game: peer.game,
          format: tournament['format'] as String,
          participantCount: peer.playerCount,
          maxParticipants: peer.maxPlayers,
          peer: peer,
        );
        final previousTournament = _tournamentPeers[key];
        _tournamentPeerSeenAt[key] = DateTime.now();
        _tournamentPeers[key] = discovered;
        if (previousTournament == null ||
            previousTournament.name != discovered.name ||
            previousTournament.hostUsername != discovered.hostUsername ||
            previousTournament.participantCount !=
                discovered.participantCount ||
            previousTournament.maxParticipants != discovered.maxParticipants ||
            previousTournament.format != discovered.format) {
          _tournamentPeerController.add(currentTournaments);
        }
        return;
      }
      if (data['roomType'] != null && data['roomType'] != 'game') return;
      _peerSeenAt[key] = DateTime.now();
      final previous = _peers[key];
      _peers[key] = peer;
      if (previous == null ||
          previous.username != peer.username ||
          previous.game != peer.game ||
          previous.inviteCode != peer.inviteCode ||
          previous.playerCount != peer.playerCount ||
          previous.maxPlayers != peer.maxPlayers ||
          previous.roomId != peer.roomId ||
          previous.hostProfileId != peer.hostProfileId ||
          previous.invitationExpiresAt != peer.invitationExpiresAt ||
          previous.invitedProfileIds.join(',') !=
              peer.invitedProfileIds.join(',')) {
        _peerController.add(currentPeers);
      }
    } on FormatException {
      _messages.add({
        'type': 'discovery_error',
        'reason': 'Invalid discovery packet.',
      });
    } on TypeError {
      _messages.add({
        'type': 'discovery_error',
        'reason': 'Malformed discovery packet.',
      });
    }
  }

  void _accept(Socket socket) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    final subscription = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) => _receiveClientMessage(socket, line),
          onDone: () => _markDisconnected(socket),
          onError: (Object error) {
            _messages.add({'type': 'network_error', 'error': error.toString()});
            _markDisconnected(socket);
          },
        );
    _clientSubscriptions[socket] = subscription;
  }

  void _receiveClientMessage(Socket socket, String line) {
    if (line.length > 65536) {
      _send(socket, 'error', {'reason': 'Message is too large.'});
      socket.destroy();
      return;
    }
    try {
      final packet = jsonDecode(line) as Map<String, dynamic>;
      if (packet['version'] != protocol) {
        _send(socket, 'error', {'reason': 'Unsupported protocol version.'});
        socket.destroy();
        return;
      }
      if (packet['roomId'] != _roomId && packet['roomId'] != '') {
        _send(socket, 'error', {'reason': 'Room identifier mismatch.'});
        socket.destroy();
        return;
      }
      final sequence = (packet['sequence'] as num?)?.toInt();
      if (sequence == null || sequence <= (_lastClientSequences[socket] ?? 0)) {
        _send(socket, 'error', {'reason': 'Duplicate or invalid sequence.'});
        socket.destroy();
        return;
      }
      _lastClientSequences[socket] = sequence;
      _lastSeenAt[socket] = DateTime.now();
      final type = packet['type'];
      final payload = packet['payload'] as Map<String, dynamic>? ?? {};

      if (type == 'join_request') {
        _handleJoinRequest(socket, payload);
        return;
      }
      if (type == 'ping') {
        _send(socket, 'pong', {}, playerId: _socketPlayerIds[socket]);
        return;
      }
      final playerId = _socketPlayerIds[socket];
      if (playerId == null ||
          packet['playerId'] != playerId ||
          !_players.containsKey(playerId)) {
        _send(socket, 'error', {'reason': 'Player is not a room member.'});
        return;
      }

      switch (type) {
        case 'ready':
          if (_roomStatus != 'lobby') return;
          _players[playerId] = _players[playerId]!.copyWith(ready: true);
          _broadcastRoomState();
        case 'unready':
          if (_roomStatus != 'lobby') return;
          _players[playerId] = _players[playerId]!.copyWith(ready: false);
          _broadcastRoomState();
        case 'leave':
          _removeConnectedPlayer(playerId, reason: 'Player left the room.');
        case 'game_move_request':
          if (_roomStatus == 'playing') {
            _messages.add({
              'type': 'game_move_request',
              'playerId': playerId,
              'action': payload,
              'sequence': sequence,
            });
          }
        case 'friend_request':
          final requestId = payload['requestId'];
          final profileId = payload['profileId'];
          final username = payload['username'];
          final requestKey = '$playerId:$requestId';
          if (_profileId == null ||
              requestId is! String ||
              requestId.isEmpty ||
              profileId is! String ||
              !_validProfileId(profileId) ||
              username is! String ||
              _players[playerId]?.profileId != profileId ||
              _processedFriendRequests.contains(requestKey) ||
              _pendingFriendRequests.values.contains(socket)) {
            return;
          }
          _processedFriendRequests.add(requestKey);
          final hostRequestId = _randomId(24);
          _pendingFriendRequests[hostRequestId] = socket;
          _messages.add({
            'type': 'friend_request',
            'requestId': hostRequestId,
            'playerId': profileId,
            'username': username,
          });
        default:
          _send(socket, 'error', {
            'reason': 'Unknown or invalid message type.',
          });
      }
    } on FormatException {
      _messages.add({
        'type': 'protocol_error',
        'reason': 'Invalid JSON from client.',
      });
      socket.destroy();
    } on TypeError catch (error) {
      _messages.add({'type': 'protocol_error', 'reason': error.toString()});
      socket.destroy();
    }
  }

  void _handleJoinRequest(Socket socket, Map<String, dynamic> payload) {
    final username = _cleanUsername((payload['username'] ?? '').toString());
    final requestedRoom = payload['roomId']?.toString() ?? '';
    final inviteCode = (payload['inviteCode'] ?? '').toString().toUpperCase();
    final game = payload['game']?.toString() ?? '';
    final resumePlayerId = payload['resumePlayerId']?.toString();
    final resumeToken = payload['resumeToken']?.toString();

    if (resumePlayerId != null || resumeToken != null) {
      final player = _players[resumePlayerId];
      final tokenMatches =
          resumeToken != null &&
          resumeToken.isNotEmpty &&
          _resumeTokens[resumePlayerId] == resumeToken;
      if (player == null ||
          player.connected ||
          !tokenMatches ||
          inviteCode != _inviteCode ||
          game != _game ||
          (requestedRoom.isNotEmpty && requestedRoom != _roomId) ||
          _roomStatus == 'closed' ||
          connectedPlayerCount + _pendingSockets.length >= _maxPlayers) {
        _send(socket, 'join_result', {
          'accepted': false,
          'reason': 'This player session cannot be restored.',
        });
        socket.destroy();
        return;
      }

      final restoredPlayer = player.copyWith(connected: true, ready: false);
      _players[restoredPlayer.id] = restoredPlayer;
      _socketPlayerIds[socket] = restoredPlayer.id;
      _clientSockets[restoredPlayer.id] = socket;
      _send(socket, 'join_result', {
        'accepted': true,
        'playerId': restoredPlayer.id,
        'resumeToken': resumeToken,
        'players': _players.values.map((entry) => entry.toJson()).toList(),
        'status': _roomStatus,
        'snapshot': _authoritativeState,
        if (_isTournamentRoom) 'tournamentState': _tournamentState,
      }, playerId: restoredPlayer.id);
      _messages.add({'type': 'player_reconnected', ...restoredPlayer.toJson()});
      _broadcastRoomState();
      return;
    }

    final slotsInUse = connectedPlayerCount + _pendingSockets.length;
    String? rejection;
    if (username.isEmpty) {
      rejection = 'Enter a display name before joining.';
    } else if (inviteCode != _inviteCode || game != _game) {
      rejection = 'Wrong room code or game.';
    } else if (requestedRoom.isNotEmpty && requestedRoom != _roomId) {
      rejection = 'The room identifier does not match.';
    } else if (_roomStatus != 'lobby') {
      rejection = 'This game has already started.';
    } else if (slotsInUse >= _maxPlayers) {
      rejection = 'Room is full.';
    } else if (_players.values.any(
          (player) => player.username.toLowerCase() == username.toLowerCase(),
        ) ||
        _pendingUsernames.values.any(
          (pending) => pending.toLowerCase() == username.toLowerCase(),
        )) {
      rejection = 'A player with that display name is already registered.';
    }
    if (rejection != null) {
      _send(socket, 'join_result', {'accepted': false, 'reason': rejection});
      socket.destroy();
      return;
    }

    final requestId = _randomId();
    _pendingSockets[requestId] = socket;
    _pendingUsernames[requestId] = username;
    final profileId = payload['profileId'];
    _pendingProfileIds[requestId] =
        profileId is String && _validProfileId(profileId) ? profileId : null;
    _pendingIdsBySocket[socket] = requestId;
    _send(socket, 'join_pending', {
      'requestId': requestId,
      'hostUsername': _username,
    }, playerId: requestId);
    _messages.add({
      'type': 'join_request',
      'requestId': requestId,
      'playerId': requestId,
      'username': username,
    });
  }

  bool acceptPlayer(String requestId, {Map<String, dynamic>? tournamentState}) {
    final socket = _pendingSockets.remove(requestId);
    final username = _pendingUsernames.remove(requestId);
    final profileId = _pendingProfileIds.remove(requestId);
    _pendingIdsBySocket.remove(socket);
    if (socket == null || username == null || !isHost) return false;
    if (_roomStatus != 'lobby' || connectedPlayerCount >= _maxPlayers) {
      _send(socket, 'join_result', {
        'accepted': false,
        'reason': 'No player slots are available.',
      });
      socket.destroy();
      return false;
    }
    if (_isTournamentRoom && tournamentState == null) {
      _send(socket, 'join_result', {
        'accepted': false,
        'reason': 'Tournament state is unavailable.',
      });
      socket.destroy();
      return false;
    }
    if (tournamentState != null) {
      _tournamentState = Map<String, dynamic>.from(tournamentState);
    }
    final player = LanRoomPlayer(
      id: requestId,
      username: username,
      isHost: false,
      ready: false,
      connected: true,
      profileId: profileId,
    );
    _players[player.id] = player;
    _resumeTokens[player.id] = _randomId(40);
    _socketPlayerIds[socket] = player.id;
    _clientSockets[player.id] = socket;
    _send(socket, 'join_result', {
      'accepted': true,
      'playerId': player.id,
      'resumeToken': _resumeTokens[player.id],
      'players': _players.values.map((entry) => entry.toJson()).toList(),
      'status': _roomStatus,
      if (_isTournamentRoom) 'tournamentState': _tournamentState,
    }, playerId: player.id);
    _messages.add({'type': 'player_joined', ...player.toJson()});
    _broadcastRoomState();
    return true;
  }

  void rejectPlayer(
    String requestId, {
    String reason = 'Host rejected the request.',
  }) {
    final socket = _pendingSockets.remove(requestId);
    _pendingUsernames.remove(requestId);
    _pendingProfileIds.remove(requestId);
    if (socket == null) return;
    _pendingIdsBySocket.remove(socket);
    _send(socket, 'join_result', {'accepted': false, 'reason': reason});
    unawaited(socket.close());
    _messages.add({
      'type': 'player_rejected',
      'requestId': requestId,
      'reason': reason,
    });
  }

  Future<void> removePlayer(String playerId) async {
    if (!isHost) throw StateError('Only the host can remove a player.');
    final socket = _clientSockets[playerId];
    if (socket != null) {
      _send(socket, 'player_removed', {
        'reason': 'Removed by the host.',
      }, playerId: playerId);
      _markDisconnected(socket, remove: true);
      await socket.close();
    }
  }

  void setReady(bool ready) {
    if (isHost) {
      if (_roomStatus != 'lobby' || _hostPlayerId == null) return;
      _players[_hostPlayerId!] = _players[_hostPlayerId!]!.copyWith(
        ready: ready,
      );
      _broadcastRoomState();
      return;
    }
    if (!_clientJoined) {
      throw StateError('Join a room before changing readiness.');
    }
    _sendToHost(ready ? 'ready' : 'unready', {});
  }

  void startGame({required Map<String, dynamic> initialState}) {
    if (!isHost) throw StateError('Only the host can start the game.');
    if (!canStart) {
      throw StateError(
        'At least two connected players must be ready before starting.',
      );
    }
    _roomStatus = 'playing';
    _authoritativeState = Map<String, dynamic>.from(initialState);
    final payload = {
      'game': _game,
      'initialState': initialState,
      'players': _players.values.map((player) => player.toJson()).toList(),
    };
    for (final socket in _clientsForRoom) {
      _send(socket, 'game_start', payload, playerId: _socketPlayerIds[socket]);
    }
    _messages.add({'type': 'game_start', ...payload});
  }

  void startTournament({required Map<String, dynamic> state}) {
    if (!isHost || !_isTournamentRoom) {
      throw StateError('Only the tournament host can start registration.');
    }
    if (!canStartTournament) {
      throw StateError(
        'All approved tournament participants must be connected before starting.',
      );
    }
    final participants = state['participants'];
    final participantNames =
        participants is List
            ? participants
                .whereType<String>()
                .map((name) => name.toLowerCase())
                .toSet()
            : <String>{};
    final roomNames =
        _players.values.map((player) => player.username.toLowerCase()).toSet();
    if (participants is! List ||
        participants.length != _players.length ||
        participants.any((name) => name is! String) ||
        participantNames.length != participants.length ||
        participantNames.difference(roomNames).isNotEmpty ||
        roomNames.difference(participantNames).isNotEmpty) {
      throw StateError('Tournament roster does not match approved players.');
    }
    _roomStatus = 'playing';
    broadcastTournamentState(state);
    _broadcastRoomState();
  }

  void broadcastTournamentState(Map<String, dynamic> state) {
    if (!isHost || !_isTournamentRoom) {
      throw StateError(
        'Only the tournament host can synchronize tournament state.',
      );
    }
    _tournamentState = Map<String, dynamic>.from(state);
    final activeMatch = _activeTournamentMatchId;
    if (activeMatch != null && _tournamentMatchIsComplete(state, activeMatch)) {
      _activeTournamentMatchId = null;
    }
    final payload = {'state': _tournamentState};
    for (final socket in _clientsForRoom) {
      _send(
        socket,
        'tournament_state',
        payload,
        playerId: _socketPlayerIds[socket],
      );
    }
    _messages.add({'type': 'tournament_state', ...payload});
  }

  bool _tournamentMatchIsComplete(Map<String, dynamic> state, String matchId) {
    final rounds = state['rounds'];
    if (rounds is! List) return false;
    for (final rawRound in rounds) {
      if (rawRound is! List) continue;
      for (final rawMatch in rawRound) {
        if (rawMatch is Map &&
            rawMatch['id'] == matchId &&
            rawMatch['winner'] is String) {
          return true;
        }
      }
    }
    return false;
  }

  void completeTournamentMatch({
    required String matchId,
    required String result,
    required Map<String, dynamic> state,
  }) {
    if (!isHost || !_isTournamentRoom || _activeTournamentMatchId != matchId) {
      throw StateError('There is no active tournament match with that ID.');
    }
    final recordedResult = _tournamentMatchResult(state, matchId);
    if ((result == 'Draw' &&
            recordedResult != null &&
            recordedResult != 'Draw') ||
        (result != 'Draw' && recordedResult != result)) {
      throw StateError('The tournament state does not match the game result.');
    }
    _activeTournamentMatchId = null;
    broadcastTournamentState(state);
  }

  String? _tournamentMatchResult(Map<String, dynamic> state, String matchId) {
    final rounds = state['rounds'];
    if (rounds is! List) return null;
    for (final rawRound in rounds) {
      if (rawRound is! List) continue;
      for (final rawMatch in rawRound) {
        if (rawMatch is Map &&
            rawMatch['id'] == matchId &&
            rawMatch['winner'] is String) {
          return rawMatch['winner'] as String;
        }
      }
    }
    return null;
  }

  void startTournamentMatch({
    required String matchId,
    required Map<String, dynamic> initialState,
    required List<String> assignedPlayerIds,
  }) {
    if (!isHost || !_isTournamentRoom || _roomStatus != 'playing') {
      throw StateError(
        'Tournament matches can only start in an active tournament.',
      );
    }
    if (_activeTournamentMatchId != null) {
      throw StateError('Another tournament match is still active.');
    }
    if (matchId.trim().isEmpty ||
        assignedPlayerIds.length != 2 ||
        assignedPlayerIds.toSet().length != 2 ||
        assignedPlayerIds.any((id) => _players[id]?.connected != true)) {
      throw StateError('Both assigned match participants must be connected.');
    }
    _activeTournamentMatchId = matchId;
    _authoritativeState = Map<String, dynamic>.from(initialState);
    final payload = {
      'matchId': matchId,
      'initialState': initialState,
      'assignedPlayerIds': assignedPlayerIds,
      'players': _players.values.map((player) => player.toJson()).toList(),
    };
    for (final socket in _clientsForRoom) {
      _send(
        socket,
        'tournament_match_start',
        payload,
        playerId: _socketPlayerIds[socket],
      );
    }
    _messages.add({'type': 'tournament_match_start', ...payload});
  }

  Iterable<Socket> get _clientsForRoom => _clientSockets.values;

  void sendAction(Map<String, dynamic> action) {
    if (isHost) {
      throw StateError('Host actions must be applied locally then broadcast.');
    }
    if (!_clientJoined) throw StateError('Join a room before sending actions.');
    _sendToHost('game_move_request', action);
  }

  void broadcastGameMove(Map<String, dynamic> action) {
    if (!isHost || _roomStatus != 'playing') {
      throw StateError('Only the host can broadcast moves in an active game.');
    }
    for (final socket in _clientsForRoom) {
      _send(socket, 'game_move', action, playerId: _socketPlayerIds[socket]);
    }
    _messages.add({'type': 'game_move', ...action});
  }

  void broadcastState(Map<String, dynamic> state) {
    if (!isHost) {
      throw StateError('Only the host broadcasts authoritative state.');
    }
    _authoritativeState = Map<String, dynamic>.from(state);
    for (final socket in _clientsForRoom) {
      _send(socket, 'game_state', {
        'state': state,
      }, playerId: _socketPlayerIds[socket]);
    }
    _messages.add({'type': 'game_state', 'state': state});
  }

  void rejectAction({
    required String playerId,
    required String requestId,
    required String reason,
  }) {
    if (!isHost) {
      throw StateError('Only the host can reject a game action.');
    }
    final socket = _clientSockets[playerId];
    final player = _players[playerId];
    if (socket == null || player == null || !player.connected) return;
    _send(socket, 'action_rejected', {
      'requestId': requestId,
      'reason': reason,
    }, playerId: playerId);
    _messages.add({
      'type': 'action_rejected',
      'playerId': playerId,
      'requestId': requestId,
      'reason': reason,
    });
  }

  Future<bool> join({
    required LanPeer peer,
    required String inviteCode,
    required String game,
    required String username,
    String? profileId,
    bool shareProfileOnLan = true,
  }) async {
    final canResumeSession =
        _clientPlayerId != null &&
        _clientResumeToken != null &&
        _lastJoinGame == game &&
        _lastJoinInviteCode == inviteCode.trim().toUpperCase() &&
        (_lastPeer?.roomId == peer.roomId ||
            _lastPeer?.roomId.isEmpty == true ||
            peer.roomId.isEmpty);
    if (!canResumeSession) {
      _clientPlayerId = null;
      _clientResumeToken = null;
    }
    await _clientSubscription?.cancel();
    await _client?.close();
    _lastJoinError = null;
    _clientJoined = false;
    _clientJoinPending = false;
    _roomId = peer.roomId;
    _clientSequence = 0;
    _lastHostSequence = 0;
    _lastPeer = peer;
    _lastJoinInviteCode = inviteCode.trim().toUpperCase();
    _lastJoinGame = game;
    _lastJoinUsername = _cleanUsername(username);
    _lastJoinProfileId = profileId;
    _lastJoinShareProfile = shareProfileOnLan;
    _profileId = _validProfileId(profileId) ? profileId : null;

    try {
      _client = await Socket.connect(
        peer.address,
        peer.port,
        timeout: const Duration(seconds: 5),
      );
      _client!.setOption(SocketOption.tcpNoDelay, true);
      final completer = Completer<bool>();
      _clientSubscription = _client!
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) => _receiveHostMessage(line, completer),
            onError: (Object _) {
              if (!completer.isCompleted) {
                _lastJoinError =
                    'Connection failed. Check that the host is on your local network.';
                completer.complete(false);
              } else {
                _reportConnectionLost('Connection to the host was lost.');
              }
            },
            onDone: () {
              if (!completer.isCompleted) {
                _lastJoinError =
                    'Host disconnected before approving the request.';
                completer.complete(false);
              } else {
                _reportConnectionLost('Connection to the host was lost.');
              }
            },
          );

      _sendToHost('join_request', {
        'inviteCode': inviteCode.trim().toUpperCase(),
        'game': game,
        'username': _cleanUsername(username),
        'roomId': peer.roomId,
        if (shareProfileOnLan && _validProfileId(profileId))
          'profileId': profileId,
        if (canResumeSession) ...{
          'resumePlayerId': _clientPlayerId,
          'resumeToken': _clientResumeToken,
        },
      });
      _startClientHeartbeat();
      return await completer.future.timeout(
        _joinApprovalTimeout,
        onTimeout: () {
          _lastJoinError =
              'The host did not respond before the request expired.';
          _client?.destroy();
          return false;
        },
      );
    } on SocketException {
      _lastJoinError =
          'Network error. Check that the host is on your local network.';
      return false;
    } on TimeoutException {
      _lastJoinError = 'Connection timed out.';
      return false;
    }
  }

  Future<bool> reconnect() {
    if (!canReconnect) {
      throw StateError('There is no disconnected room identity to restore.');
    }
    return join(
      peer: _lastPeer!,
      inviteCode: _lastJoinInviteCode!,
      game: _lastJoinGame!,
      username: _lastJoinUsername!,
      profileId: _lastJoinProfileId,
      shareProfileOnLan: _lastJoinShareProfile,
    );
  }

  Future<void> disconnectForReconnect() async {
    if (!_clientJoined ||
        _clientPlayerId == null ||
        _clientResumeToken == null) {
      throw StateError('There is no active player session to suspend.');
    }
    _clientHeartbeat?.cancel();
    _clientHeartbeat = null;
    await _clientSubscription?.cancel();
    _clientSubscription = null;
    _client?.destroy();
    _client = null;
    _clientJoined = false;
    _clientJoinPending = false;
    _messages.add({
      'type': 'connection_lost',
      'reason': 'Connection suspended; match identity retained for recovery.',
    });
  }

  void _receiveHostMessage(String line, Completer<bool> joinCompleter) {
    if (line.length > 65536) {
      _lastJoinError = 'Host message was too large.';
      _client?.destroy();
      return;
    }
    try {
      final packet = jsonDecode(line) as Map<String, dynamic>;
      if (packet['version'] != protocol) {
        _lastJoinError = 'Host uses an unsupported protocol version.';
        _client?.destroy();
        return;
      }
      final roomId = packet['roomId']?.toString() ?? '';
      if (_roomId != null && _roomId!.isNotEmpty && roomId != _roomId) {
        _lastJoinError = 'Received a message for a different room.';
        _client?.destroy();
        return;
      }
      _roomId = roomId;
      final sequence = (packet['sequence'] as num?)?.toInt();
      if (sequence == null || sequence <= _lastHostSequence) return;
      _lastHostSequence = sequence;
      final type = packet['type']?.toString() ?? '';
      final payload = packet['payload'] as Map<String, dynamic>? ?? {};
      if (type == 'pong') _lastHostMessage = DateTime.now();

      if (type == 'join_pending') {
        _clientJoinPending = true;
      } else if (type == 'join_result') {
        if (payload['accepted'] == true) {
          _clientJoined = true;
          _clientJoinPending = false;
          _clientPlayerId = packet['playerId']?.toString();
          _clientResumeToken = payload['resumeToken']?.toString();
          _lastJoinError = null;
          _replacePlayers(payload['players']);
          _roomStatus = (payload['status'] ?? 'lobby').toString();
          final tournamentState = payload['tournamentState'];
          if (tournamentState is Map<String, dynamic>) {
            _tournamentState = Map<String, dynamic>.from(tournamentState);
            _isTournamentRoom = true;
            _tournamentId = tournamentState['id']?.toString();
            _tournamentName = tournamentState['name']?.toString();
            _tournamentFormat = tournamentState['format']?.toString();
          }
          if (!joinCompleter.isCompleted) joinCompleter.complete(true);
        } else {
          _lastJoinError =
              (payload['reason'] ?? 'Host rejected the request.').toString();
          _clientJoinPending = false;
          if (!joinCompleter.isCompleted) joinCompleter.complete(false);
        }
      } else if (type == 'room_state') {
        _replacePlayers(payload['players']);
        _roomStatus = (payload['status'] ?? _roomStatus).toString();
      } else if (type == 'game_start') {
        _roomStatus = 'playing';
      } else if (type == 'tournament_state') {
        final state = payload['state'];
        if (state is Map<String, dynamic>) {
          _tournamentState = Map<String, dynamic>.from(state);
        }
      } else if (type == 'tournament_match_start') {
        _roomStatus = 'playing';
        _activeTournamentMatchId = payload['matchId']?.toString();
      } else if (type == 'room_closed') {
        _roomStatus = 'closed';
        _lastJoinError = 'The host closed the room.';
      } else if (type == 'player_removed') {
        _lastJoinError = (payload['reason'] ?? 'Host removed you.').toString();
        _reportConnectionLost(_lastJoinError!);
      } else if (type == 'error') {
        _lastJoinError = (payload['reason'] ?? 'Protocol error.').toString();
      } else if (type == 'friend_request_result') {
        final hostProfileId = payload['hostProfileId'];
        if (payload['accepted'] == true &&
            (hostProfileId is! String || !_validProfileId(hostProfileId))) {
          payload['accepted'] = false;
          payload['reason'] = 'Host did not share a valid GameHub ID.';
        }
      }
      _messages.add({
        'type': type,
        ...payload,
        'playerId': packet['playerId'],
        'roomId': roomId,
        'sequence': sequence,
      });
    } on FormatException {
      _lastJoinError = 'Host sent an invalid response.';
      _client?.destroy();
    } on TypeError {
      _lastJoinError = 'The host sent a malformed response.';
      _client?.destroy();
    }
  }

  void _replacePlayers(Object? rawPlayers) {
    if (rawPlayers is! List) return;
    _players
      ..clear()
      ..addEntries(
        rawPlayers.whereType<Map<String, dynamic>>().map((json) {
          final player = LanRoomPlayer.fromJson(json);
          return MapEntry(player.id, player);
        }),
      );
  }

  void _sendToHost(String type, Map<String, dynamic> payload) {
    final socket = _client;
    if (socket == null) throw StateError('No host connection is active.');
    _clientSequence++;
    socket.write(
      '${jsonEncode({'version': protocol, 'roomId': _roomId ?? '', 'playerId': _clientPlayerId, 'sequence': _clientSequence, 'type': type, 'payload': payload})}\n',
    );
  }

  void _send(
    Socket socket,
    String type,
    Map<String, dynamic> payload, {
    String? playerId,
  }) {
    final sequence = (_serverSequences[socket] ?? 0) + 1;
    _serverSequences[socket] = sequence;
    socket.write(
      '${jsonEncode({'version': protocol, 'roomId': _roomId ?? '', 'playerId': playerId, 'sequence': sequence, 'type': type, 'payload': payload})}\n',
    );
  }

  void _broadcastRoomState() {
    final payload = {
      'players': _players.values.map((player) => player.toJson()).toList(),
      'status': _roomStatus,
      'maxPlayers': _maxPlayers,
    };
    for (final socket in _clientsForRoom) {
      _send(socket, 'room_state', payload, playerId: _socketPlayerIds[socket]);
    }
    _messages.add({'type': 'room_state', ...payload});
  }

  void _removeConnectedPlayer(String playerId, {required String reason}) {
    final username = _players[playerId]?.username;
    final socket = _clientSockets.remove(playerId);
    if (socket != null) {
      _pendingFriendRequests.removeWhere((_, pending) => pending == socket);
      _socketPlayerIds.remove(socket);
      _lastClientSequences.remove(socket);
      _lastSeenAt.remove(socket);
      _clientSubscriptions.remove(socket)?.cancel();
    }
    _players.remove(playerId);
    _resumeTokens.remove(playerId);
    _messages.add({
      'type': 'player_left',
      'playerId': playerId,
      'username': username,
      'reason': reason,
    });
    _broadcastRoomState();
    if (socket != null && !_stopping) unawaited(socket.close());
  }

  void _markDisconnected(Socket socket, {bool remove = false}) {
    final requestId = _pendingIdsBySocket.remove(socket);
    if (requestId != null) {
      _pendingSockets.remove(requestId);
      _pendingUsernames.remove(requestId);
      _pendingProfileIds.remove(requestId);
      _messages.add({
        'type': 'join_request_disconnected',
        'requestId': requestId,
      });
    }
    final playerId = _socketPlayerIds.remove(socket);
    if (playerId != null && _players.containsKey(playerId)) {
      final username = _players[playerId]?.username;
      if (remove) {
        _players.remove(playerId);
        _resumeTokens.remove(playerId);
      } else {
        _players[playerId] = _players[playerId]!.copyWith(connected: false);
      }
      _clientSockets.remove(playerId);
      _messages.add({
        'type': 'player_disconnected',
        'playerId': playerId,
        'username': username,
      });
      _broadcastRoomState();
    }
    _clientSubscriptions.remove(socket)?.cancel();
    _lastClientSequences.remove(socket);
    _serverSequences.remove(socket);
    _lastSeenAt.remove(socket);
  }

  void _startClientHeartbeat() {
    _clientHeartbeat?.cancel();
    _lastHostMessage = DateTime.now();
    _clientHeartbeat = Timer.periodic(_heartbeatInterval, (_) {
      final lastMessage = _lastHostMessage;
      if (lastMessage != null &&
          DateTime.now().difference(lastMessage) > _heartbeatTimeout) {
        _client?.destroy();
        _reportConnectionLost('Host heartbeat timed out.');
        return;
      }
      if (_client != null) _sendToHost('ping', {});
    });
  }

  void _reportConnectionLost(String reason) {
    if (!_clientJoined && !_clientJoinPending) return;
    _clientJoined = false;
    _clientJoinPending = false;
    _clientHeartbeat?.cancel();
    _clientHeartbeat = null;
    _messages.add({'type': 'connection_lost', 'reason': reason});
  }

  String _cleanUsername(String username) => username
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .substring(
        0,
        min(18, username.trim().replaceAll(RegExp(r'\s+'), ' ').length),
      );

  Future<void> leaveRoom() async {
    if (_clientJoined) {
      try {
        _sendToHost('leave', {});
      } on StateError {
        // The socket may already have been closed by the host.
      }
    }
    await stop();
  }

  Future<void> stop() async {
    _stopping = true;
    if (isHost && _roomStatus != 'closed') {
      _roomStatus = 'closed';
      for (final socket in _clientsForRoom) {
        _send(socket, 'room_closed', {
          'reason': 'Host closed the room.',
        }, playerId: _socketPlayerIds[socket]);
      }
      for (final socket in _pendingSockets.values) {
        _send(socket, 'room_closed', {'reason': 'Host closed the room.'});
      }
    } else if (_clientJoined) {
      try {
        _sendToHost('leave', {});
      } on StateError {
        // The host may have already disconnected.
      }
    }

    _announce?.cancel();
    _announce = null;
    _peerExpiry?.cancel();
    _peerExpiry = null;
    _clientHeartbeat?.cancel();
    _clientHeartbeat = null;
    _hostHeartbeat?.cancel();
    _hostHeartbeat = null;
    _udp?.close();
    _udp = null;

    await _clientSubscription?.cancel();
    _clientSubscription = null;
    await _client?.close();
    _client = null;
    await _server?.close();
    _server = null;

    for (final subscription in _clientSubscriptions.values.toList()) {
      await subscription.cancel();
    }
    for (final socket in {
      ..._clientSockets.values,
      ..._pendingSockets.values,
    }) {
      await socket.close();
    }

    _clientSubscriptions.clear();
    _clientSockets.clear();
    _pendingSockets.clear();
    _resumeTokens.clear();
    _pendingUsernames.clear();
    _pendingProfileIds.clear();
    _pendingIdsBySocket.clear();
    _pendingFriendRequests.clear();
    _processedFriendRequests.clear();
    _socketPlayerIds.clear();
    _lastClientSequences.clear();
    _serverSequences.clear();
    _lastSeenAt.clear();
    _players.clear();
    _peers.clear();
    _peerSeenAt.clear();
    _tournamentPeers.clear();
    _tournamentPeerSeenAt.clear();
    _peerController.add([]);
    _tournamentPeerController.add([]);
    _inviteCode = null;
    _game = null;
    _profileId = null;
    _lastJoinProfileId = null;
    _lastJoinShareProfile = true;
    _invitedProfileIds.clear();
    _invitationExpiresAt = null;
    _roomId = null;
    _hostPlayerId = null;
    _clientPlayerId = null;
    _clientResumeToken = null;
    _lastPeer = null;
    _lastJoinInviteCode = null;
    _lastJoinGame = null;
    _lastJoinUsername = null;
    _authoritativeState = null;
    _tournamentState = null;
    _tournamentId = null;
    _tournamentName = null;
    _tournamentFormat = null;
    _activeTournamentMatchId = null;
    _isTournamentRoom = false;
    _discoverable = true;
    _hostAddresses = [];
    _roomStatus = 'closed';
    _clientJoined = false;
    _clientJoinPending = false;
    _lastJoinError = null;
    _stopping = false;
  }

  Future<void> dispose() async {
    await stop();
    await _peerController.close();
    await _tournamentPeerController.close();
    await _messages.close();
  }

  bool _validProfileId(String? value) =>
      value != null && RegExp(r'^GH-[A-F0-9]{16}$').hasMatch(value);
}
