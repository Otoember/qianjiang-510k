import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';

class SurrenderButton extends StatelessWidget {
  const SurrenderButton(this.s, this.option, {super.key});
  final LocalSession s;
  final Surrender option;

  Future<void> _ask(BuildContext c) async {
    final v = s.view;
    final seat = v.seats.indexOf(v.player);
    final partner = v.seats[(seat + 2) % 4];
    final team = Team.values[seat % 2].label;
    if (option == Surrender.withdraw) {
      s.surrender(option);
      return;
    }
    final accept = option == Surrender.accept;
    final vote = option == Surrender.vote;
    final explanation = switch (option) {
      Surrender.direct => '你的队友是 AI，房主可以直接投降。',
      Surrender.vote => '你和队友「$partner」都同意后才会投降。等待期间可以撤回，牌局继续。',
      Surrender.accept => '队友「$partner」已投票投降。你同意后立即结算。',
      Surrender.withdraw => '',
    };
    final yes = await sheet<bool>(
      c,
      vote
          ? '发起投降投票'
          : accept
          ? '队友申请投降'
          : '确认投降？',
      Builder(
        builder: (ctx) => Column(
          children: [
            Text(explanation, style: type(16)),
            const SizedBox(height: 12),
            Text(
              '投降后$team整场判负，仅保留已入账的分数。',
              style: type(15, color: gold, bold: true),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Command(
                  accept ? '拒绝投降' : '继续游戏',
                  () => Navigator.pop(ctx, false),
                  width: 118,
                  tone: Tone.glass,
                ),
                const SizedBox(width: 14),
                Command(
                  vote ? '投票同意' : '确认投降',
                  () => Navigator.pop(ctx, true),
                  width: 126,
                  tone: Tone.caution,
                ),
              ],
            ),
          ],
        ),
      ),
      width: 414,
    );
    if (!c.mounted ||
        yes == null ||
        s.scene != Scene.table ||
        s.view.player != v.player ||
        s.view.game != v.game) {
      return;
    }
    if (yes || accept) s.surrender(option, decline: !yes);
  }

  @override
  Widget build(BuildContext c) => Command(
    switch (option) {
      Surrender.direct => '投降',
      Surrender.vote => '投票投降',
      Surrender.accept => '队友求降',
      Surrender.withdraw => '撤回投票',
    },
    () => _ask(c),
    width: 76,
    height: 27,
    size: 14,
    tone: option == Surrender.accept ? Tone.amber : Tone.caution,
  );
}
