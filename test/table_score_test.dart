import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/ui/table_score.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount;

void main() {
  testWidgets('收桌后显示队伍和抓分，下一手保留小提示，零分轮不沿用旧分数', (t) async {
    final s = LocalSession(random: ArrangedRandom(['5TK3', '', '', '']));
    fill(s);
    s.start();
    await mount(t, s, const Size(710, 385));
    void lead(int count) {
      s.cover(false);
      s.act(s.view.ownHand.take(count).map((c) => c.id).toList());
    }

    void pass() {
      s.cover(false);
      s.act(null);
    }

    lead(3);
    pass();
    pass();
    await t.pump();
    final pot = find.byType(PotScore);
    expect(t.widget<PotScore>(pot).points, 25);
    expect(find.descendant(of: pot, matching: find.text('25')), findsOneWidget);
    expect(find.text('第 1 局 · 1 轮'), findsOneWidget);
    final totals = t.getRect(find.byType(TableScoreboard));
    final area = t.getRect(pot);
    expect(area.left, greaterThan(totals.right));
    expect(area.center.dy, closeTo(totals.center.dy, 0.1));
    expect(area.right, lessThan(t.getRect(find.text('第 1 局 · 1 轮')).left));
    expect(find.byType(RoundNotice), findsNothing);
    pass();
    await t.pump();
    expect(t.widget<PotScore>(pot).points, 0);
    expect(t.getRect(pot), area);
    final panel = find.byType(RoundNotice);
    expect(
      find.descendant(of: panel, matching: find.text('甲队')),
      findsOneWidget,
    );
    expect(find.text('+25 分'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 400));
    lead(1);
    await t.pump();
    expect(panel, findsNothing);
    expect(find.text('上轮 甲队 +25 分'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      pass();
    }
    await t.pump();
    expect(find.text('0 分'), findsOneWidget);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(s.view.scores[Team.a]!.totalScore, 25);
    s.lobby(dissolve: true);
  });

  test('收分不包含喜钱，终局累计不重复加入本局和走牌奖励', () {
    final g = startGame(random: ArrangedRandom(['555555', '', '', '']));
    final before = g.current;
    g.play(g.turn!, before.ownHand.take(6).map((c) => c.id).toList());
    g.passToLeader();
    final r = RoundScore.closed(before, g.current, g.ledger)!;
    expect(r.points, 30);
    expect(g.current.scores[r.team]!.bombBonus, 100);
    g.shed(keep: 0);
    g.shed(keep: 1);
    final last = g.current;
    g.play(g.turn!, [last.ownHand.single.id]);
    final end = g.viewFor('A');
    final result = RoundScore.closed(last, end, g.ledger)!;
    expect(result.trick, last.trick);
    expect(result.points, last.ownHand.single.points);
    expect(matchTotal(end, result.team), g.cumulative(result.team));
    expect(RoundScore.closed(end, end, g.ledger), isNull);
  });
}
