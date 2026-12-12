class ExperienceParticipant {
  const ExperienceParticipant({
    required this.id,
    required this.username,
    this.isComputer = false,
  });

  final String id;
  final String username;
  final bool isComputer;

  Map<String, Object?> toJson() => {
    'id': id,
    'username': username,
    'isComputer': isComputer,
  };

  factory ExperienceParticipant.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final username = json['username'];
    final isComputer = json['isComputer'];
    if (id is! String ||
        id.isEmpty ||
        username is! String ||
        username.isEmpty ||
        (isComputer != null && isComputer is! bool)) {
      throw const FormatException('Invalid match participant.');
    }
    return ExperienceParticipant(
      id: id,
      username: username,
      isComputer: isComputer as bool? ?? false,
    );
  }
}

class MatchRecord {
  const MatchRecord({
    required this.id,
    required this.game,
    required this.mode,
    required this.participants,
    required this.finishedAt,
    required this.result,
    this.winnerId,
    this.startedAt,
    this.tournamentId,
    this.tournamentName,
  });

  final String id;
  final String game;
  final String mode;
  final List<ExperienceParticipant> participants;
  final DateTime? startedAt;
  final DateTime finishedAt;
  final String result;
  final String? winnerId;
  final String? tournamentId;
  final String? tournamentName;

  bool get isDraw => winnerId == null;
  int? get durationSeconds {
    final start = startedAt;
    if (start == null) return null;
    final seconds = finishedAt.difference(start).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'game': game,
    'mode': mode,
    'participants':
        participants.map((participant) => participant.toJson()).toList(),
    'startedAt': startedAt?.toIso8601String(),
    'finishedAt': finishedAt.toIso8601String(),
    'result': result,
    'winnerId': winnerId,
    'tournamentId': tournamentId,
    'tournamentName': tournamentName,
  };

  factory MatchRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final game = json['game'];
    final mode = json['mode'];
    final rawParticipants = json['participants'];
    final startedAt = json['startedAt'];
    final finishedAt = json['finishedAt'];
    final result = json['result'];
    final winnerId = json['winnerId'];
    final tournamentId = json['tournamentId'];
    final tournamentName = json['tournamentName'];
    if (id is! String ||
        id.isEmpty ||
        game is! String ||
        !const {'Chess', 'Checkers', 'Ludo'}.contains(game) ||
        mode is! String ||
        !const {'same_phone', 'lan', 'solo', 'tournament'}.contains(mode) ||
        rawParticipants is! List ||
        rawParticipants.any((item) => item is! Map<String, dynamic>) ||
        (startedAt != null && startedAt is! String) ||
        finishedAt is! String ||
        result is! String ||
        (winnerId != null && winnerId is! String) ||
        (tournamentId != null && tournamentId is! String) ||
        (tournamentName != null && tournamentName is! String)) {
      throw const FormatException('Invalid saved match.');
    }
    final participants =
        rawParticipants
            .cast<Map<String, dynamic>>()
            .map(ExperienceParticipant.fromJson)
            .toList();
    if (participants.length < 2 ||
        participants.map((participant) => participant.id).toSet().length !=
            participants.length ||
        (winnerId != null &&
            !participants.any((participant) => participant.id == winnerId))) {
      throw const FormatException('Saved match participants are inconsistent.');
    }
    return MatchRecord(
      id: id,
      game: game,
      mode: mode,
      participants: participants,
      startedAt: startedAt == null ? null : DateTime.parse(startedAt as String),
      finishedAt: DateTime.parse(finishedAt),
      result: result,
      winnerId: winnerId as String?,
      tournamentId: tournamentId as String?,
      tournamentName: tournamentName as String?,
    );
  }
}

class TournamentRecord {
  const TournamentRecord({
    required this.id,
    required this.name,
    required this.game,
    required this.completedAt,
    required this.participants,
    required this.championIds,
  });

  final String id;
  final String name;
  final String game;
  final DateTime completedAt;
  final List<ExperienceParticipant> participants;
  final List<String> championIds;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'game': game,
    'completedAt': completedAt.toIso8601String(),
    'participants':
        participants.map((participant) => participant.toJson()).toList(),
    'championIds': championIds,
  };

  factory TournamentRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final game = json['game'];
    final completedAt = json['completedAt'];
    final participants = json['participants'];
    final championIds = json['championIds'];
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.isEmpty ||
        game is! String ||
        !const {'Chess', 'Checkers', 'Ludo'}.contains(game) ||
        completedAt is! String ||
        participants is! List ||
        participants.any((item) => item is! Map<String, dynamic>) ||
        championIds is! List ||
        championIds.any((id) => id is! String)) {
      throw const FormatException('Invalid saved tournament record.');
    }
    final parsedParticipants =
        participants
            .cast<Map<String, dynamic>>()
            .map(ExperienceParticipant.fromJson)
            .toList();
    final parsedChampions = championIds.cast<String>();
    if (parsedChampions.any(
      (id) => !parsedParticipants.any((participant) => participant.id == id),
    )) {
      throw const FormatException('Tournament champion is not a participant.');
    }
    return TournamentRecord(
      id: id,
      name: name,
      game: game,
      completedAt: DateTime.parse(completedAt),
      participants: parsedParticipants,
      championIds: parsedChampions,
    );
  }
}

class PlayerStats {
  const PlayerStats({
    this.gamesPlayed = 0,
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.tournamentsPlayed = 0,
    this.tournamentVictories = 0,
  });

  final int gamesPlayed;
  final int wins;
  final int losses;
  final int draws;
  final int tournamentsPlayed;
  final int tournamentVictories;

  double get winPercentage => gamesPlayed == 0 ? 0 : wins * 100 / gamesPlayed;
}

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.playerId,
    required this.username,
    required this.stats,
  });

  final String playerId;
  final String username;
  final PlayerStats stats;
}

class AchievementProgress {
  const AchievementProgress({
    required this.id,
    required this.title,
    required this.description,
    required this.progress,
    required this.target,
    this.unlockedAt,
  });

  final String id;
  final String title;
  final String description;
  final int progress;
  final int target;
  final DateTime? unlockedAt;

  bool get unlocked => unlockedAt != null;
}

class FriendRequest {
  const FriendRequest({
    required this.id,
    required this.playerId,
    required this.username,
    required this.receivedAt,
  });

  final String id;
  final String playerId;
  final String username;
  final DateTime receivedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'playerId': playerId,
    'username': username,
    'receivedAt': receivedAt.toIso8601String(),
  };

  factory FriendRequest.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final playerId = json['playerId'];
    final username = json['username'];
    final receivedAt = json['receivedAt'];
    if (id is! String ||
        playerId is! String ||
        username is! String ||
        receivedAt is! String) {
      throw const FormatException('Invalid friend request.');
    }
    return FriendRequest(
      id: id,
      playerId: playerId,
      username: username,
      receivedAt: DateTime.parse(receivedAt),
    );
  }
}

class GameHubSettings {
  const GameHubSettings({
    this.themeMode = 'dark',
    this.accentColor = 0xFF8B35F2,
    this.soundEffects = true,
    this.vibration = true,
    this.animations = true,
    this.confirmBeforeRestart = true,
    this.friendRequestNotifications = true,
    this.gameInvitationNotifications = true,
    this.tournamentNotifications = true,
    this.achievementNotifications = true,
    this.profileVisibility = 'friends',
    this.lanDiscoverable = true,
    this.shareProfileOnLan = true,
  });

  final String themeMode;
  final int accentColor;
  final bool soundEffects;
  final bool vibration;
  final bool animations;
  final bool confirmBeforeRestart;
  final bool friendRequestNotifications;
  final bool gameInvitationNotifications;
  final bool tournamentNotifications;
  final bool achievementNotifications;
  final String profileVisibility;
  final bool lanDiscoverable;
  final bool shareProfileOnLan;

  GameHubSettings copyWith({
    String? themeMode,
    int? accentColor,
    bool? soundEffects,
    bool? vibration,
    bool? animations,
    bool? confirmBeforeRestart,
    bool? friendRequestNotifications,
    bool? gameInvitationNotifications,
    bool? tournamentNotifications,
    bool? achievementNotifications,
    String? profileVisibility,
    bool? lanDiscoverable,
    bool? shareProfileOnLan,
  }) => GameHubSettings(
    themeMode: themeMode ?? this.themeMode,
    accentColor: accentColor ?? this.accentColor,
    soundEffects: soundEffects ?? this.soundEffects,
    vibration: vibration ?? this.vibration,
    animations: animations ?? this.animations,
    confirmBeforeRestart: confirmBeforeRestart ?? this.confirmBeforeRestart,
    friendRequestNotifications:
        friendRequestNotifications ?? this.friendRequestNotifications,
    gameInvitationNotifications:
        gameInvitationNotifications ?? this.gameInvitationNotifications,
    tournamentNotifications:
        tournamentNotifications ?? this.tournamentNotifications,
    achievementNotifications:
        achievementNotifications ?? this.achievementNotifications,
    profileVisibility: profileVisibility ?? this.profileVisibility,
    lanDiscoverable: lanDiscoverable ?? this.lanDiscoverable,
    shareProfileOnLan: shareProfileOnLan ?? this.shareProfileOnLan,
  );

  Map<String, Object?> toJson() => {
    'themeMode': themeMode,
    'accentColor': accentColor,
    'soundEffects': soundEffects,
    'vibration': vibration,
    'animations': animations,
    'confirmBeforeRestart': confirmBeforeRestart,
    'friendRequestNotifications': friendRequestNotifications,
    'gameInvitationNotifications': gameInvitationNotifications,
    'tournamentNotifications': tournamentNotifications,
    'achievementNotifications': achievementNotifications,
    'profileVisibility': profileVisibility,
    'lanDiscoverable': lanDiscoverable,
    'shareProfileOnLan': shareProfileOnLan,
  };

  factory GameHubSettings.fromJson(Map<String, dynamic> json) {
    final defaults = const GameHubSettings();
    final themeMode = json['themeMode'];
    final accentColor = json['accentColor'];
    final profileVisibility = json['profileVisibility'];
    if ((themeMode != null && !const {'dark', 'light'}.contains(themeMode)) ||
        (accentColor != null && accentColor is! int) ||
        (profileVisibility != null &&
            !const {'private', 'friends', 'lan'}.contains(profileVisibility))) {
      throw const FormatException('Invalid saved settings.');
    }
    bool readBool(String key, bool fallback) {
      final value = json[key];
      if (value != null && value is! bool) {
        throw const FormatException('Invalid saved settings.');
      }
      return value as bool? ?? fallback;
    }

    return GameHubSettings(
      themeMode: themeMode as String? ?? defaults.themeMode,
      accentColor: accentColor as int? ?? defaults.accentColor,
      soundEffects: readBool('soundEffects', defaults.soundEffects),
      vibration: readBool('vibration', defaults.vibration),
      animations: readBool('animations', defaults.animations),
      confirmBeforeRestart: readBool(
        'confirmBeforeRestart',
        defaults.confirmBeforeRestart,
      ),
      friendRequestNotifications: readBool(
        'friendRequestNotifications',
        defaults.friendRequestNotifications,
      ),
      gameInvitationNotifications: readBool(
        'gameInvitationNotifications',
        defaults.gameInvitationNotifications,
      ),
      tournamentNotifications: readBool(
        'tournamentNotifications',
        defaults.tournamentNotifications,
      ),
      achievementNotifications: readBool(
        'achievementNotifications',
        defaults.achievementNotifications,
      ),
      profileVisibility:
          profileVisibility as String? ?? defaults.profileVisibility,
      lanDiscoverable: readBool('lanDiscoverable', defaults.lanDiscoverable),
      shareProfileOnLan: readBool(
        'shareProfileOnLan',
        defaults.shareProfileOnLan,
      ),
    );
  }
}
