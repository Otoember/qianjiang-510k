// flutter test --dart-define=QJ_MEMBER=true test/member_edition.dart
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:cryptography/cryptography.dart';
import 'package:qianjiang_510k/access/grant.dart';
import 'package:qianjiang_510k/access/host_access.dart';

import 'access_test.dart' show FakeVault;

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/edition.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/hub.dart';
import 'package:qianjiang_510k/network/peer.dart';
import 'package:qianjiang_510k/network/room.dart';
import 'package:qianjiang_510k/network/server.dart';
import 'package:qianjiang_510k/network/ws_pipe.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'lan_test.dart' show until;
import 'ui_test.dart' show mount, press;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets('成员申请并激活后能开房，过期后原房间也不能再发牌', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String copied = '';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final pair = await Ed25519().newKeyPair();
    final vault = FakeVault();
    final access = HostAccess(vault, key: await pair.extractPublicKey());
    final s = LocalSession(access: access);
    await mount(t, s, const Size(640, 360));
    await press(t, '申请开房权限');
    await press(t, '复制申请码');
    expect(find.text('申请码已复制，请发给管理员'), findsOneWidget);
    expect(copied, await access.request());
    final code = await Issuer(pair).sign(copied, 6);
    await t.enterText(find.byType(TextField), code);
    await press(t, '激活开房权限');
    expect(find.text('临时房主'), findsOneWidget);
    expect(find.text('单人练习'), findsNothing);
    await press(t, '创建房间');
    expect(find.text('共用设备'), findsNothing);
    expect(find.text('远程联机'), findsOneWidget);
    await t.tap(find.byTooltip('关闭'));
    await t.pumpAndSettle();
    final guests = List.generate(3, (_) => LocalSession());
    final ok = await t.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        try {
          await s.hostLan('127.0.0.1', '临时房主');
          for (final (i, g) in guests.indexed) {
            await g.joinLan(s.address, s.port, s.code!, '成员$i');
            g.toggleReady();
          }
          s.toggleReady();
          await until(() => s.canStart);
          expect(s.isHost, true);
          vault.ms += const Duration(hours: 6).inMilliseconds;
          s.start();
          await until(() => !s.canHost);
          expect(s.scene, Scene.room);
          expect(s.canStart, false);
          s.leaveLan();
          await expectLater(
            s.hostLan('127.0.0.1', '重试'),
            throwsA(isA<LanError>()),
          );
          return true;
        } finally {
          for (final g in guests) {
            g.dispose();
          }
        }
      }, _Sockets()),
    );
    await t.pumpAndSettle();
    expect(ok, true);
    expect(find.text('开房权限已到期'), findsOneWidget);
    s.dispose();
  });

  testWidgets('激活后的成员能在有效期内开局，过期后保留当前牌桌', (t) async {
    final result = await t.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        final pair = await Ed25519().newKeyPair();
        final vault = FakeVault();
        final access = HostAccess(vault, key: await pair.extractPublicKey());
        await access.activate(
          await Issuer(pair).sign(await access.request(), 24),
        );
        final host = LocalSession(access: access);
        final others = List.generate(3, (_) => LocalSession());
        try {
          await host.hostLan('127.0.0.1', '临时房主');
          for (final (i, s) in others.indexed) {
            await s.joinLan(host.address, host.port, host.code!, '好友$i');
            s.toggleReady();
          }
          host.toggleReady();
          await until(() => host.canStart);
          host.start();
          await until(
            () =>
                others.every((g) => g.scene == Scene.table) &&
                host.scene == Scene.table,
          );
          vault.ms += const Duration(hours: 24).inMilliseconds;
          await access.refresh();
          expect(host.canHost, false);
          final player = [host, ...others].firstWhere((s) => s.myMove);
          player.act([player.view.ownHand.first.id]);
          await until(() => host.view.table.isNotEmpty);
          expect(host.scene, Scene.table);
          return true;
        } finally {
          for (final s in others) {
            s.dispose();
          }
          host.dispose();
        }
      }, _Sockets()),
    );
    expect(result, true);
  });

  testWidgets('成员版只提供加入入口，不能开房、练习或持房主凭据入座', (t) async {
    expect(memberOnly, true);
    final s = LocalSession();
    await mount(t, s, const Size(640, 360));
    expect(find.text('成员版'), findsOneWidget);
    expect(find.text('创建房间'), findsNothing);
    expect(find.text('单人练习'), findsNothing);
    s.create();
    s.create(practice: true);
    s.join(1, '玩家');
    s.returnRoom();
    expect(s.scene, Scene.hall);
    expect(s.code, isNull);
    expect(s.canEdit || s.canStart || s.isHost, false);
    final denied = throwsA(isA<LanError>());
    await expectLater(s.hostLan('127.0.0.1', '甲'), denied);
    await expectLater(s.openP2p('甲', progress: (_) {}), denied);
    await expectLater(
      s.joinLan('127.0.0.1', 9999, '123456', '甲', hostKey: 'key'),
      denied,
    );
    await expectLater(LanServer.open('甲', html: ''), denied);
    await press(t, '加入房间');
    expect(find.text('立即加入').hitTestable(), findsOneWidget);
    expect(find.text('立即开房'), findsNothing);
  });

  testWidgets('普通房主和三名成员通过真实连接入座、准备和发牌', (t) async {
    final result = await t.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final hub = GameHub(LanRoom('房主'));
        http.listen((req) async {
          hub.accept(
            WsPipe(await WebSocketTransformer.upgrade(req)),
            local: true,
          );
        });
        const ip = '127.0.0.1';
        final host = LanPeer(
          address: ip,
          port: http.port,
          code: hub.code,
          name: '房主',
          token: hub.hostKey,
          onState: (_) {},
          onStatus: (_) {},
        );
        final members = List.generate(3, (_) => LocalSession());
        try {
          await host.connect();
          for (final (i, s) in members.indexed) {
            await s.joinLan(ip, http.port, hub.code, '玩家$i');
            s.toggleReady();
          }
          host.send('ready', {'value': true});
          await until(() => members.every((s) => s.ready.length == 4));
          for (final s in members) {
            expect(s.canEdit || s.canStart || s.isHost, false);
            s.start();
            expect(s.scene, Scene.room);
          }
          host.send('start');
          await until(() => members.every((s) => s.scene == Scene.table));
          for (final s in members) {
            expect(s.view.ownHand, hasLength(27));
            expect(s.view.player, s.actor);
          }
          return true;
        } finally {
          for (final s in members) {
            s.dispose();
          }
          host.close();
          await hub.close();
          await http.close(force: true);
        }
      }, _Sockets()),
    );
    expect(result, true);
  });
}
