import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'info.dart';
import 'kit.dart';
import 'lan.dart';
import 'table_score.dart' show teamColor;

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
    final outcome = v.gameOutcome!;
    final gap = (v.scores[Team.a]!.totalScore - v.scores[Team.b]!.totalScore)
        .abs();
    final finalMatch = v.matchOutcome != null && v.rules.targetGames != 1;
    final games = v.rules.targetGames;
    return Center(
      child: Container(
        width: 724,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: panel(
          radius: 21,
          color: const Color(0xfa06282c),
          border: const Color(0xffc9aa70),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 34,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: label(
                        games != null && games > 1
                            ? '第 ${v.game} / $games 局'
                            : '第 ${v.game} 局',
                        color: muted,
                        bold: true,
                        size: 16,
                      ),
                    ),
                  ),
                  if (outcome != Outcome.draw) ...[
                    const Icon(
                      Icons.emoji_events_rounded,
                      size: 28,
                      color: gold,
                    ),
                    const SizedBox(width: 7),
                  ],
                  label(winner(outcome), size: 26, bold: true, color: gold),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: label(
                        finalMatch
                            ? '总成绩  ${winner(v.matchOutcome!)}'
                            : gap == 0
                            ? '双方同分'
                            : '本局分差 $gap',
                        size: 16,
                        color: finalMatch ? gold : muted,
                        bold: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            SizedBox(
              height: 153,
              child: Row(
                children: [
                  for (final team in Team.values) ...[
                    if (team == Team.b) const SizedBox(width: 10),
                    Expanded(child: _team(team, v)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 5),
            SizedBox(
              height: 30,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  label('走牌顺序', color: muted, size: 13),
                  const SizedBox(width: 10),
                  for (final (i, id) in v.finishOrder.indexed) ...[
                    if (i > 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          color: muted,
                          size: 15,
                        ),
                      ),
                    Flexible(
                      child: label(
                        id,
                        size: 14,
                        bold: true,
                        color: teamColor(Team.values[v.seats.indexOf(id) % 2]),
                      ),
                    ),
                  ],
                ],
              ),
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
                  s.isHost && !s.canHost
                      ? '开房权限已到期'
                      : !s.isHost
                      ? '等待房主'
                      : s.finished
                      ? '返回房间'
                      : '准备下一局',
                  s.isHost && s.canHost ? s.returnRoom : null,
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

  Widget _team(Team t, GameView v) {
    final tint = teamColor(t);
    final score = v.scores[t]!;
    final won = v.gameOutcome == (t == Team.a ? Outcome.teamA : Outcome.teamB);
    final multi = v.rules.targetGames != 1;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(tint.withValues(alpha: won ? .19 : .09), deep),
            const Color(0xff092e31),
          ],
        ),
        border: Border.all(
          color: tint.withValues(alpha: won ? .94 : .35),
          width: 1.3,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                label(t.label, color: tint, bold: true, size: 18),
                const SizedBox(width: 9),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: label(
                      '${score.totalScore}',
                      size: 40,
                      bold: true,
                      color: won ? tint : paper,
                    ),
                  ),
                ),
                if (multi) ...[
                  label('累计', size: 14, color: muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: label(
                      '${v.cumulativeScores[t]}',
                      size: 22,
                      bold: true,
                      color: paper,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              for (final id in [v.seats[t.index], v.seats[t.index + 2]])
                Expanded(
                  child: Row(
                    children: [
                      Portrait(s.face(id), d: 29, tint: tint),
                      const SizedBox(width: 6),
                      Flexible(child: label(id, bold: true, size: 14)),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
            ],
          ),
          const Divider(height: 16, color: line),
          SizedBox(
            height: 26,
            child: Row(
              children: [
                for (final (text, value) in [
                  ('抓牌分', score.capturedScore),
                  ('喜钱', score.bombBonus),
                  ('走牌奖励', score.finishBonus),
                ])
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          label(text, color: muted, size: 13),
                          const SizedBox(width: 5),
                          label(
                            '$value',
                            size: 17,
                            bold: true,
                            color: value > 0 ? paper : muted,
                          ),
                        ],
                      ),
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
