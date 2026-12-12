import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// First-pass LAN discovery protocol.
///
/// Devices periodically broadcast a small JSON announcement on UDP port 45454.
/// This service is intentionally isolated from the UI so discovery can be
/// upgraded (mDNS, interface selection, duplicate expiry) without changing screens.
///
/// Note: Android Wi-Fi/hotspot implementations differ. UDP broadcast may be
/// filtered by some routers/phones; test on the actual target devices.
class LanDiscoveryService {
  static const int discoveryPort = 45454;
  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  String? _sessionId;

  Future<void> start({
    required String username,
    required String deviceId,
  }) async {
    if (_socket != null) return;
    _sessionId = deviceId;
    _socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
      reusePort: false,
    );
    _socket!.broadcastEnabled = true;
    _socket!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = _socket?.receive();
      if (datagram == null) return;
      try {
        final payload = jsonDecode(utf8.decode(datagram.data));
        if (payload is Map && payload['sessionId'] != _sessionId) {
          // TODO: publish discovered peer to the nearby-players state.
        }
      } catch (_) {
        // Ignore malformed or unrelated LAN packets.
      }
    });
    _announceTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      final message = utf8.encode(
        jsonEncode({
          'type': 'local_play_discovery',
          'protocol': 1,
          'sessionId': _sessionId,
          'username': username,
          'game': null,
        }),
      );
      _socket?.send(message, InternetAddress('255.255.255.255'), discoveryPort);
    });
  }

  Future<void> stop() async {
    _announceTimer?.cancel();
    _announceTimer = null;
    _socket?.close();
    _socket = null;
  }
}
