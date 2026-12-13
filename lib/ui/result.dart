import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'info.dart';
import 'kit.dart';
import 'lan.dart';

String winner(Outcome value) => switch (value) {
  Outcome.draw => '平局',
  Outcome.teamA => '甲队胜',
  Outcome.teamB => '乙队胜',
};

class Settlement extends StatelessWidget {
  const Settlement(this.s, {super.key});
  final LocalSession s;
  @override
  Widget build(BuildContext c) {
    final v = s.view;
    return Center(
      child: Container(
        width: 680,
        padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 12),
        decoration: panel(
          radius: 22,
          color: const Color(0xf0092c2e),
          border: gold,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            label(
              '第 ${v.game} 局  ${winner(v.gameOutcome!)}',
              size: 30,
              color: gold,
              brush: true,
            ),
            const SizedBox(height: 6),
            label(s.notice, color: s.winFlash ? gold : mint),
            const SizedBox(height: 11),
            Row(
              children: [
                for (final team in Team.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _score(team, v),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            label('走牌顺序   ${v.finishOrder.join("   →   ")}', size: 14),
            if (v.matchOutcome != null && s.rules.targetGames != 1)
              label(
                '比赛结束 · ${winner(v.matchOutcome!)}',
                color: gold,
                bold: true,
              ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Command(
                  '积分明细',
                  () => bill(c, s),
                  tone: Tone.glass,
                  width: 110,
                  height: 38,
                ),
                const SizedBox(width: 10),
                Command(
                  s.online ? (s.isHost ? '解散房间' : '退出房间') : '回大厅',
                  s.online
                      ? () => leaveNetwork(c, s)
                      : s.finished
                      ? () => s.lobby(dissolve: true)
                      : () => leaveLocal(c, s),
                  width: 105,
                  height: 38,
                ),
                if (!s.finished && s.manual && s.isHost) ...[
                  const SizedBox(width: 10),
                  Command('结束比赛', s.endMatch, width: 110, height: 38),
                ],
                const SizedBox(width: 10),
                Command(
                  !s.isHost
                      ? '等待房主'
                      : s.finished
                      ? '返回房间'
                      : '准备下一局',
                  s.isHost ? s.returnRoom : null,
                  tone: Tone.flame,
                  width: 145,
                  height: 38,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _score(Team t, GameView v) {
    final n = v.scores[t]!;
    final tint = t == Team.a ? mint : gold;
    final i = t.index;
    return Container(
      decoration: panel(color: ink, border: tint),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Column(
        children: [
          label(
            '${t.label}   ${v.seats[i]}  ·  ${v.seats[i + 2]}',
            size: 16,
            color: tint,
            bold: true,
          ),
          label('${n.totalScore}', size: 32, color: tint, bold: true),
          for (final (title, value) in [
            ('抓牌分', n.capturedScore),
            ('喜钱', n.bombBonus),
            ('走牌奖励', n.finishBonus),
            ('累计总分', v.cumulativeScores[t]!),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  label(title, color: muted),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: label('$value', bold: true),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
