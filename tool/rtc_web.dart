// Compiled only for the optional Chrome interoperability test.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dart_webrtc/dart_webrtc.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:qianjiang_510k/network/p2p.dart';
import 'package:qianjiang_510k/network/pipe.dart';
import 'package:qianjiang_510k/network/room.dart';
import 'package:qianjiang_510k/network/signaling.dart';
import 'package:qianjiang_510k/network/hub.dart';
import 'package:qianjiang_510k/network/peer.dart';

MqttClient broker(String id) => MqttBrowserClient.withPort(
  'wss://broker.emqx.io/mqtt',
  id,
  8084,
  maxConnectionAttempts: 1,
)..websocketProtocols = MqttClientConstants.protocolsSingleDefault;
// ignore: avoid_print
void logEvent(String s) => print(s);

// Only the host's own view uses this in-process adapter. All guest connections
// use real ICE, DTLS and SCTP and the same game protocol as the phone build.
class _Local implements GamePipe {
  final input = StreamController<String>();
  late _Local other;
  @override
  bool open = true;
  @override
  int? closeCode;
  @override
  Stream<String> get messages => input.stream;
  @override
  void add(String text) => other.input.add(text);
  @override
  Future<void> close([int? code, String? reason]) async {
    if (!open) return;
    open = false;
    await input.close();
  }
}

Future<void> main() async {
  final params = Uri.base.fragment.split(',');
  final name = params.first;
  final isHost = name == 'A';
  try {
    final hub = isHost ? GameHub(LanRoom('A', random: Random(42))) : null;
    final room = hub == null
        ? await Rendezvous.guest(params.last)
        : await Rendezvous.host(hub.code);
    final dialer = P2pDialer(
      room.invitation,
      broker,
      createPeerConnection,
      logEvent,
    );
    Future<GamePipe> local() async {
      final a = _Local(), b = _Local();
      a.other = b;
      b.other = a;
      hub!.accept(a, local: true);
      return b;
    }

    var ready = false, interrupted = false, waiting = false;
    String? preserved;
    late final LanPeer peer;
    peer = LanPeer(
      address: '',
      port: 0,
      code: room.code,
      name: name,
      token: hub?.hostKey,
      dial: isHost ? local : dialer.dial,
      onStatus: logEvent,
      onState: (m) {
        if (name == 'C') {
          final turn = m['view']?['turn'];
          logEvent(
            'STATE ${m['stage']} ${m['revision']} ${m['offline'].isNotEmpty
                ? 'pause'
                : turn == m['host']
                ? 'host'
                : turn} ${m['ready'].length}',
          );
        }
        if (m['stage'] == 'room') {
          if (!ready) {
            ready = true;
            peer.send('ready', {'value': true});
          }
          if (isHost && m['ready'].length == 4) peer.send('start');
          return;
        }
        final v = m['view'];
        if (m['stage'] == 'result') {
          logEvent('FINAL ${jsonEncode(v['scores'])}');
          return;
        }
        if (m['offline'].isNotEmpty) {
          if (isHost) logEvent('PAUSED');
          return;
        }
        if (v['turn'] != name) return;
        if (name == 'B' && !interrupted) {
          interrupted = waiting = true;
          preserved = jsonEncode([
            v['hand'],
            v['table'],
            v['scores'],
            v['turn'],
            v['pending'],
          ]);
          peer.background(true);
          Timer(
            const Duration(milliseconds: 850),
            () => peer.background(false),
          );
          return;
        }
        if (waiting) {
          if (preserved !=
              jsonEncode([
                v['hand'],
                v['table'],
                v['scores'],
                v['turn'],
                v['pending'],
              ])) {
            logEvent('FAILED restore mismatch');
            return;
          }
          logEvent('RESTORED');
          waiting = false;
        }
        final hints = m['hints'] as List;
        if (hints.isEmpty) {
          peer.send('pass');
        } else {
          peer.send('play', {'ids': hints.first});
        }
      },
    );
    if (hub != null) {
      final host = P2pHost(
        room,
        broker,
        createPeerConnection,
        hub.accept,
        logEvent,
      );
      await host.start();
      logEvent('INVITE ${room.invitation}');
    }
    await peer.connect();
  } catch (e) {
    logEvent('FAILED $e');
  }
}
