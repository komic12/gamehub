import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/player_profile.dart';

class ProfileService {
  static const _usernameKey = 'profile.username';
  static const _avatarKey = 'profile.avatar';
  static const _idKey = 'profile.playerId';
  static const _createdKey = 'profile.createdAt';

  late SharedPreferences _prefs;
  PlayerProfile _profile = const PlayerProfile(username: 'Player');

  PlayerProfile get profile => _profile;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final username = _prefs.get(_usernameKey);
    final avatar = _prefs.get(_avatarKey);
    final storedId = _prefs.get(_idKey);
    final storedCreatedAt = _prefs.get(_createdKey);
    final playerId =
        storedId is String && RegExp(r'^GH-[A-F0-9]{16}$').hasMatch(storedId)
            ? storedId
            : _newPlayerId();
    final createdAt = DateTime.fromMillisecondsSinceEpoch(
      storedCreatedAt is int
          ? storedCreatedAt
          : DateTime.now().millisecondsSinceEpoch,
    );
    _profile = PlayerProfile(
      id: playerId,
      username:
          username is String && username.trim().isNotEmpty
              ? username.trim()
              : 'Player',
      avatarPath: avatar is String ? avatar : null,
      createdAt: createdAt,
    );
    if (storedId != playerId) await _prefs.setString(_idKey, playerId);
    if (storedCreatedAt is! int) {
      await _prefs.setInt(_createdKey, createdAt.millisecondsSinceEpoch);
    }
    if (username is! String || username.trim().isEmpty) {
      await _prefs.setString(_usernameKey, _profile.username);
    }
  }

  Future<void> save({
    required String username,
    String? avatarPath,
    bool clearAvatar = false,
  }) async {
    final cleanName = username.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanName.isEmpty || cleanName.length > 18) {
      throw ArgumentError('Username must contain 1 to 18 characters.');
    }
    await _prefs.setString(_usernameKey, cleanName);
    if (clearAvatar) {
      await _prefs.remove(_avatarKey);
    } else if (avatarPath != null) {
      await _prefs.setString(_avatarKey, avatarPath);
    }
    _profile = PlayerProfile(
      id: _profile.id,
      username: cleanName,
      avatarPath: clearAvatar ? null : avatarPath ?? _profile.avatarPath,
      createdAt: _profile.createdAt,
    );
  }

  String _newPlayerId() {
    final random = Random.secure();
    final value =
        List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join();
    return 'GH-${value.toUpperCase()}';
  }
}
