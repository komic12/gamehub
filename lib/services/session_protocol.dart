/// Message names shared by host and clients. Keep payloads small; send compact
/// actions and authoritative snapshots rather than repeatedly sending UI data.
class SessionProtocol {
  static const version = 2;
  static const roomCreated = 'room_created';
  static const joinRequest = 'join_request';
  static const joinPending = 'join_pending';
  static const joinResult = 'join_result';
  static const playerJoined = 'player_joined';
  static const playerRejected = 'player_rejected';
  static const ready = 'ready';
  static const unready = 'unready';
  static const roomState = 'room_state';
  static const gameStart = 'game_start';
  static const gameMoveRequest = 'game_move_request';
  static const gameMove = 'game_move';
  static const gameState = 'game_state';
  static const leave = 'leave';
  static const roomClosed = 'room_closed';
  static const ping = 'ping';
  static const pong = 'pong';
  static const error = 'error';
}
