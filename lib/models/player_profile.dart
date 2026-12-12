class PlayerProfile {
  const PlayerProfile({
    required this.username,
    this.id = '',
    this.avatarPath,
    this.createdAt,
  });

  final String id;
  final String username;
  final String? avatarPath;
  final DateTime? createdAt;

  PlayerProfile copyWith({
    String? id,
    String? username,
    String? avatarPath,
    DateTime? createdAt,
  }) {
    return PlayerProfile(
      id: id ?? this.id,
      username: username ?? this.username,
      avatarPath: avatarPath ?? this.avatarPath,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
