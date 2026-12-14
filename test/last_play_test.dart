import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/players/turn_clock.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/cards.dart';
import 'package:qianjiang_510k/ui/bomb_effect.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/ui/result.dart';
import 'package:qianjiang_510k/ui/play_banner.dart';
import 'package:qianjiang_510k/ui/table_score.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount;

LocalSession aboutToFinish(String faces) {
  final s = LocalSession(random: ArrangedRandom([faces, '', '', '']));
  fill(s);
  s.start();
  while (s.view.ownHand.length > faces.length) {
    s.cover(false);
    s.act([s.view.ownHand.last.id]);
    while (!s.view.freeLead) {
      s.cover(false);
      s.act(null);
    }
  }
  return s;
}

void main() {
  for (final faces in ['3', 'TT', '555555']) {
    testWidgets('首位走完 $faces 时先看到末手，接风不覆盖牌面', (t) async {
      final s = aboutToFinish(faces);
      await mount(t, s, const Size(710, 385));
      final last = s.view.ownHand.map((c) => c.id).toList();
      s.cover(false);
      s.act(last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(s.view.freeLead, isTrue);
      expect(s.turn, s.view.seats[2]);
      expect(find.byType(Spread), findsOneWidget);
      expect(
        t.widget<Spread>(find.byType(Spread)).cards.map((c) => c.id),
        last,
      );
      expect(
        computerWait(
          s.view,
          Duration.zero,
          bonus: s.winFlash,
          lastPlay: s.lastPlay,
        ),
        lastPlayDuration +
            scoreNoticeDuration +
            (s.winFlash ? bonusNoticeDuration : Duration.zero),
      );
      expect(find.byKey(const ValueKey('play-direction-2')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 900));
      expect(find.byType(Spread), findsOneWidget);
      await t.pump(const Duration(milliseconds: 250));
      await t.pump();
      expect(find.byType(Spread), findsNothing);
      if (s.winFlash) {
        expect(find.text('喜钱 +100 分'), findsOneWidget);
        expect(find.byType(BombEffect), findsNothing);
        await t.pump(bonusNoticeDuration + const Duration(milliseconds: 20));
        await t.pump();
      }
      expect(find.text('${s.host} 已走完'), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byType(Spread), findsNothing);
      s.dispose();
    });
  }
  testWidgets('走完与下家领牌同一帧收到，也先保留走完的那手', (t) async {
    final s = aboutToFinish('TT');
    await mount(t, s, const Size(710, 385));
    final last = s.view.ownHand.map((c) => c.id).toList();
    s.cover(false);
    s.act(last);
    final next = s.view.ownHand.first;
    s.cover(false);
    s.act([next.id]);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(t.widget<Spread>(find.byType(Spread)).cards.map((c) => c.id), last);
    await t.pump(lastPlayDuration);
    await t.pump();
    expect(t.widget<Spread>(find.byType(Spread)).cards.single.id, next.id);
    s.dispose();
  });

  testWidgets('八炸使用高等级特效，保留八张牌和本轮指向，单独计入喜钱', (t) async {
    final s = LocalSession(random: ArrangedRandom(['77777777', '', '', '']));
    fill(s);
    s.start();
    await mount(t, s, const Size(568, 320));
    s.cover(false);
    s.act(s.view.ownHand.take(8).map((c) => c.id).toList());
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.widget<BombEffect>(find.byType(BombEffect)).bomb, Bomb.eight);
    expect(find.text('八炸'), findsOneWidget);
    expect(find.text('喜钱 +400 分'), findsOneWidget);
    expect(find.byType(Face), findsNWidgets(8));
    expect(find.byKey(const ValueKey('play-direction-3')), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.byType(BombEffect), findsNothing);
    expect(find.byType(Face), findsNWidgets(8));
    expect(s.view.scores[Team.a]!.bombBonus, 400);
    s.dispose();
  });

  testWidgets('六炸同时报单，过牌与重新显牌不重复播放，头像提示保留', (t) async {
    final s = LocalSession(random: ArrangedRandom(['5555553', '', '', '']));
    fill(s);
    s.start();
    while (s.view.ownHand.length > 7) {
      s.cover(false);
      s.act([s.view.ownHand.last.id]);
      while (!s.view.freeLead) {
        s.cover(false);
        s.act(null);
      }
    }
    await mount(t, s, const Size(568, 320));
    s.cover(false);
    s.act(s.view.ownHand.take(6).map((c) => c.id).toList());
    await t.pump();
    await t.pump(const Duration(milliseconds: 390));
    expect(find.text('六炸'), findsOneWidget);
    expect(find.text('喜钱 +100 分'), findsOneWidget);
    expect(find.text('报单'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(PlayBanner), matching: find.text('报单')),
      findsNothing,
    );
    expect(
      computerWait(s.view, Duration.zero, bonus: true),
      bonusNoticeDuration,
    );
    await t.pumpAndSettle();
    s.cover(false);
    s.act(null);
    await t.pump();
    expect(find.text('报单'), findsOneWidget);
    expect(find.byType(PlayBanner), findsNothing);
    expect(s.view.scores[Team.a]!.bombBonus, 100);
    s.dispose();
  });

  testWidgets('终局六炸先展示手牌，再发喜钱、收分，最后才显示合计', (t) async {
    final s = LocalSession(random: ArrangedRandom(['', '', '555555', '']));
    fill(s);
    s.start();
    void move(List<int>? ids) {
      s.cover(false);
      s.act(ids);
    }

    void shed(int keep) {
      final player = s.turn;
      while (s.turn == player && s.view.ownHand.length > keep) {
        move([s.view.ownHand.last.id]);
        while (!s.view.freeLead) {
          move(null);
        }
      }
    }

    shed(0);
    shed(6);
    await mount(t, s, const Size(710, 385));
    final old = s.view.scores[Team.a]!.totalScore;
    move(s.view.ownHand.map((c) => c.id).toList());
    await t.pump();
    await t.pump();
    expect(s.scene, Scene.result);
    expect(find.byType(Spread), findsOneWidget);
    expect(find.text('最后一手'), findsOneWidget);
    expect(find.byType(BonusNotice), findsNothing);
    expect(find.byType(Settlement), findsNothing);
    await t.pump(lastPlayDuration + const Duration(milliseconds: 30));
    await t.pump();
    expect(find.text('喜钱 +100 分'), findsOneWidget);
    expect(find.textContaining('抓分 +30 分'), findsNothing);
    expect(find.byType(Settlement), findsNothing);
    await t.pump(bonusNoticeDuration + const Duration(milliseconds: 30));
    await t.pump();
    expect(find.byType(BonusNotice), findsNothing);
    expect(find.textContaining('抓分 +30 分'), findsOneWidget);
    expect(
      t
          .widget<TableScoreboard>(find.byType(TableScoreboard))
          .view
          .scores[Team.a]!
          .totalScore,
      old,
    );
    await t.pump(scoreNoticeDuration);
    await t.pumpAndSettle();
    expect(find.byType(Settlement), findsOneWidget);
    expect(s.view.scores[Team.a]!.totalScore, old + 100 + 30 + 50);
    expect(s.records, hasLength(1));
    s.dispose();
  });
}
