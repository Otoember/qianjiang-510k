import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/discovery.dart';
import 'package:qianjiang_510k/network/invitation.dart';
import 'package:qianjiang_510k/network/room.dart';
import 'package:qianjiang_510k/network/signaling.dart';
import 'package:qianjiang_510k/players/avatar.dart';
import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/ui/profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show mount, tap, fill;
import 'lan_test.dart' show until;

class _Store extends Fake implements SharedPreferencesAsync {
  final _data = <String, String>{};
  String? get raw => _data['local.v1'];
  @override
  Future<void> setString(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<String?> getString(String key) async => _data[key];
}

class _Sockets extends HttpOverrides {}

void main() {
  test('同一个入口识别远程邀请、链接、地址和房间号，拒绝错误输入', () async {
    final host = await Rendezvous.host('123456');
    expect(
      (await Invitation.parse('好友邀请：${host.invitation}')).remote,
      host.invitation,
    );
    for (final a in [
      'http://192.168.1.2:31234/#123456',
      '192.168.1.2:31234 123456',
    ]) {
      final invitation = await Invitation.parse(a);
      expect(invitation.ip, '192.168.1.2');
      expect(invitation.port, 31234);
      expect(invitation.code, '123456');
    }
    expect((await Invitation.parse(' 123456 ')).port, isNull);
    for (final bad in [
      '11',
      'QJ1.230923',
      'http://8.8.8.8:1/#111111',
      'http://10.0.0.3:99999/#678923',
    ]) {
      await expectLater(Invitation.parse(bad), throwsA(isA<LanError>()));
    }
  });

  test('真实 UDP 按号查找房间，错误号码不匹配', () async {
    final socket = await Discovery.listen('101020', 34567, onPort: 0);
    expect(socket, isNotNull);
    try {
      final found = await Discovery.find(
        '101020',
        onPort: socket!.port,
        target: InternetAddress.loopbackIPv4,
      );
      expect(found, (ip: '127.0.0.1', port: 34567));
      await expectLater(
        Discovery.find(
          '999999',
          onPort: socket.port,
          target: InternetAddress.loopbackIPv4,
          wait: const Duration(milliseconds: 120),
        ),
        throwsA(isA<LanError>()),
      );
    } finally {
      socket?.close();
    }
  });

  test('重开房间沿用房主玩法和管理员设置，练习 AI 和好友房分别保留', () async {
    final store = _Store();
    final a = LocalSession(store: store);
    a.settings('云雀', true, false, portrait: '7');
    a.create();
    a.configure(
      RuleConfig(
        sixBonus: 91,
        turnSeconds: 46,
        direction: Direction.counterclockwise,
        targetGames: 3,
      ),
    );
    a.manage(
      [null, null, Difficulty.hard, Difficulty.easy],
      fast: true,
      allow: false,
    );
    a.lobby(dissolve: true);
    a.create(practice: true);
    expect(a.computers.levels.length, 3);
    a.manage(
      [null, Difficulty.easy, Difficulty.easy, Difficulty.normal],
      fast: false,
      allow: true,
    );
    final b = LocalSession(store: store);
    await b.load();
    expect(b.nick, '云雀');
    expect(b.avatar, '7');
    expect(b.code, isNull);
    b.create();
    expect(b.face(b.host), '7');
    expect(b.computers.levels.values, [Difficulty.hard, Difficulty.easy]);
    expect(b.rules.targetGames, 3);
    expect(b.rules.sixBonus, 91);
    expect(b.rules.turnSeconds, 46);
    expect(b.allowJoin, false);
    expect(b.computers.fast, true);
    b.lobby(dissolve: true);
    b.create(practice: true);
    expect(b.computers.levels.values, [
      Difficulty.easy,
      Difficulty.easy,
      Difficulty.normal,
    ]);
    expect(b.avatars.values.toSet().length, 4);
  });

  testWidgets('照片裁成 64 像素缩略图；真实连接同步头像、玩法和 AI，做客不覆盖开房配置', (t) async {
    final aStore = _Store(), bStore = _Store();
    final a = LocalSession(store: aStore), b = LocalSession(store: bStore);
    final result = await t.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        final picture = await thumbnail(
          await File('assets/images/lake.png').readAsBytes(),
        );
        final bytes = base64Decode(picture.substring(Avatar.prefix.length));
        expect(bytes.buffer.asByteData().getUint32(16), 64);
        expect(bytes.length, lessThan(19000));
        expect(() => Avatar.checked('999'), throwsFormatException);
        a.settings('江南', false, false, portrait: '5');
        b.settings('小鱼', true, true, portrait: picture);
        b.create();
        b.configure(RuleConfig(sixBonus: 77));
        b.lobby(dissolve: true);
        try {
          await a.hostLan('127.0.0.1', a.nick);
          await b.joinLan('127.0.0.1', a.port, a.code!, '风来');
          await until(() => a.avatars['风来'] == picture);
          expect(b.face('江南'), '5');
          a.configure(RuleConfig(sixBonus: 101));
          await until(() => b.rules.sixBonus == 101 && a.rules.sixBonus == 101);
          a.manage(
            [null, null, Difficulty.easy, Difficulty.hard],
            fast: true,
            allow: false,
          );
          await until(() => a.computers.fast && b.computers.fast);
          expect(b.avatars.values.toSet().length, 4);
          expect(a.avatars, b.avatars);
          final x = LocalSession(store: bStore),
              y = LocalSession(store: aStore);
          await x.load();
          await y.load();
          expect(x.nick, '风来');
          expect(x.avatar, picture);
          expect(x.rules.sixBonus, 77);
          expect(y.rules.sixBonus, 101);
          y.create();
          expect(y.allowJoin, false);
          expect(y.computers.levels.values, [Difficulty.easy, Difficulty.hard]);
          expect(y.computers.fast, true);
          expect(x.code, isNull);
          expect(aStore.raw, isNot(contains(picture)));
          expect(aStore.raw, isNot(contains('风来')));
          return true;
        } finally {
          b.leaveLan();
          a.leaveLan();
        }
      }, _Sockets()),
    );
    expect(result, true);
  });

  testWidgets('小屏不滚动即可换头像和保存，练习房不显示联机邀请', (t) async {
    final s = LocalSession();
    await mount(t, s, const Size(568, 320));
    Future<void> click(String text) async {
      final button = find.text(text).last;
      expect(button.hitTestable(), findsOneWidget, reason: text);
      await t.tap(button);
      await t.pumpAndSettle();
    }

    await click('编辑资料');
    await tap(t, find.byTooltip('企鹅'));
    await click('保存设置');
    expect(s.avatar, '6');
    await click('单人练习');
    await click('管理员');
    await click('保存管理员设置');
    await click('玩法设置');
    await click('累计');
    await click('保存规则');
    expect(find.text('邀请'), findsNothing);
  });

  testWidgets('明示上一手的方位，剩 2 张和 1 张都有醒目提醒', (t) async {
    final s = LocalSession(random: ArrangedRandom(['3', '', '', '']));
    fill(s);
    s.start();
    await mount(t, s, const Size(710, 385));
    for (var i = 0; i < 26; i++) {
      s.cover(false);
      s.act([s.view.ownHand.first.id]);
      if (i >= 24) {
        final text = i == 24 ? '报双' : '报单';
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        expect(find.text(text), findsOneWidget);
        expect(find.text('单张'), findsOneWidget);
        await t.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        expect(find.text('单张'), findsNothing);
      }
      for (final side in [3, 2, 1]) {
        if (i == 25) {
          await t.pumpAndSettle();
          expect(find.byKey(ValueKey('play-direction-$side')), findsOneWidget);
        }
        s.cover(false);
        s.act(null);
      }
    }
  });
}
