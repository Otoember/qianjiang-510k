import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/network/signaling.dart';
import 'package:qianjiang_510k/network/room.dart';

void main() {
  test('六位号单独不能入异地房，邀请格式和对应主题可验证', () async {
    final h = await Rendezvous.host('456789');
    final g = await Rendezvous.guest(h.invitation);
    expect(g.topic, h.topic);
    expect(g.code, '456789');
    expect(h.topic, isNot(contains(h.invitation.split('.').last)));
    await expectLater(Rendezvous.guest('456789'), throwsA(isA<LanError>()));
    await expectLater(
      Rendezvous.guest('QJ2.${h.invitation.substring(4)}'),
      throwsA(isA<LanError>()),
    );
  });
  test('同房不同客人的协商密钥相互隔离，篡改、方向反射和跨房重放失败', () async {
    final h = await Rendezvous.host('123456');
    final a = await Rendezvous.guest(h.invitation);
    final b = await Rendezvous.guest(h.invitation);
    final other = await Rendezvous.host('123456');
    final id = await a.guestId;
    expect(await b.guestId, isNot(id));
    final offer = await a.encode(id, 'o', 'local network candidate');
    expect(offer, isNot(contains('local network candidate')));
    expect(await h.decode(id, 'o', offer), 'local network candidate');
    final answer = await h.encode(id, 'a', 'answer');
    expect(await a.decode(id, 'a', answer), 'answer');
    for (final read in [
      () => b.decode(id, 'a', answer),
      () => other.decode(id, 'o', offer),
      () => a.decode(id, 'a', 'a${offer.substring(1)}'),
    ]) {
      await expectLater(read(), throwsA(anything));
    }
    final bytes = base64Decode(offer.split('.').last);
    bytes[13] ^= 1;
    await expectLater(
      h.decode(id, 'o', 'o.$id.${base64Encode(bytes)}'),
      throwsA(anything),
    );
  });
}
