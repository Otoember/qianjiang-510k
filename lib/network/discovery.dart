import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'room.dart';

/// Local discovery is optional. Never broadcast invitations, names, or codes.
/// The room number only filters responses. The game still authenticates join.
abstract final class Discovery {
  static const port = 45107;
  static final _request = RegExp(r'^QJ4 ([a-f0-9]{24}) ([a-f0-9]{32})$');
  static bool local(InternetAddress ip) {
    if (ip.type != InternetAddressType.IPv4) return false;
    final b = ip.rawAddress;
    return ip.isLoopback ||
        b[0] == 10 ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32);
  }

  static String _tag(String code, String data) => Hmac(
    sha256,
    ascii.encode(code),
  ).convert(ascii.encode(data)).toString().substring(0, 32);

  static Future<RawDatagramSocket?> listen(
    String code,
    int gamePort, {
    int onPort = port,
  }) async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        onPort,
      );
      socket.writeEventsEnabled = false;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet == null ||
            packet.data.length != 61 ||
            !local(packet.address)) {
          return;
        }
        final match = _request.firstMatch(String.fromCharCodes(packet.data));
        if (match == null) return;
        final salt = match[1]!;
        if (match[2] != _tag(code, 'find $salt')) return;
        final response = 'QJ4 $gamePort ${_tag(code, 'join $salt $gamePort')}';
        try {
          socket.send(ascii.encode(response), packet.address, packet.port);
        } on SocketException {
          /* Connection may have gone away. */
        }
      }, onError: (Object _) {});
      return socket;
    } on SocketException {
      return null;
    }
  }

  static Future<({String ip, int port})> find(
    String code, {
    InternetAddress? target,
    int onPort = port,
    Duration wait = const Duration(seconds: 3),
  }) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code)) throw const LanError('请输入六位房间号');
    const fallback = LanError('没找到房间，请确认已连同一 Wi-Fi，或粘贴好友的邀请链接');
    RawDatagramSocket? socket;
    Timer? retry;
    try {
      final s = socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
      );
      s.writeEventsEnabled = false;
      s.broadcastEnabled = true;
      final rng = Random.secure();
      final salt = List.generate(
        12,
        (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final request = ascii.encode('QJ4 $salt ${_tag(code, 'find $salt')}');
      final result = Completer<({String ip, int port})>();
      s.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = s.receive();
        if (packet == null ||
            packet.port != onPort ||
            !local(packet.address) ||
            packet.data.length > 48 ||
            result.isCompleted) {
          return;
        }
        final parts = String.fromCharCodes(packet.data).split(' ');
        if (parts.length != 3 || parts.first != 'QJ4') return;
        final p = int.tryParse(parts[1]) ?? 0;
        if (p < 1 || p > 65535 || parts.last != _tag(code, 'join $salt $p')) {
          return;
        }
        result.complete((ip: packet.address.address, port: p));
      }, onError: (Object _) {});
      void probe() {
        for (final dest
            in target == null
                ? [
                    InternetAddress('255.255.255.255'),
                    InternetAddress.loopbackIPv4,
                  ]
                : [target]) {
          try {
            s.send(request, dest, onPort);
          } on SocketException {
            /* use fallback */
          }
        }
      }

      probe();
      retry = Timer.periodic(const Duration(milliseconds: 650), (_) => probe());
      return await result.future.timeout(wait, onTimeout: () => throw fallback);
    } on SocketException {
      throw fallback;
    } finally {
      retry?.cancel();
      socket?.close();
    }
  }
}
