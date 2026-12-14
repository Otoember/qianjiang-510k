import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';

Color teamColor(Team team) => team == Team.a ? mint : gold;

int matchTotal(GameView view, Team team) =>
    view.cumulativeScores[team]! +
    (view.gameOutcome == null ? view.scores[team]!.totalScore : 0);

/// Only the capture line is the pot. An empty pot has no ledger entry.
class RoundScore {
  const RoundScore(this.trick, this.team, this.player, this.points);
  final int trick, points;
  final Team team;
  final String player;
  Color get color => teamColor(team);
  String get amount => points == 0 ? '0 分' : '+$points 分';

  static RoundScore? closed(
    GameView before,
    GameView now,
    List<ScoreEntry> ledger,
  ) {
    if (before.game != now.game || before.gameOutcome != null) return null;
    final ending = now.gameOutcome != null;
    if (!ending && now.trick <= before.trick) return null;
    // The final trick ends the deal without advancing its number.
    final n = ending ? now.trick : now.trick - 1;
    for (final e in ledger.reversed) {
      if (e.trick < n) break;
      if (e.game == now.game &&
          e.trick == n &&
          e.source == ScoreSource.capture) {
        return RoundScore(n, e.team, e.player, e.points);
      }
    }
    if (now.table.isNotEmpty) return null;
    final winner = now.finishOrder.length > before.finishOrder.length
        ? now.finishOrder.last
        : now.turn;
    if (winner == null) return null;
    return RoundScore(n, Team.values[now.seats.indexOf(winner) % 2], winner, 0);
  }
}

class TableScoreboard extends StatelessWidget {
  const TableScoreboard(this.view, this.recent, this.open, {super.key});
  final GameView view;
  final RoundScore? recent;
  final VoidCallback open;

  Widget side(Team team) {
    final color = teamColor(team);
    final score = view.scores[team]!;
    final won = recent?.team == team && recent!.points > 0;
    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: color.withValues(alpha: won ? .23 : .07),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: won ? color : Colors.transparent),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _ScoreValue(team.label, score.totalScore, color),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Tooltip(
      message: '查看积分明细',
      child: GestureDetector(
        onTap: open,
        child: Container(
          width: 232,
          height: 56,
          padding: const EdgeInsets.all(3),
          decoration: panel(radius: 13, color: deep),
          child: Row(
            children: [
              side(Team.a),
              const SizedBox(width: 3),
              side(Team.b),
              const SizedBox(
                width: 25,
                child: Icon(
                  Icons.receipt_long_outlined,
                  size: 17,
                  color: muted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ScoreValue extends StatelessWidget {
  const _ScoreValue(
    this.title,
    this.value,
    this.tint, {
    this.numberColor = paper,
  });
  final String title;
  final int value;
  final Color tint, numberColor;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      label(title, color: tint, bold: true, size: 14),
      label('$value', color: numberColor, bold: true, size: 24),
    ],
  );
}

/// Pending points are independent of the scoreboard's delayed totals.
class PotScore extends StatelessWidget {
  const PotScore(this.points, {super.key});
  final int points;
  @override
  Widget build(BuildContext context) {
    final active = points > 0;
    return Semantics(
      label: '桌面 $points 分',
      excludeSemantics: true,
      child: Container(
        width: 64,
        height: 56,
        decoration: panel(
          radius: 13,
          color: active ? const Color(0xff49331b) : deep,
          border: active ? gold : line,
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: _ScoreValue(
            '桌面分',
            points,
            active ? gold : muted,
            numberColor: active ? gold : muted,
          ),
        ),
      ),
    );
  }
}

/// A short, non-modal result. The next play can use the centre immediately.
class RoundNotice extends StatelessWidget {
  const RoundNotice(this.round, {super.key});
  final RoundScore round;
  @override
  Widget build(BuildContext context) {
    final r = round;
    final tint = r.color;
    return Center(
      child: Semantics(
        liveRegion: true,
        child: Container(
          width: 268,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(tint.withValues(alpha: .17), deep),
                deep,
              ],
            ),
            border: Border.all(color: tint.withValues(alpha: .8), width: 1.4),
            boxShadow: [
              const BoxShadow(
                color: Color(0x68001016),
                blurRadius: 14,
                offset: Offset(0, 5),
              ),
              BoxShadow(color: tint.withValues(alpha: .14), blurRadius: 24),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(child: Divider(color: line)),
                  const SizedBox(width: 10),
                  label(
                    '第 ${r.trick} 轮 · ${r.points == 0 ? "无分牌" : "本轮抓分"}',
                    color: muted,
                    size: 13,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(child: Divider(color: line)),
                ],
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.emoji_events_rounded, size: 27, color: tint),
                    const SizedBox(width: 6),
                    label(r.team.label, color: tint, size: 24, bold: true),
                    const SizedBox(width: 15),
                    label(r.amount, color: paper, size: 34, bold: true),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              label('${r.player} 收牌', size: 14, color: tint, bold: true),
            ],
          ),
        ),
      ),
    );
  }
}
