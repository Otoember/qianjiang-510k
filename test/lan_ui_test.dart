import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/network/server.dart';

import 'ui_test.dart' show mount, press, tap;
import 'preselection_test.dart' show selectCard, selected;
import 'lan_test.dart' show until;

class _RealSockets extends HttpOverrides {}

void main() {
  test('有主 Wi-Fi、热点和蜂窝数据时，主 Wi-Fi 优先，排除蜂窝地址', () {
    expect(LanServer.interfacePriority('wlan0'), 0);
    expect(LanServer.interfacePriority('en0'), 0);
    expect(LanServer.interfacePriority('wlan2'), 1);
    expect(LanServer.interfacePriority('ap0'), 1);
    expect(LanServer.interfacePriority('rmnet_data3'), 3);
    expect(LanServer.interfacePriority('pdp_ip0'), 3);
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('$platform 横屏异地入口，拒绝残缺邀请码并可退出', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final s = LocalSession();
        await mount(
          t,
          s,
          platform == TargetPlatform.iOS
              ? const Size(844, 390)
              : const Size(640, 360),
        );
        await press(t, '加入房间');
        await t.enterText(find.byType(TextFormField).last, 'QJ1.123456');
        await press(t, '立即加入');
        expect(find.text('请粘贴房主发来的完整邀请码'), findsOneWidget);
        expect(s.online, isFalse);
        await tap(t, find.byTooltip('关闭'));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
  testWidgets('窄屏大厅可打开联机入口、切换加入并校验房号', (t) async {
    final s = LocalSession();
    await mount(t, s, const Size(667, 375));
    await press(t, '加入房间');
    await press(t, '立即加入');
    expect(find.textContaining('请输入房间号'), findsOneWidget);
    await tap(t, find.byTooltip('关闭'));
    expect(s.online, isFalse);
  });
  testWidgets('练习退出后用同一会话开房，四部应用通过真实套接字准备、出牌、断线与回桌', (t) async {
    final apps = List.generate(4, (_) => LocalSession());
    final host = apps.first;
    const size = Size(667, 375);
    await mount(t, host, size);
    Future<void> io(Future<void> Function() action) async {
      final result = await t.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          await action();
          return true;
        }, _RealSockets()),
      );
      expect(result, isTrue);
      await t.pumpAndSettle();
    }

    try {
      await press(t, '单人练习');
      await press(t, '我准备好了');
      await press(t, '开始游戏');
      await press(t, '回大厅');
      await press(t, '确认退出');
      await io(() async {
        await LanServer.addresses();
        await host.hostLan('127.0.0.1', '房主');
        for (final (i, p) in apps.indexed.skip(1)) {
          await p.joinLan(host.address, host.port, host.code!, '测试玩家长名$i');
        }
        await until(() => host.seats.last != null);
      });
      expect(find.text('Wi-Fi · 127.0.0.1:${host.port}'), findsOneWidget);
      await press(t, '邀请');
      expect(find.text(host.inviteUrl).hitTestable(), findsOneWidget);
      expect(find.text('复制邀请链接').hitTestable(), findsOneWidget);
      await tap(t, find.byTooltip('关闭'));
      await io(() async {
        host.configure(RuleConfig(targetGames: null));
        await until(() => apps.every((s) => s.manual));
        apps[1].swap(0);
        await until(() => host.swapRequest != null);
      });
      expect(find.text('换座后与 测试玩家长名3 组队'), findsOneWidget);
      await press(t, '同意换座');
      await io(() async {
        await until(
          () => apps.every(
            (s) => s.seats[1] == host.actor && s.swapRequest == null,
          ),
        );
        for (final s in apps) {
          s.toggleReady();
        }
        await until(() => host.canStart);
      });
      await press(t, '开始游戏');
      await io(() => until(() => apps.every((s) => s.scene == Scene.table)));
      expect(apps.where((s) => s.myMove), hasLength(1));
      final active = apps.singleWhere((s) => s.myMove);
      for (final s in apps) {
        expect(s.view.player, s.actor);
        expect(s.view.ownHand, hasLength(27));
        expect(s.covered, isFalse);
      }
      await io(() async {
        active.act([active.view.ownHand.first.id]);
        await until(() => apps.every((s) => s.view.table.length == 1));
        if (host.myMove) {
          host.act(null);
          await until(
            () => apps.every((s) => s.view.passed.contains(host.actor)),
          );
        }
      });
      expect(host.myMove, isFalse);
      final saved = host.view.ownHand.first.id;
      await selectCard(t, saved);
      expect(selected(t), {saved});
      await io(() async {
        final other = apps.singleWhere((s) => s.myMove);
        other.act(null);
        await until(
          () => apps.every((s) => s.view.passed.contains(other.actor)),
        );
      });
      expect(selected(t), {saved});
      await io(() async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await until(() => apps.every((s) => s.paused));
      });
      expect(find.text('对局暂停'), findsOneWidget);
      await io(() async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await until(() => apps.every((s) => !s.paused));
      });
      expect(host.covered, isTrue);
      await press(t, '查看手牌');
      expect(active.view.ownHand, hasLength(26));
      expect(apps.where((s) => s.myMove), hasLength(1));
      expect(find.text('对局暂停'), findsNothing);
      await press(t, '回大厅');
      await press(t, '解散房间');
      await io(() => until(() => apps.skip(1).every((s) => s.paused)));
      await press(t, '单人练习');
      // WebSocket.close schedules its five-second timeout in the UI test clock.
      await t.pump(const Duration(seconds: 6));
      expect(host.solo, isTrue);
      expect(host.scene, Scene.room);
    } finally {
      await t.runAsync(() async {
        for (final s in apps) {
          if (s.online) s.leaveLan();
        }
      });
      await t.pumpAndSettle();
    }
  });
}
