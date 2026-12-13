// Optional end-to-end test. This entry point is never bundled with the app.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:qianjiang_510k/network/peer.dart';
import 'package:qianjiang_510k/players/avatar.dart';
import 'package:qianjiang_510k/network/server.dart';
import 'package:qianjiang_510k/network/wire.dart';

Future<void> main(List<String> args) async {
  final address = args.firstOrNull ?? '127.0.0.1';
  final server = await LanServer.open(
    '房主',
    address: address == '127.0.0.1'
        ? InternetAddress.loopbackIPv4
        : InternetAddress.anyIPv4,
    html: File('assets/guest.html')
        .readAsStringSync()
        .replaceAll('@VERSION@', Wire.version),
    art: File('assets/images/lake.png').readAsBytesSync(),
    avatars: [
      for (var i = 0; i < Avatar.names.length; i++)
        File('assets/avatars/$i.png').readAsBytesSync(),
    ],
    random: Random(1201),
  );
  Process? child;
  var disconnected = false;
  var latest = -1, steps = 0;
  late final LanPeer host;
  host = LanPeer(
    name: '房主',
    address: '127.0.0.1',
    port: server.port,
    token: server.hostKey,
    code: server.code,
    onStatus: stderr.writeln,
    onState: (m) {
      if (m['revision'] == latest) return;
      latest = m['revision'];
      if (m['stage'] == 'room' && m['ready'].length == 4) host.send('start');
      if (m['stage'] != 'table') return;
      if (m['offline'].isNotEmpty) {
        disconnected = true;
        return;
      }
      if (!disconnected) return;
      final turn = m['view']['turn'];
      steps++;
      if (turn == '房主') {
        final hints = m['hints'] as List;
        if (hints.isEmpty) {
          host.send('pass');
        } else {
          host.send('play', {'ids': hints.first});
        }
      } else {
        child!.stdin.writeln(turn);
      }
    },
  );
  try {
    await host.connect();
    host.send('ready', {'value': true});
    child = await Process.start('node', [
      'tool/lan_browser.cjs',
      'http://$address:${server.port}/#${server.code}',
    ]);
    final logs = [
      stdout.addStream(child.stdout),
      stderr.addStream(child.stderr),
    ];
    final result = await child.exitCode.timeout(const Duration(seconds: 95));
    await Future.wait(logs);
    if (result != 0 || server.room.stage != 'result') {
      throw StateError('Browser game incomplete');
    }
    stdout.writeln(
      'PASS: $steps turns, final score ${host.current!['view']['scores']}',
    );
  } finally {
    child?.kill();
    host.close();
    await server.close();
  }
}
