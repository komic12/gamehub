import 'dart:async';

import 'package:flutter/material.dart';

import '../engines/checkers_engine.dart';
import '../engines/chess_engine.dart';
import '../engines/ludo_engine.dart';
import '../models/player_experience.dart';
import '../services/lan_game_service.dart';
import '../services/player_experience_service.dart';
import '../services/tournament_service.dart';
import 'lan_tournament_screen.dart';
import 'game_board_screen.dart';

class TournamentsScreen extends StatefulWidget {
  const TournamentsScreen({
    super.key,
    this.username = 'Player',
    this.profileId,
    this.experienceService,
    this.initialTournament,
  });

  final String username;
  final String? profileId;
  final PlayerExperienceService? experienceService;
  final LanTournamentPeer? initialTournament;

  @override
  State<TournamentsScreen> createState() => _TournamentsScreenState();
}

class _TournamentsScreenState extends State<TournamentsScreen> {
  List<TournamentService> _tournaments = [];
  final Map<String, LanGameService> _hostServices = {};
  LanGameService? _discoveryService;
  StreamSubscription<List<LanTournamentPeer>>? _tournamentSubscription;
  List<LanTournamentPeer> _discoveredTournaments = [];
  bool _loading = true;
  bool _discovering = false;
  bool _joining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _startDiscovery();
    if (widget.initialTournament != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _requestToJoin(widget.initialTournament!);
      });
    }
  }

  Future<void> _startDiscovery() async {
    final service = LanGameService();
    _discoveryService = service;
    _tournamentSubscription = service.tournaments.listen((tournaments) {
      if (mounted) setState(() => _discoveredTournaments = tournaments);
    });
    try {
      await service.startDiscovery(
        username: widget.username,
        profileId:
            widget.experienceService?.settings.shareProfileOnLan == true
                ? widget.profileId
                : null,
      );
      if (mounted) setState(() => _discovering = true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Nearby tournament discovery is unavailable.');
      }
    }
  }

  Future<void> _load() async {
    try {
      final saved = await TournamentService.loadSaved();
      if (mounted) setState(() => _tournaments = saved);
    } on FormatException {
      if (mounted) {
        setState(() => _error = 'Saved tournament data could not be opened.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    try {
      await TournamentService.saveAll(_tournaments);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not save your tournaments.');
      }
    }
  }

  Future<void> _createTournament() async {
    var name = '';
    var game = 'Chess';
    var format = TournamentService.singleElimination;
    var maxParticipants = 8;
    var lanHosted = true;
    final created = await showDialog<TournamentService>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('Create tournament'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        autofocus: true,
                        onChanged: (value) => name = value,
                        decoration: const InputDecoration(
                          labelText: 'Tournament name',
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: game,
                        decoration: const InputDecoration(labelText: 'Game'),
                        items:
                            const ['Chess', 'Checkers', 'Ludo']
                                .map(
                                  (value) => DropdownMenuItem(
                                    value: value,
                                    child: Text(value),
                                  ),
                                )
                                .toList(),
                        onChanged: (value) {
                          if (value != null) setDialogState(() => game = value);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: maxParticipants,
                        decoration: const InputDecoration(
                          labelText: 'Maximum participants',
                        ),
                        items:
                            const [4, 8, 16, 32]
                                .map(
                                  (value) => DropdownMenuItem(
                                    value: value,
                                    child: Text('$value players'),
                                  ),
                                )
                                .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => maxParticipants = value);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<bool>(
                        initialValue: lanHosted,
                        decoration: const InputDecoration(
                          labelText: 'Tournament mode',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: true,
                            child: Text('Nearby tournament'),
                          ),
                          DropdownMenuItem(
                            value: false,
                            child: Text('Local pass-and-play'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => lanHosted = value);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: format,
                        decoration: const InputDecoration(labelText: 'Format'),
                        items: const [
                          DropdownMenuItem(
                            value: TournamentService.singleElimination,
                            child: Text('Single elimination'),
                          ),
                          DropdownMenuItem(
                            value: TournamentService.roundRobin,
                            child: Text('Round robin'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => format = value);
                          }
                        },
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final cleanName = name.trim();
                        if (cleanName.isEmpty) return;
                        Navigator.pop(
                          context,
                          TournamentService(
                            name: cleanName,
                            game: game,
                            format: format,
                            players: [widget.username],
                            host: widget.username,
                            maxParticipants: maxParticipants,
                            lanHosted: lanHosted,
                            hostProfileId: widget.profileId,
                          ),
                        );
                      },
                      child: const Text('Create'),
                    ),
                  ],
                ),
          ),
    );
    if (created == null || !mounted) return;
    if (!created.lanHosted) {
      setState(() {
        _tournaments.insert(0, created);
        _error = null;
      });
      await _save();
      return;
    }
    final service = LanGameService();
    try {
      await service.startTournamentHost(
        username: widget.username,
        tournamentId: created.id,
        tournamentName: created.name,
        game: created.game,
        format: created.format,
        maxParticipants: created.maxParticipants,
        state: created.toJson(),
        profileId:
            widget.experienceService?.settings.shareProfileOnLan == true
                ? widget.profileId
                : null,
        discoverable:
            widget.experienceService?.settings.lanDiscoverable ?? true,
      );
      if (!mounted) {
        await service.dispose();
        return;
      }
      setState(() {
        _tournaments.insert(0, created);
        _hostServices[created.id] = service;
        _error = null;
      });
      await _save();
    } catch (error) {
      await service.dispose();
      if (mounted) {
        setState(() => _error = 'Could not create this nearby tournament.');
      }
    }
  }

  Future<void> _openTournament(TournamentService tournament) async {
    var service = _hostServices[tournament.id];
    if (tournament.closed) {
      setState(() => _error = 'This tournament has been closed by its host.');
      return;
    }
    if (service != null && !service.isHost) service = null;
    if (service == null &&
        tournament.lanHosted &&
        tournament.host.toLowerCase() == widget.username.toLowerCase()) {
      service = LanGameService();
      try {
        await service.startTournamentHost(
          username: widget.username,
          tournamentId: tournament.id,
          tournamentName: tournament.name,
          game: tournament.game,
          format: tournament.format,
          maxParticipants: tournament.maxParticipants,
          state: tournament.toJson(),
          profileId:
              widget.experienceService?.settings.shareProfileOnLan == true
                  ? widget.profileId
                  : null,
          discoverable:
              widget.experienceService?.settings.lanDiscoverable ?? true,
        );
        _hostServices[tournament.id] = service;
      } catch (error) {
        await service.dispose();
        if (mounted) {
          setState(() => _error = 'Could not reopen this tournament.');
        }
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder:
            (_) =>
                service == null
                    ? _TournamentDetailScreen(
                      tournament: tournament,
                      onChanged: _save,
                      experienceService: widget.experienceService,
                      username: widget.username,
                      profileId: widget.profileId,
                    )
                    : LanTournamentScreen(
                      tournament: tournament,
                      onChanged: _save,
                      service: service,
                      isHost: true,
                      localPlayerId: service.hostPlayerId,
                      experienceService: widget.experienceService,
                      currentProfileId: widget.profileId,
                    ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _requestToJoin(LanTournamentPeer discovered) async {
    final service = _discoveryService;
    if (_joining || service == null || discovered.isFull) return;
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final joined = await service.join(
        peer: discovered.peer,
        inviteCode: discovered.peer.inviteCode,
        game: discovered.game,
        username: widget.username,
        profileId:
            widget.experienceService?.settings.shareProfileOnLan == true
                ? widget.profileId
                : null,
        shareProfileOnLan:
            widget.experienceService?.settings.shareProfileOnLan ?? true,
      );
      if (!joined) {
        throw StateError(
          service.lastJoinError ?? 'The request was not approved.',
        );
      }
      final snapshot = service.tournamentState;
      if (snapshot == null) {
        throw StateError('The host did not send the tournament state.');
      }
      final tournament = TournamentService.fromJson(snapshot);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder:
              (_) => LanTournamentScreen(
                tournament: tournament,
                onChanged: () async {},
                service: service,
                isHost: false,
                localPlayerId: service.clientPlayerId,
                experienceService: widget.experienceService,
                currentProfileId: widget.profileId,
              ),
        ),
      );
      if (service.isClientConnected) await service.leaveRoom();
    } catch (error) {
      if (mounted)
        setState(() => _error = 'Unable to Join Tournament. Please Try Again.');
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  void dispose() {
    unawaited(_tournamentSubscription?.cancel());
    final discovery = _discoveryService;
    if (discovery != null) unawaited(discovery.dispose());
    for (final service in _hostServices.values) {
      unawaited(service.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tournaments')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading ? null : _createTournament,
      icon: const Icon(Icons.add),
      label: const Text('Create tournament'),
    ),
    body:
        _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 96),
              children: [
                const Text(
                  'Create a tournament or find one hosted by friends nearby.',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                _discoveryCard(),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ],
                const SizedBox(height: 14),
                if (_tournaments.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('No tournaments yet. Create one to begin.'),
                    ),
                  ),
                for (final tournament in _tournaments)
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.emoji_events_outlined,
                        color: Color(0xFFFFC83D),
                      ),
                      title: Text(tournament.name),
                      subtitle: Text(
                        '${tournament.game} • ${_formatLabel(tournament.format)} • ${tournament.participants.length} players',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openTournament(tournament),
                    ),
                  ),
              ],
            ),
  );

  Widget _discoveryCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.radar, color: Color(0xFFFFC83D)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'TOURNAMENTS NEARBY',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (_discovering)
                const Text(
                  'Finding tournaments',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_discoveredTournaments.isEmpty)
            const Text(
              'Finding tournaments hosted by friends nearby.',
              style: TextStyle(color: Colors.white70),
            ),
          for (final tournament in _discoveredTournaments)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tournament.name),
              subtitle: Text(
                '${tournament.game} • ${_formatLabel(tournament.format)}\n'
                'Host: ${tournament.hostUsername} • '
                '${tournament.participantCount}/${tournament.maxParticipants} players • '
                '${tournament.isFull ? 'Full' : 'Registration open'}',
              ),
              isThreeLine: true,
              trailing: FilledButton(
                onPressed:
                    _joining || tournament.isFull
                        ? null
                        : () => _requestToJoin(tournament),
                child: Text(_joining ? 'Requesting…' : 'Request to join'),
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

class _TournamentDetailScreen extends StatefulWidget {
  const _TournamentDetailScreen({
    required this.tournament,
    required this.onChanged,
    required this.experienceService,
    required this.username,
    required this.profileId,
  });

  final TournamentService tournament;
  final Future<void> Function() onChanged;
  final PlayerExperienceService? experienceService;
  final String username;
  final String? profileId;

  @override
  State<_TournamentDetailScreen> createState() =>
      _TournamentDetailScreenState();
}

class _TournamentDetailScreenState extends State<_TournamentDetailScreen> {
  String? _message;
  bool _working = false;

  TournamentService get _tournament => widget.tournament;

  Future<void> _addParticipant() async {
    var value = '';
    final username = await showDialog<String>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Join tournament'),
            content: TextField(
              autofocus: true,
              maxLength: 18,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Player name'),
              onChanged: (text) => value = text,
              onSubmitted: (text) => Navigator.pop(context, text),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, value),
                child: const Text('Join'),
              ),
            ],
          ),
    );
    if (username == null || !mounted) return;
    if (!_tournament.addParticipant(username)) {
      setState(() => _message = 'Enter a unique participant name.');
      return;
    }
    try {
      final id =
          username.toLowerCase() == widget.username.toLowerCase()
              ? widget.profileId
              : await widget.experienceService?.ensureLocalPlayer(username);
      if (id != null) {
        _tournament.participantProfileIds[_tournament.participants.last] = id;
      }
    } catch (error) {
      _tournament.removeParticipant(username);
      setState(() => _message = 'Could not save player identity: $error');
      return;
    }
    setState(() => _message = null);
    await widget.onChanged();
  }

  Future<void> _start() async {
    try {
      _tournament.start();
      setState(() => _message = null);
      await widget.onChanged();
    } on StateError catch (error) {
      setState(() => _message = error.message);
    }
  }

  Map<String, dynamic> _initialState(TournamentMatch match) {
    final owners =
        _tournament.game == 'Ludo'
            ? {'0': 'A', '1': 'A', '2': 'B', '3': 'B'}
            : {'0': 'A', '1': 'B'};
    final engine = switch (_tournament.game) {
      'Chess' => ChessEngine().toJson(),
      'Checkers' => CheckersEngine().toJson(),
      'Ludo' =>
        LudoEngine(
          playerCount: 4,
          sideOwners: {0: 'A', 1: 'A', 2: 'B', 3: 'B'},
        ).toJson(),
      _ => throw StateError('Unsupported tournament game.'),
    };
    return {'game': _tournament.game, 'engine': engine, 'sideOwners': owners};
  }

  Future<void> _playMatch(TournamentMatch match) async {
    if (_working || match.complete || match.isBye) return;
    try {
      await _ensureLocalIdentities();
    } catch (error) {
      setState(() => _message = 'Could not prepare tournament players: $error');
      return;
    }
    setState(() {
      _working = true;
      _message = null;
    });
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder:
            (_) => GameBoardScreen.localMatch(
              gameName: _tournament.game,
              initialState: _initialState(match),
              playerNames: {'A': match.playerA, 'B': match.playerB},
              playerProfileIds: {
                'A': _tournament.profileIdFor(match.playerA)!,
                'B': _tournament.profileIdFor(match.playerB)!,
              },
              experienceService: widget.experienceService,
              currentProfileId: widget.profileId,
              isTournamentMatch: true,
              tournamentId: _tournament.id,
              tournamentName: _tournament.name,
              tournamentMatchId: match.id,
            ),
      ),
    );
    if (!mounted) return;
    if (result == null) {
      setState(() => _working = false);
      return;
    }
    final accepted =
        result == 'Draw'
            ? _tournament.recordDraw(match.id)
            : _tournament.recordWinner(match.id, result);
    if (!accepted) {
      setState(() {
        _working = false;
        _message =
            result == 'Draw'
                ? 'A drawn elimination match must be replayed.'
                : 'Could not record this result.';
      });
      return;
    }
    try {
      await _recordTournamentIfComplete();
    } catch (error) {
      setState(() {
        _working = false;
        _message =
            'Match recorded, but tournament stats could not be saved: $error';
      });
      return;
    }
    await widget.onChanged();
    if (mounted) {
      setState(() {
        _working = false;
        _message = null;
      });
    }
  }

  Future<void> _ensureLocalIdentities() async {
    final service = widget.experienceService;
    for (final participant in _tournament.participants) {
      if (_tournament.profileIdFor(participant) != null) continue;
      final isCurrentPlayer =
          participant.toLowerCase() == widget.username.toLowerCase();
      final id =
          isCurrentPlayer && widget.profileId != null
              ? widget.profileId!
              : service != null
              ? await service.ensureLocalPlayer(participant)
              : 'LOCAL-TOURNAMENT-${_tournament.id}:'
                  '${participant.toLowerCase()}';
      _tournament.participantProfileIds[participant] = id;
    }
    await widget.onChanged();
  }

  Future<void> _recordTournamentIfComplete() async {
    final service = widget.experienceService;
    if (service == null || !_tournament.isComplete) return;
    await _ensureLocalIdentities();
    final participants = [
      for (final name in _tournament.participants)
        ExperienceParticipant(
          id: _tournament.profileIdFor(name)!,
          username: name,
        ),
    ];
    await service.recordTournamentCompletion(
      TournamentRecord(
        id: _tournament.id,
        name: _tournament.name,
        game: _tournament.game,
        completedAt: DateTime.now(),
        participants: participants,
        championIds: [
          for (final champion in _tournament.champions)
            _tournament.profileIdFor(champion)!,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_tournament.name)),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.emoji_events, color: Color(0xFFFFC83D)),
            title: Text(
              '${_tournament.game} • ${_formatLabel(_tournament.format)}',
            ),
            subtitle: Text(
              _tournament.started
                  ? _tournament.isComplete
                      ? 'Tournament complete'
                      : 'Tournament in progress'
                  : 'Registration open',
            ),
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
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'PARTICIPANTS',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    if (_tournament.canJoin)
                      TextButton.icon(
                        onPressed: _addParticipant,
                        icon: const Icon(Icons.person_add_alt_1),
                        label: const Text('Join'),
                      ),
                  ],
                ),
                for (
                  var index = 0;
                  index < _tournament.participants.length;
                  index++
                )
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(child: Text('${index + 1}')),
                    title: Text(_tournament.participants[index]),
                  ),
                if (!_tournament.started)
                  FilledButton.icon(
                    onPressed:
                        _tournament.participants.length < 2 ? null : _start,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Start tournament'),
                  ),
              ],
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
                      : 'Match ${match.id}',
                ),
                trailing:
                    match.isBye
                        ? const Icon(
                          Icons.check_circle,
                          color: Colors.greenAccent,
                        )
                        : match.complete
                        ? const Icon(
                          Icons.check_circle,
                          color: Colors.greenAccent,
                        )
                        : IconButton(
                          tooltip: 'Play match',
                          onPressed: _working ? null : () => _playMatch(match),
                          icon: const Icon(Icons.play_circle_outline),
                        ),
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
