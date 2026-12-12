import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gamehub_by_komic/services/lan_game_service.dart';
import 'package:gamehub_by_komic/services/tournament_service.dart';

void main() {
  test(
    'LAN tournament advertisements are discovered without address UI data',
    () async {
      final host = LanGameService();
      final observer = LanGameService();
      addTearDown(host.dispose);
      addTearDown(observer.dispose);

      final discovered = Completer<LanTournamentPeer>();
      final subscription = observer.tournaments.listen((tournaments) {
        if (tournaments.isNotEmpty && !discovered.isCompleted) {
          discovered.complete(tournaments.first);
        }
      });
      addTearDown(subscription.cancel);
      await observer.startDiscovery(username: 'Observer');
      final tournament = TournamentService(
        id: 'discover-me',
        name: 'Nearby Cup',
        game: 'Checkers',
        players: ['Host'],
        host: 'Host',
        maxParticipants: 16,
        lanHosted: true,
      );
      await host.startTournamentHost(
        username: 'Host',
        tournamentId: tournament.id,
        tournamentName: tournament.name,
        game: tournament.game,
        format: tournament.format,
        maxParticipants: tournament.maxParticipants,
        state: tournament.toJson(),
      );

      final advertisement = await discovered.future.timeout(
        const Duration(seconds: 6),
      );
      expect(advertisement.name, 'Nearby Cup');
      expect(advertisement.hostUsername, 'Host');
      expect(advertisement.game, 'Checkers');
      expect(advertisement.format, TournamentService.singleElimination);
      expect(advertisement.maxParticipants, 16);
      expect(advertisement.peer.address, isNotEmpty);
    },
  );

  test(
    'shares LAN player IDs and routes friend requests to the host',
    () async {
      const hostProfileId = 'GH-AAAAAAAAAAAAAAAA';
      const guestProfileId = 'GH-BBBBBBBBBBBBBBBB';
      final host = LanGameService();
      final guest = LanGameService();
      final observer = LanGameService();
      addTearDown(host.dispose);
      addTearDown(guest.dispose);
      addTearDown(observer.dispose);

      await observer.startDiscovery(username: 'Observer');
      final discovered = Completer<LanPeer>();
      final peerSubscription = observer.peers.listen((peers) {
        final invitation = peers.cast<LanPeer?>().firstWhere(
          (peer) =>
              peer?.hostProfileId == hostProfileId &&
              peer!.invitedProfileIds.contains(guestProfileId),
          orElse: () => null,
        );
        if (invitation != null && !discovered.isCompleted) {
          discovered.complete(invitation);
        }
      });
      addTearDown(peerSubscription.cancel);

      final code = await host.startHost(
        username: 'Host',
        game: 'Chess',
        profileId: hostProfileId,
      );
      host.inviteFriend(guestProfileId);
      final peer = await discovered.future.timeout(const Duration(seconds: 6));
      expect(peer.hostProfileId, hostProfileId);

      final request = Completer<String>();
      final hostSubscription = host.messages.listen((event) {
        if (event['type'] == 'join_request' && !request.isCompleted) {
          request.complete(event['requestId'] as String);
        }
      });
      addTearDown(hostSubscription.cancel);
      final joined = guest.join(
        peer: peer,
        inviteCode: code,
        game: 'Chess',
        username: 'Guest',
        profileId: guestProfileId,
      );
      final requestId = await request.future.timeout(
        const Duration(seconds: 2),
      );
      expect(host.acceptPlayer(requestId), isTrue);
      expect(await joined, isTrue);
      expect(
        host.players
            .singleWhere((player) => player.username == 'Guest')
            .profileId,
        guestProfileId,
      );
      expect(
        guest.players
            .singleWhere((player) => player.username == 'Host')
            .profileId,
        hostProfileId,
      );

      final friendRequest = Completer<Map<String, dynamic>>();
      final friendSubscription = host.messages.listen((event) {
        if (event['type'] == 'friend_request' && !friendRequest.isCompleted) {
          friendRequest.complete(event);
        }
      });
      addTearDown(friendSubscription.cancel);
      guest.sendFriendRequest(profileId: guestProfileId, username: 'Guest');
      final incoming = await friendRequest.future.timeout(
        const Duration(seconds: 2),
      );
      expect(incoming['playerId'], guestProfileId);

      final response = Completer<Map<String, dynamic>>();
      final responseSubscription = guest.messages.listen((event) {
        if (event['type'] == 'friend_request_result' && !response.isCompleted) {
          response.complete(event);
        }
      });
      addTearDown(responseSubscription.cancel);
      expect(
        host.respondToFriendRequest(
          incoming['requestId'] as String,
          accepted: true,
        ),
        isTrue,
      );
      expect(
        (await response.future.timeout(const Duration(seconds: 2)))['accepted'],
        isTrue,
      );
    },
  );

  test(
    'hosts and synchronizes a LAN tournament and engine match state',
    () async {
      final host = LanGameService();
      final player = LanGameService();
      final duplicateName = LanGameService();
      addTearDown(host.dispose);
      addTearDown(player.dispose);
      addTearDown(duplicateName.dispose);

      final tournament = TournamentService(
        id: 'lan-final',
        name: 'LAN Finals',
        game: 'Chess',
        players: ['Host'],
        host: 'Host',
        maxParticipants: 8,
        lanHosted: true,
      );
      final code = await host.startTournamentHost(
        username: 'Host',
        tournamentId: tournament.id,
        tournamentName: tournament.name,
        game: tournament.game,
        format: tournament.format,
        maxParticipants: tournament.maxParticipants,
        state: tournament.toJson(),
      );
      expect(host.maxPlayers, 8);

      final peer = LanPeer(
        username: 'Host',
        address: InternetAddress.loopbackIPv4.address,
        port: host.hostPort,
        game: 'Chess',
        inviteCode: code,
        maxPlayers: 8,
        roomId: host.roomId!,
      );
      final joinRequest = Completer<String>();
      final hostSubscription = host.messages.listen((event) {
        if (event['type'] == 'join_request' && !joinRequest.isCompleted) {
          joinRequest.complete(event['requestId'] as String);
        }
      });
      addTearDown(hostSubscription.cancel);

      final joinFuture = player.join(
        peer: peer,
        inviteCode: code,
        game: 'Chess',
        username: 'Guest',
      );
      final requestId = await joinRequest.future.timeout(
        const Duration(seconds: 2),
      );
      expect(tournament.addParticipant('Guest'), isTrue);
      expect(
        host.acceptPlayer(requestId, tournamentState: tournament.toJson()),
        isTrue,
      );
      expect(await joinFuture, isTrue);
      expect(player.tournamentState?['participants'], ['Host', 'Guest']);

      expect(
        await duplicateName.join(
          peer: peer,
          inviteCode: code,
          game: 'Chess',
          username: 'Guest',
        ),
        isFalse,
      );
      expect(duplicateName.lastJoinError, contains('already registered'));

      tournament.start();
      final activeRoom = Completer<void>();
      final playerSubscription = player.messages.listen((event) {
        if (event['type'] == 'room_state' &&
            event['status'] == 'playing' &&
            !activeRoom.isCompleted) {
          activeRoom.complete();
        }
      });
      addTearDown(playerSubscription.cancel);
      host.startTournament(state: tournament.toJson());
      await activeRoom.future.timeout(const Duration(seconds: 2));
      expect(host.canStartTournament, isFalse);
      expect(player.roomStatus, 'playing');

      final match = tournament.rounds.single.single;
      final matchStart = Completer<void>();
      final matchSubscription = player.messages.listen((event) {
        if (event['type'] == 'tournament_match_start' &&
            event['matchId'] == match.id &&
            !matchStart.isCompleted) {
          matchStart.complete();
        }
      });
      addTearDown(matchSubscription.cancel);
      host.startTournamentMatch(
        matchId: match.id,
        initialState: {
          'game': 'Chess',
          'engine': {'fen': 'initial'},
        },
        assignedPlayerIds: [host.hostPlayerId!, player.clientPlayerId!],
      );
      await matchStart.future.timeout(const Duration(seconds: 2));
      expect(host.activeTournamentMatchId, match.id);

      expect(
        () => host.completeTournamentMatch(
          matchId: match.id,
          result: 'Host',
          state: tournament.toJson(),
        ),
        throwsStateError,
      );
      expect(host.activeTournamentMatchId, match.id);
      expect(tournament.recordWinner(match.id, 'Guest'), isTrue);
      final resultSynchronized = Completer<void>();
      final resultSubscription = player.messages.listen((event) {
        if (event['type'] == 'tournament_state' &&
            !resultSynchronized.isCompleted) {
          resultSynchronized.complete();
        }
      });
      addTearDown(resultSubscription.cancel);
      host.completeTournamentMatch(
        matchId: match.id,
        result: 'Guest',
        state: tournament.toJson(),
      );
      await resultSynchronized.future.timeout(const Duration(seconds: 2));
      expect(host.activeTournamentMatchId, isNull);
      expect(player.tournamentState?['rounds'], isNotNull);
    },
  );

  test(
    'hosts a coded room, rejects invalid/full joins, and syncs host state',
    () async {
      final host = LanGameService();
      final player = LanGameService();
      final extraPlayer = LanGameService();
      addTearDown(host.dispose);
      addTearDown(player.dispose);
      addTearDown(extraPlayer.dispose);

      final hostEvents = <Map<String, dynamic>>[];
      final playerEvents = <Map<String, dynamic>>[];
      final hostSubscription = host.messages.listen(hostEvents.add);
      final playerSubscription = player.messages.listen(playerEvents.add);
      addTearDown(hostSubscription.cancel);
      addTearDown(playerSubscription.cancel);

      final code = await host.startHost(
        username: 'Host',
        game: 'Chess',
        maxPlayers: 2,
      );
      expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{6}$')));
      final peer = LanPeer(
        username: 'Host',
        address: InternetAddress.loopbackIPv4.address,
        port: host.hostPort,
        game: 'Chess',
        inviteCode: code,
      );

      expect(
        await extraPlayer.join(
          peer: peer,
          inviteCode: 'BAD123',
          game: 'Chess',
          username: 'Intruder',
        ),
        isFalse,
      );
      await extraPlayer.stop();

      final requestReceived = Completer<String>();
      final pendingReceived = Completer<void>();
      final requestSubscription = host.messages.listen((event) {
        if (event['type'] == 'join_request' && !requestReceived.isCompleted) {
          requestReceived.complete(event['requestId'] as String);
        }
      });
      final pendingSubscription = player.messages.listen((event) {
        if (event['type'] == 'join_pending' && !pendingReceived.isCompleted) {
          pendingReceived.complete();
        }
      });
      addTearDown(requestSubscription.cancel);
      addTearDown(pendingSubscription.cancel);
      final joinFuture = player.join(
        peer: peer,
        inviteCode: code,
        game: 'Chess',
        username: 'Guest',
      );
      final requestId = await requestReceived.future.timeout(
        const Duration(seconds: 2),
      );
      await pendingReceived.future.timeout(const Duration(seconds: 2));
      expect(player.isClientJoinPending, isTrue);
      expect(host.canStart, isFalse);
      host.acceptPlayer(requestId);
      expect(await joinFuture, isTrue);
      expect(host.connectedPlayerCount, 2);
      expect(
        hostEvents.any((event) => event['type'] == 'player_joined'),
        isTrue,
      );

      await extraPlayer.startDiscovery(username: 'Second guest');
      await extraPlayer.startDiscovery(username: 'Second guest');
      expect(
        await extraPlayer.join(
          peer: peer,
          inviteCode: code,
          game: 'Chess',
          username: 'Second guest',
        ),
        isFalse,
      );
      expect(
        playerEvents.any((event) => event['type'] == 'game_state'),
        isFalse,
      );

      expect(
        () => host.startGame(initialState: {'fen': 'initial'}),
        throwsStateError,
      );
      host.setReady(true);
      final guestReady = Completer<void>();
      final readySubscription = host.messages.listen((event) {
        if (event['type'] == 'room_state' &&
            host.players.any((entry) => entry.id == requestId && entry.ready) &&
            !guestReady.isCompleted) {
          guestReady.complete();
        }
      });
      addTearDown(readySubscription.cancel);
      player.setReady(true);
      await guestReady.future.timeout(const Duration(seconds: 2));
      expect(host.canStart, isTrue);

      final gameStarted = Completer<void>();
      final stateSubscription = player.messages.listen((event) {
        if (event['type'] == 'game_start' && !gameStarted.isCompleted) {
          gameStarted.complete();
        }
      });
      addTearDown(stateSubscription.cancel);
      host.startGame(initialState: {'fen': 'initial', 'turn': 0});
      await gameStarted.future.timeout(const Duration(seconds: 2));
      expect(player.roomStatus, 'playing');

      final actionRequest = Completer<void>();
      final actionSubscription = host.messages.listen((event) {
        if (event['type'] == 'game_move_request' &&
            !actionRequest.isCompleted) {
          actionRequest.complete();
        }
      });
      final actionRejected = Completer<void>();
      final rejectionSubscription = player.messages.listen((event) {
        if (event['type'] == 'action_rejected' && !actionRejected.isCompleted) {
          actionRejected.complete();
        }
      });
      addTearDown(actionSubscription.cancel);
      addTearDown(rejectionSubscription.cancel);
      player.sendAction({
        'requestId': 'invalid-action-1',
        'kind': 'chess',
        'san': 'Qh8',
      });
      await actionRequest.future.timeout(const Duration(seconds: 2));
      host.rejectAction(
        playerId: requestId,
        requestId: 'invalid-action-1',
        reason: 'Illegal move.',
      );
      await actionRejected.future.timeout(const Duration(seconds: 2));

      final stateReceived = Completer<void>();
      final stateSubscription2 = player.messages.listen((event) {
        if (event['type'] == 'game_state' && !stateReceived.isCompleted) {
          stateReceived.complete();
        }
      });
      addTearDown(stateSubscription2.cancel);
      host.broadcastState({'fen': 'updated', 'turn': 1});
      await stateReceived.future.timeout(const Duration(seconds: 2));
      expect(
        playerEvents.any((event) => event['type'] == 'game_state'),
        isTrue,
      );

      final disconnectedFromMatch = Completer<void>();
      final reconnectApproved = Completer<void>();
      final recoverySubscription = host.messages.listen((event) {
        if (event['type'] == 'player_disconnected' &&
            event['playerId'] == requestId &&
            !disconnectedFromMatch.isCompleted) {
          disconnectedFromMatch.complete();
        }
        if (event['type'] == 'player_reconnected' &&
            event['id'] == requestId &&
            !reconnectApproved.isCompleted) {
          reconnectApproved.complete();
        }
      });
      addTearDown(recoverySubscription.cancel);
      await player.disconnectForReconnect();
      await disconnectedFromMatch.future.timeout(const Duration(seconds: 2));
      expect(
        () => player.sendAction({'kind': 'chess', 'san': 'e4'}),
        throwsStateError,
      );
      expect(await player.reconnect(), isTrue);
      await reconnectApproved.future.timeout(const Duration(seconds: 2));
      expect(player.roomStatus, 'playing');
      expect(host.connectedPlayerCount, 2);
      expect(
        playerEvents
            .where((event) => event['type'] == 'join_result')
            .last['snapshot'],
        {'fen': 'updated', 'turn': 1},
      );

      final disconnected = Completer<void>();
      final disconnectSubscription = player.messages.listen((event) {
        if (event['type'] == 'connection_lost' && !disconnected.isCompleted) {
          disconnected.complete();
        }
      });
      addTearDown(disconnectSubscription.cancel);
      await host.stop();
      await disconnected.future.timeout(const Duration(seconds: 2));
    },
  );
}
