import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'ui_test.dart' show fill, mount, press, tap;

void main() {
  testWidgets('Windows 单人练习点返回后可立即选择联机', (t) async {
    final s = LocalSession();
    await mount(t, s, const Size(1280, 720));
    await press(t, '单人练习');
    await tap(t, find.byTooltip('返回'));
    expect(s.scene, Scene.hall);
    expect(find.text('加入房间').hitTestable(), findsOneWidget);
    expect(s.code, isNull);
    expect(s.ready, isEmpty);
    expect(s.computers.levels, isEmpty);
    await press(t, '加入房间');
    expect(find.text('立即加入'), findsOneWidget);
    await tap(t, find.byTooltip('关闭'));
    await press(t, '创建房间');
    expect(find.text('同一 Wi-Fi'), findsOneWidget);
    expect(find.text('远程联机'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('开局后可以取消退出，再确认回大厅切换模式', (t) async {
    final s = LocalSession(random: Random(5));
    await mount(t, s, const Size(1280, 720));
    await press(t, '单人练习');
    await press(t, '我准备好了');
    await press(t, '开始游戏');
    expect(s.scene, Scene.table);
    await tap(t, find.text('回大厅').hitTestable());
    await tap(t, find.byTooltip('关闭'));
    expect(s.scene, Scene.table);
    expect(s.covered, isFalse);
    await press(t, '回大厅');
    await press(t, '确认退出');
    await t.pump(const Duration(seconds: 60));
    expect(s.code, isNull);
    expect(s.locked, isFalse);
    expect(s.records, isEmpty);
    await press(t, '加入房间');
    expect(find.text('立即加入'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('共用设备可保留房间，退出后再开练习', (t) async {
    final s = LocalSession()..create();
    s.join(1, '乙');
    await mount(t, s, const Size(667, 375));
    await tap(t, find.byTooltip('返回'));
    expect(find.text('添加玩家'), findsOneWidget);
    await press(t, '切换至房主');
    expect(s.isHost, isTrue);
    await press(t, '退出房间');
    await press(t, '确认退出');
    await press(t, '单人练习');
    expect(s.solo, isTrue);
  });

  testWidgets('多局中途退出保留已结算战绩，清除下一局的房间状态', (t) async {
    final s = LocalSession(random: Random(44));
    fill(s);
    s.configure(RuleConfig(targetGames: 2));
    for (final player in s.seats) {
      s.switchTo(player!);
      s.toggleReady();
    }
    s.start();
    while (s.scene == Scene.table) {
      s.cover(false);
      s.act(s.view.freeLead ? [s.view.ownHand.first.id] : null);
    }
    expect(s.scene, Scene.result);
    await mount(t, s, const Size(667, 375));
    await press(t, '回大厅');
    await press(t, '确认退出');
    expect(s.records, hasLength(1));
    expect(s.locked, isFalse);
    expect(find.text('创建房间'), findsOneWidget);
  });

  testWidgets('Windows Esc 退出练习，弹窗打开时只关闭弹窗', (t) async {
    final s = LocalSession();
    await mount(t, s, const Size(1280, 720));
    await press(t, '单人练习');
    await press(t, '管理员');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(s.scene, Scene.room);
    expect(find.text('保存管理员设置'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('加入房间'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
