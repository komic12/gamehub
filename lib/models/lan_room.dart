class LanRoomPlayer {
  const LanRoomPlayer({
    required this.id,
    required this.username,
    required this.isHost,
    required this.ready,
    required this.connected,
    this.profileId,
  });

  final String id;
  final String username;
  final bool isHost;
  final bool ready;
  final bool connected;
  final String? profileId;

  LanRoomPlayer copyWith({bool? ready, bool? connected, String? profileId}) =>
      LanRoomPlayer(
        id: id,
        username: username,
        isHost: isHost,
        ready: ready ?? this.ready,
        connected: connected ?? this.connected,
        profileId: profileId ?? this.profileId,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'username': username,
    'isHost': isHost,
    'ready': ready,
    'connected': connected,
    if (profileId != null) 'profileId': profileId,
  };

  factory LanRoomPlayer.fromJson(Map<String, dynamic> json) => LanRoomPlayer(
    id: json['id'] as String,
    username: json['username'] as String,
    isHost: json['isHost'] as bool,
    ready: json['ready'] as bool,
    connected: json['connected'] as bool,
    profileId: json['profileId'] as String?,
  );
}

class LanJoinRequest {
  const LanJoinRequest({
    required this.playerId,
    required this.username,
    this.profileId,
  });

  final String playerId;
  final String username;
  final String? profileId;
}
