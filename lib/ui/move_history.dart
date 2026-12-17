import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'cards.dart';
import 'kit.dart';
import 'turn_glow.dart';
import 'table_score.dart';

void reviewMoves(BuildContext c, LocalSession session) {
  final initial = session.view;
  sheet<void>(
    c,
    '出牌记录 · 第 ${initial.game} 局',
    ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        if (session.scene != Scene.table && session.scene != Scene.result ||
            session.view.game != initial.game) {
          return label('本局已结束');
        }
        final v = session.view;
        return MoveHistory(
          v.seats,
          v.moves,
          live: session.scene == Scene.table,
          myTurn:
              session.scene == Scene.table &&
              session.myMove &&
              !session.covered &&
              !session.autoPassing,
          paused: session.paused,
        );
      },
    ),
    width: 684,
    fixed: true,
  );
}

class MoveHistory extends StatefulWidget {
  const MoveHistory(
    this.seats,
    this.moves, {
    super.key,
    this.live = false,
    this.myTurn = false,
    this.paused = false,
  });
  final List<String> seats;
  final List<PublicMove> moves;
  final bool live, myTurn, paused;

  @override
  State<MoveHistory> createState() => _MoveHistoryState();
}

class _MoveHistoryState extends State<MoveHistory> {
  // Browsing an old trick stays put even if the table advances.
  int? selected;
  @override
  Widget build(BuildContext context) {
    final moves = widget.moves;
    final last = moves.lastOrNull?.trick ?? 1;
    final number = selected ?? last;
    final rows = moves.where((e) => e.trick == number).toList();
    void go(int? n) => setState(() => selected = n);
    return SizedBox(
      height: 416,
      child: Column(
        children: [
          Row(
            children: [
              Command(
                '上一轮',
                number > 1 ? () => go(number - 1) : null,
                width: 81,
                height: 33,
                size: 14,
                tone: Tone.glass,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Center(
                  child: label(
                    '第 $number / $last 轮  ·  ${rows.length} 次操作',
                    bold: true,
                    size: 16,
                    color: gold,
                  ),
                ),
              ),
              Command(
                '下一轮',
                number < last ? () => go(number + 1) : null,
                width: 81,
                height: 33,
                size: 14,
                tone: Tone.glass,
              ),
              const SizedBox(width: 8),
              Command(
                '最新',
                selected == null ? null : () => go(null),
                width: 62,
                height: 33,
                size: 14,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: rows.isEmpty
                ? Center(child: label('本局还没人出牌', color: muted))
                : ListView.separated(
                    key: ValueKey(number),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (_, i) =>
                        _MoveRow(rows[i], widget.seats[rows[i].seat], i + 1),
                  ),
          ),
          if (widget.live) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: label(
                      widget.paused ? '牌局已暂停' : '回看期间牌局照常进行',
                      size: 15,
                      color: muted,
                    ),
                  ),
                ),
                TurnGlow(
                  active: widget.myTurn,
                  child: Command(
                    '返回牌桌',
                    () => Navigator.pop(context),
                    width: 105,
                    height: 33,
                    size: 14,
                    tone: widget.myTurn ? Tone.amber : Tone.teal,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MoveRow extends StatelessWidget {
  const _MoveRow(this.move, this.name, this.index);
  final PublicMove move;
  final String name;
  final int index;
  @override
  Widget build(BuildContext context) {
    final team = Team.values[move.seat % 2];
    final tint = teamColor(team);
    final cards = move.cards;
    final play = cards.isEmpty ? null : Play.recognize(cards);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: play == null ? .035 : .09),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          SizedBox(width: 28, child: label('$index', color: muted, size: 13)),
          const SizedBox(width: 7),
          SizedBox(
            width: 114,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label(name, color: tint, bold: true, size: 16),
                label(
                  '${team.label} · ${move.seat + 1} 号位',
                  color: muted,
                  size: 12,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 82,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label(
                  play == null ? '过牌' : playName(play),
                  color: play == null ? muted : paper,
                  bold: play != null,
                ),
                if (move.timedOut) label('超时', color: gold, size: 12),
              ],
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 3,
              runSpacing: 3,
              children: [
                for (final card in cards)
                  Semantics(
                    label: cardName(card),
                    child: SizedBox(
                      width: 32,
                      height: 45,
                      child: Face(card, corner: 17, compact: true, full: false),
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
