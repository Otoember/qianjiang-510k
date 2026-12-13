import 'dart:async';

import 'package:qianjiang_510k/network/broker.dart';
import 'package:qianjiang_510k/network/signaling.dart';

import 'dart:io';

Future<void> main() async {
  final host = await Rendezvous.host('123456');
  final guest = await Rendezvous.guest(host.invitation);
  final id = await guest.guestId;
  final done = Completer<void>();
  late final SignalBus a, b;
  a = SignalBus(publicBroker, host.topic, (raw) async {
    if (raw.startsWith('o.') && await host.decode(id, 'o', raw) == 'probe') {
      a.publish(await host.encode(id, 'a', 'ack'));
    }
  }, () {});
  b = SignalBus(publicBroker, guest.topic, (raw) async {
    if (raw.startsWith('a.') &&
        await guest.decode(id, 'a', raw) == 'ack' &&
        !done.isCompleted) {
      done.complete();
    }
  }, () {});
  try {
    await Future.wait([a.start(), b.start()]);
    b.publish(await guest.encode(id, 'o', 'probe'));
    await done.future.timeout(const Duration(seconds: 12));
    stdout.writeln('Public MQTT TLS: authenticated encrypted round trip OK');
  } finally {
    a.close();
    b.close();
  }
}
