import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/audio/game_audio.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/ui/turn_glow.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount, press;

void main() {
  final rejected = throwsA(isA<RuleViolation>());
  test('只记录已生效的公开操作，收轮后保留顺序，换局清空', () {
    final g = startGame(
      rules: RuleConfig(targetGames: 2),
      random: ArrangedRandom(['5', '', '', '']),
    );
    final before = g.current;
    expect(() => g.pass('A'), rejected);
    final card = before.ownHand.first;
    expect(() => g.play('A', [card.id, card.id]), rejected);
    g.play('A', [card.id], timedOut: true);
    g.passToLeader();
    expect(before.moves, isEmpty);
    final moves = g.viewFor('B').moves;
    expect(moves.map((e) => e.seat), [0, 1, 2, 3]);
    expect(moves.every((e) => e.trick == 1), isTrue);
    expect(moves.first.timedOut, isTrue);
    expect(moves.expand((e) => e.cards), [card]);
    expect(() => moves.clear(), throwsUnsupportedError);
    expect(() => moves.first.cards.clear(), throwsUnsupportedError);
    expect(Wire.readMoves(Wire.moves(moves)).last.cards, isEmpty);
    expect(g.current.trick, 2);
    final another = startGame(rules: RuleConfig(targetGames: 2));
    another.shed();
    another.shed();
    final finalView = another.viewFor('A');
    expect(finalView.moves.last.cards, isNotEmpty);
    expect(finalView.moves.expand((e) => e.cards), another.playedCards);
    readyAndStart(another);
    expect(another.current.moves, isEmpty);
  });

  test('领先方双人投降立即整场判负，桌面分和余牌不入账，不能重复结算', () {
    final g = startGame(
      rules: RuleConfig(targetGames: 3, countLeftovers: true),
      random: ArrangedRandom(['5K', '', '', '']),
    );
    g.leadFirst(1);
    g.passToLeader();
    g.leadFirst(1);
    expect(g.current.pendingScore, 10);
    expect(() => g.surrender('A', Surrender.direct), rejected);
    g.surrender('A', Surrender.vote);
    expect(() => g.surrender('A', Surrender.vote), rejected);
    g.surrender('B', Surrender.vote);
    expect(g.phase, Phase.playing);
    g.surrender('C', Surrender.accept);
    expect(g.phase, Phase.ended);
    expect(g.history.single.surrendered, Team.a);
    expect(g.cumulative(Team.a), 5);
    expect(g.cumulative(Team.b), 0);
    expect(g.outcome, Outcome.teamB);
    for (final p in players) {
      final v = g.viewFor(p);
      expect(v.gameOutcome, Outcome.teamB);
      expect(v.matchOutcome, Outcome.teamB);
      expect(v.leftovers, isEmpty);
      expect(v.ownHand, isEmpty);
      expect(v.pendingScore, 0);
      expect(v.turn, isNull);
      expect(v.surrenderOption, isNull);
    }
    expect(() => g.surrender('D', Surrender.accept), rejected);
    expect(g.history, hasLength(1));
  });

  test('投票分队可撤回、拒绝，暂停或掉线不能误判', () {
    final g = startGame();
    g.surrender('A', Surrender.vote);
    expect(g.viewFor('B').surrenderOption, Surrender.vote);
    g.surrender('A', Surrender.withdraw);
    expect(() => g.surrender('C', Surrender.accept), rejected);
    g.surrender('C', Surrender.vote);
    g.surrender('A', Surrender.accept, decline: true);
    expect(g.viewFor('C').surrenderOption, Surrender.vote);
    g.surrender('D', Surrender.vote);
    g.setPaused('A', true);
    expect(() => g.surrender('B', Surrender.accept), rejected);
    g.setPaused('A', false);
    g.disconnect('D');
    g.confirmResynced('D');
    expect(() => g.surrender('B', Surrender.accept), rejected);
    g.surrender('D', Surrender.vote);
    g.surrender('B', Surrender.vote);
    expect(g.outcome, Outcome.teamA);
  });

  test('人机房主与真人队友须双票，只有 AI 队友且对方有 AI 时可直接判负', () {
    GameEngine match(Set<String> ai) {
      final g = GameEngine(host: 'A', players: players, computers: ai);
      readyAndStart(g);
      return g;
    }

    final mixed = match({'B', 'D'});
    expect(() => mixed.surrender('A', Surrender.direct), rejected);
    expect(mixed.viewFor('A').surrenderOption, Surrender.vote);
    final single = match({'C'});
    expect(() => single.surrender('A', Surrender.direct), rejected);
    final g = match({'B', 'C'});
    expect(() => g.surrender('D', Surrender.direct), rejected);
    expect(() => g.surrender('B', Surrender.vote), rejected);
    g.surrender('A', Surrender.direct);
    expect(g.outcome, Outcome.teamB);
  });

  if (!Platform.isWindows) return;
  testWidgets('开局轮到自己提示一次，确认投降结束人机整场', (t) async {
    final s = LocalSession(random: ArrangedRandom(['5', '', '', '']));
    addTearDown(s.dispose);
    s.create(practice: true);
    s.toggleReady();
    s.start();
    final audio = SoundScene();
    final sounds = <Cue>[];
    for (var i = 0; i < 2; i++) {
      audio.update(s, (cue, delay) => sounds.add(cue));
    }
    expect(sounds.where((cue) => cue == Cue.turn), hasLength(1));
    await mount(t, s, const Size(568, 320));
    expect(find.textContaining('轮到你'), findsNothing);
    expect(find.text('自由出牌'), findsNothing);
    expect(t.widget<TurnGlow>(find.byType(TurnGlow)).active, isTrue);
    await press(t, '投降');
    await press(t, '继续游戏');
    expect(s.scene, Scene.table);
    await press(t, '投降');
    await press(t, '确认投降');
    expect(s.scene, Scene.result);
    expect(find.text('乙队胜'), findsWidgets);
    expect(s.records.single['surrendered'], 0);
    expect(s.view.moves, isEmpty);
  });

  testWidgets('共用电脑按揭牌座位投票，可逐轮查看，结算及战绩保留记录', (t) async {
    final s = LocalSession(random: ArrangedRandom(['55', '6', '7', '8']));
    addTearDown(s.dispose);
    fill(s);
    s.start();
    for (var i = 0; i < 4; i++) {
      s.cover(false);
      s.act(i == 0 ? [s.view.ownHand.first.id] : null);
    }
    s.cover(false);
    await mount(t, s, const Size(667, 375));
    await press(t, '投票投降');
    await press(t, '投票同意');
    expect(s.scene, Scene.table);
    expect(find.text('撤回投票'), findsOneWidget);
    s.act([s.view.ownHand.first.id]);
    s.cover(false);
    s.act(null);
    s.cover(false);
    await t.pumpAndSettle();
    final before = s.view;
    await press(t, '出牌记录');
    await press(t, '上一轮');
    expect(find.text('第 1 / 2 轮  ·  4 次操作'), findsOneWidget);
    await press(t, '最新');
    await press(t, '返回牌桌');
    expect(s.view.turn, before.turn);
    expect(s.view.moves, before.moves);
    await press(t, '队友求降');
    await press(t, '确认投降');
    expect(s.scene, Scene.result);
    expect(s.records.single['moves'], Wire.moves(before.moves));
    await press(t, '出牌记录');
    await t.tap(find.byTooltip('关闭'));
    await t.pumpAndSettle();
    await press(t, '回大厅');
    await press(t, '战绩');
    await press(t, '查看详情');
    expect(find.text('甲队投降 · 全场乙队胜'), findsOneWidget);
    await press(t, '出牌记录');
    expect(find.text('第 2 / 2 轮  ·  2 次操作'), findsOneWidget);
  });
}
