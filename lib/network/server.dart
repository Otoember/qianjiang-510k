import 'dart:io';
import 'dart:math';

import '../edition.dart';
import 'hub.dart';
import 'discovery.dart';
import 'room.dart';
import 'ws_pipe.dart';

class LanServer extends GameHub {
  LanServer._(this._http, LanRoom room, this.html, this.art, this.avatars)
    : super(room) {
    _http.listen(_accept, onError: (Object _) {});
  }
  RawDatagramSocket? _discovery;
  bool get discoverable => _discovery != null;
  final HttpServer _http;
  final List<List<int>> avatars;
  final String html;
  final List<int> art;
  int get port => _http.port;
  static Future<LanServer> open(
    String host, {
    int port = 0,
    InternetAddress? address,
    required String html,
    List<int> art = const [],
    Random? random,
    List<List<int>> avatars = const [],
    void Function(LanRoom room)? prepare,
    Future<bool> Function()? checkAccess,
  }) async {
    if (memberOnly && await checkAccess?.call() != true) {
      throw const LanError('请先申请开房权限');
    }
    final room = LanRoom(host, random: random);
    prepare?.call(room);
    if (memberOnly) room.checkAccess = checkAccess!;
    final server = LanServer._(
      await HttpServer.bind(address ?? InternetAddress.anyIPv4, port),
      room,
      html,
      art,
      avatars,
    );
    if (address == null && html.isNotEmpty) {
      server._discovery = await Discovery.listen(server.code, server.port);
    }

    return server;
  }

  static Future<List<String>> addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    interfaces.sort(
      (a, b) => interfacePriority(a.name).compareTo(interfacePriority(b.name)),
    );
    return [
      for (final n in interfaces)
        if (interfacePriority(n.name) < 3)
          for (final a in n.addresses)
            if (!a.isLinkLocal && !a.isLoopback && lanAddress(a)) a.address,
    ];
  }

  // Prefer the primary Wi-Fi interface. Secondary WLANs can be hotspots.
  static int interfacePriority(String name) {
    final s = name.toLowerCase();
    if (RegExp(r'^(rmnet|ccmni|pdp_ip|wwan|v4-rmnet|r_rmnet)').hasMatch(s)) {
      return 3;
    }
    if (const {'wlan0', 'en0', 'wlan', 'wi-fi', 'wifi'}.contains(s)) return 0;
    if (RegExp('wlan|wifi|ap[0-9]|bridge').hasMatch(s)) return 1;
    return 2;
  }

  static bool lanAddress(InternetAddress ip) => Discovery.local(ip);

  Future<void> _accept(HttpRequest req) async {
    final res = req.response;
    try {
      final remote = req.connectionInfo?.remoteAddress;
      final origin = req.headers.value('origin');
      if (remote == null ||
          !lanAddress(remote) ||
          req.method != 'GET' ||
          (origin != null && origin != 'http://${req.headers.host}:$port')) {
        res.statusCode = 403;
      } else if (req.uri.path == '/game' &&
          WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(
          req,
          compression: CompressionOptions.compressionOff,
        );
        accept(WsPipe(ws), local: remote.isLoopback);
        return;
      } else if (req.uri.path == '/') {
        res.headers.contentType = ContentType.html;
        res.headers.set('Cache-Control', 'no-store');
        res.headers.set('Referrer-Policy', 'no-referrer');
        res.headers.set('X-Frame-Options', 'DENY');
        res.write(html);
      } else if (req.uri.path == '/lake.png') {
        res.headers.contentType = ContentType('image', 'png');
        res.add(art);
      } else if (req.uri.path.startsWith('/avatar/')) {
        final i = int.tryParse(req.uri.pathSegments.last);
        if (i == null || i < 0 || i >= avatars.length) {
          res.statusCode = 404;
        } else {
          res.headers.contentType = ContentType('image', 'png');
          res.add(avatars[i]);
        }
      } else {
        res.statusCode = 404;
      }
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  @override
  Future<void> close() async {
    _discovery?.close();
    _discovery = null;
    await super.close();
    await _http.close(force: true);
  }
}
