import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/player_experience.dart';
import '../services/lan_game_service.dart';
import '../services/player_experience_service.dart';
import 'room_screen.dart';
import 'tournaments_screen.dart';

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({
    super.key,
    required this.username,
    required this.profileId,
    required this.experienceService,
  });

  final String username;
  final String profileId;
  final PlayerExperienceService experienceService;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  late final LanGameService _lanService = LanGameService();
  StreamSubscription<List<LanPeer>>? _peerSubscription;
  StreamSubscription<List<LanTournamentPeer>>? _tournamentSubscription;
  List<LanPeer> _peers = [];
  List<LanTournamentPeer> _tournaments = [];
  final Set<String> _dismissedInvitations = {};
  String? _error;
  bool _discovering = false;

  @override
  void initState() {
    super.initState();
    _peerSubscription = _lanService.peers.listen((peers) {
      if (mounted) setState(() => _peers = peers);
    });
    _tournamentSubscription = _lanService.tournaments.listen((tournaments) {
      if (mounted) setState(() => _tournaments = tournaments);
    });
    unawaited(_startDiscovery());
  }

  Future<void> _startDiscovery() async {
    if (!widget.experienceService.settings.lanDiscoverable) {
      if (mounted) {
        setState(() {
          _discovering = false;
          _error = 'Nearby game discovery is disabled in Settings.';
        });
      }
      return;
    }
    try {
      await _lanService.startDiscovery(
        username: widget.username,
        profileId:
            widget.experienceService.settings.shareProfileOnLan &&
                    widget.experienceService.settings.profileVisibility !=
                        'private'
                ? widget.profileId
                : null,
      );
      if (mounted) setState(() => _discovering = true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Nearby games are unavailable right now.');
      }
    }
  }

  Future<void> _addFriend() async {
    final idController = TextEditingController();
    final nameController = TextEditingController();
    final add = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Add a friend'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'GameHub ID'),
                ),
                TextField(
                  controller: nameController,
                  maxLength: 18,
                  decoration: const InputDecoration(labelText: 'Display name'),
                ),
                const Text(
                  'IDs are local identifiers, not verified online accounts. Confirm the ID with your friend.',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save friend'),
              ),
            ],
          ),
    );
    if (add != true || !mounted) {
      idController.dispose();
      nameController.dispose();
      return;
    }
    try {
      await widget.experienceService.addFriend(
        idController.text.trim().toUpperCase(),
        username: nameController.text,
      );
      if (mounted) _showMessage('Friend saved on this device.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      idController.dispose();
      nameController.dispose();
    }
  }

  Future<void> _removeFriend(String id, String name) async {
    final remove = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text('Remove $name?'),
            content: const Text(
              'This only removes the saved local friend entry.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Remove'),
              ),
            ],
          ),
    );
    if (remove != true || !mounted) return;
    try {
      await widget.experienceService.removeFriend(id);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not remove friend: $error');
    }
  }

  Future<void> _respondToFriendRequest(
    FriendRequest request,
    bool accept,
  ) async {
    try {
      if (accept) {
        await widget.experienceService.acceptFriendRequest(request.id);
        if (mounted) _showMessage('${request.username} is now a saved friend.');
      } else {
        await widget.experienceService.rejectFriendRequest(request.id);
        if (mounted) _showMessage('Friend request rejected.');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not update friend request: $error');
      }
    }
  }

  void _acceptGameInvitation(LanPeer peer) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder:
            (_) => RoomScreen(
              gameName: peer.game,
              username: widget.username,
              isHost: false,
              profileId: widget.profileId,
              experienceService: widget.experienceService,
              initialPeer: peer,
            ),
      ),
    );
  }

  void _openFriendRoom(LanPeer peer) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder:
            (_) => RoomScreen(
              gameName: peer.game,
              username: widget.username,
              isHost: false,
              profileId: widget.profileId,
              experienceService: widget.experienceService,
              initialPeer: peer,
            ),
      ),
    );
  }

  void _acceptTournamentInvitation(LanTournamentPeer tournament) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder:
            (_) => TournamentsScreen(
              username: widget.username,
              profileId: widget.profileId,
              experienceService: widget.experienceService,
              initialTournament: tournament,
            ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    unawaited(_peerSubscription?.cancel());
    unawaited(_tournamentSubscription?.cancel());
    unawaited(_lanService.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.experienceService,
    builder: (context, _) {
      final service = widget.experienceService;
      final invitations =
          _peers
              .where(
                (peer) =>
                    service.settings.gameInvitationNotifications &&
                    peer.invitedProfileIds.contains(widget.profileId) &&
                    peer.invitationExpiresAt?.isAfter(DateTime.now()) == true &&
                    !_dismissedInvitations.contains(peer.roomId),
              )
              .toList();
      final tournamentInvitations =
          _tournaments
              .where(
                (item) =>
                    service.settings.tournamentNotifications &&
                    item.peer.invitedProfileIds.contains(widget.profileId) &&
                    item.peer.invitationExpiresAt?.isAfter(DateTime.now()) ==
                        true &&
                    !_dismissedInvitations.contains(item.peer.roomId),
              )
              .toList();
      final friendRequests = service.incomingFriendRequests;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Friends & invitations'),
          actions: [
            IconButton(
              tooltip: 'Add friend by GameHub ID',
              onPressed: _addFriend,
              icon: const Icon(Icons.person_add_alt_1),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.badge_outlined,
                  color: Color(0xFFFFC83D),
                ),
                title: const Text('Your GameHub ID'),
                subtitle: SelectableText(widget.profileId),
                trailing: IconButton(
                  tooltip: 'Copy ID',
                  onPressed:
                      () => Clipboard.setData(
                        ClipboardData(text: widget.profileId),
                      ),
                  icon: const Icon(Icons.copy),
                ),
              ),
            ),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Friends are saved on this device. Add a friend ID you have verified yourself, or send a request from a nearby game room.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
            if (_error != null)
              ListTile(
                leading: const Icon(Icons.error_outline, color: Colors.orange),
                title: Text(_error!),
              ),
            if (service.settings.friendRequestNotifications &&
                friendRequests.isNotEmpty) ...[
              const _SectionHeader('FRIEND REQUESTS'),
              for (final request in friendRequests)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.person_add_alt_1),
                    title: Text('${request.username} wants to connect'),
                    subtitle: Text(request.playerId),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Accept friend request',
                          onPressed:
                              () => _respondToFriendRequest(request, true),
                          icon: const Icon(Icons.check),
                        ),
                        IconButton(
                          tooltip: 'Reject friend request',
                          onPressed:
                              () => _respondToFriendRequest(request, false),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const _SectionHeader('NEARBY INVITATIONS'),
            if (!_discovering)
              const ListTile(
                leading: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('Scanning nearby rooms…'),
              ),
            if (invitations.isEmpty && tournamentInvitations.isEmpty)
              const ListTile(
                leading: Icon(Icons.wifi_find),
                title: Text('No nearby invitations right now.'),
              ),
            for (final invitation in invitations)
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.sports_esports_outlined,
                    color: Color(0xFFFFD978),
                  ),
                  title: Text(
                    '${invitation.username} invited you to ${invitation.game}',
                  ),
                  subtitle: Text(
                    'Room code ${invitation.inviteCode} • ${invitation.playerCount}/${invitation.maxPlayers} players',
                  ),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        tooltip: 'Join invitation',
                        onPressed: () => _acceptGameInvitation(invitation),
                        icon: const Icon(Icons.login),
                      ),
                      IconButton(
                        tooltip: 'Dismiss invitation',
                        onPressed:
                            () => setState(
                              () =>
                                  _dismissedInvitations.add(invitation.roomId),
                            ),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            for (final invitation in tournamentInvitations)
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.emoji_events_outlined,
                    color: Color(0xFFFFD978),
                  ),
                  title: Text(
                    '${invitation.hostUsername} invited you to ${invitation.name}',
                  ),
                  subtitle: Text('${invitation.game} • ${invitation.format}'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        tooltip: 'Request to join tournament',
                        onPressed:
                            () => _acceptTournamentInvitation(invitation),
                        icon: const Icon(Icons.login),
                      ),
                      IconButton(
                        tooltip: 'Dismiss invitation',
                        onPressed:
                            () => setState(
                              () => _dismissedInvitations.add(
                                invitation.peer.roomId,
                              ),
                            ),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            const _SectionHeader('SAVED FRIENDS'),
            if (service.friends.isEmpty)
              const ListTile(
                leading: Icon(Icons.people_outline),
                title: Text('Your friends list is empty.'),
                subtitle: Text('Use the add button to save a GameHub ID.'),
              ),
            for (final friend in service.friends.entries)
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(friend.value),
                  subtitle: Text(friend.key),
                  trailing: IconButton(
                    tooltip: 'Remove friend',
                    onPressed: () => _removeFriend(friend.key, friend.value),
                    icon: const Icon(Icons.person_remove_alt_1),
                  ),
                ),
              ),
            for (final peer in _peers.where(
              (peer) => service.friends.containsKey(peer.hostProfileId),
            ))
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.wifi_tethering,
                    color: Color(0xFF65D68A),
                  ),
                  title: Text(
                    '${service.friends[peer.hostProfileId]} is hosting ${peer.game}',
                  ),
                  subtitle: Text(
                    '${peer.playerCount}/${peer.maxPlayers} players',
                  ),
                  trailing: TextButton(
                    onPressed:
                        peer.playerCount >= peer.maxPlayers
                            ? null
                            : () => _openFriendRoom(peer),
                    child: const Text('Join'),
                  ),
                ),
              ),
            if (_lanService.currentPeers.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(
                  'Nearby availability is shown only while this screen is open and a friend is hosting a game.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 6),
    child: Text(
      title,
      style: const TextStyle(
        color: Color(0xFFFFD978),
        fontWeight: FontWeight.w900,
        letterSpacing: 1,
      ),
    ),
  );
}
