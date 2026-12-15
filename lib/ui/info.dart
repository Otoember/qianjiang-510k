import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';
import 'cards.dart';
export 'rule_summary.dart' show rulesDialog;
import 'table_score.dart';

export 'history.dart' show historyDialog;
export 'profile.dart' show preferences, sit;

Future<void> leaveLocal(BuildContext c, LocalSession s) async {
  final playing = s.scene == Scene.table;
  if (playing && !s.solo) s.cover();
  if (await confirm(
    c,
    playing ? '退出牌局' : '退出房间',
    s.locked ? '退出会解散房间，未完成的比赛无法继续。已结算的战绩会保留。' : '退出会清空本机座位，已完成的战绩会保留。',
    '确认退出',
  )) {
    s.lobby(dissolve: true);
  }
}

Future<void> copyInvite(BuildContext c, LocalSession s) async {
  final value = s.inviteUrl;
  await Clipboard.setData(ClipboardData(text: value));
  if (c.mounted) toast(c, '已复制，发给好友即可');
}

void invite(BuildContext c, LocalSession s) {
  final value = s.inviteUrl;
  final qr = QrImage(
    QrCode(
      payload: QrPayload.fromString(value),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    ),
  );
  sheet<void>(
    c,
    s.p2p ? '邀请好友' : '扫码加入',
    ActionBody(
      action: Command(
        s.p2p ? '复制邀请码' : '复制邀请链接',
        () => copyInvite(c, s),
        tone: Tone.amber,
        icon: Icons.copy_rounded,
      ),
      children: [
        Row(
          children: [
            CustomPaint(size: const Size.square(152), painter: _Code(qr)),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(
                    s.p2p ? '远程邀请码' : '同一 Wi-Fi · 房间号',
                    color: mint,
                    bold: true,
                  ),
                  if (!s.p2p)
                    label(s.code!, size: 25, bold: true, space: 4, color: gold),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: SelectableText(
                      value,
                      style: type(15, color: gold, bold: true),
                    ),
                  ),
                  Text(
                    s.p2p
                        ? '请好友打开「加入房间」，粘贴完整邀请码。'
                        : s.discoverable
                        ? '好友连同一 Wi-Fi 后，扫码或输入房间号即可加入。'
                        : '请用相机扫码，或在「加入房间」粘贴链接。',
                    style: type(13, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
    width: 578,
    fixed: true,
  );
}

class _Code extends CustomPainter {
  const _Code(this.qr);
  final QrImage qr;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final side = size.width / (qr.moduleCount + 8);
    final pen = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < qr.moduleCount; y++) {
      for (var x = 0; x < qr.moduleCount; x++) {
        if (qr.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * side, (y + 4) * side, side, side),
            pen,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Code old) => old.qr != qr;
}

void bill(BuildContext c, LocalSession s) {
  sheet<void>(
    c,
    '积分明细 · 第 ${s.view.game} 局',
    ListenableBuilder(
      listenable: s,
      builder: (_, _) {
        if (s.scene != Scene.table && s.scene != Scene.result) {
          return label('本局已结束');
        }
        final v = s.view;
        final entries = s.ledger;
        final credits = entries.reversed.where(
          (e) => e.game == v.game && e.source != ScoreSource.pending,
        );
        final multi = v.rules.targetGames != 1;
        Widget row(Team? team) {
          final score = v.scores[team];
          final totalIndex =
              3 +
              (v.rules.countLeftovers ? 1 : 0) +
              (v.rules.bonusEnabled ? 1 : 0);
          final color = team == null ? muted : teamColor(team);
          return Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: team == null
                  ? Colors.transparent
                  : color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                for (final (i, value) in [
                  team?.label ?? '队伍',
                  score?.capturedScore ?? '抓分',
                  if (v.rules.countLeftovers) score?.leftoverScore ?? '余牌分',
                  if (v.rules.bonusEnabled) score?.bombBonus ?? '喜钱',
                  score?.finishBonus ?? '走牌奖励',
                  score?.totalScore ?? '本局总分',
                  if (multi) team == null ? '累计' : matchTotal(v, team),
                ].indexed)
                  Expanded(
                    child: Center(
                      child: label(
                        '$value',
                        size: team == null
                            ? 13
                            : i == totalIndex
                            ? 20
                            : 16,
                        color: team == null || i == 0 || i >= totalIndex
                            ? color
                            : paper,
                        bold: team != null && (i == 0 || i == totalIndex),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }

        return Column(
          children: [
            row(null),
            for (final t in Team.values) row(t),
            const SizedBox(height: 10),
            Row(
              children: [
                label('得分记录', bold: true, size: 16),
                const Spacer(),
                if (v.pendingScore > 0)
                  label('桌面 ${v.pendingScore} 分待收', size: 14, color: gold),
              ],
            ),
            const Divider(color: line, height: 18),
            if (credits.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: label('本局还没有得分', color: muted),
              ),
            for (final e in credits)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 68,
                      child: label(
                        e.source == ScoreSource.leftover ||
                                e.source == ScoreSource.finish
                            ? '终局'
                            : '第 ${e.trick} 轮',
                        color:
                            e.source == ScoreSource.leftover ||
                                e.source == ScoreSource.finish
                            ? gold
                            : muted,
                        size: 13,
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: label(
                        e.team.label,
                        bold: true,
                        color: teamColor(e.team),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Builder(
                          builder: (_) {
                            final brief =
                                e.source == ScoreSource.leftover &&
                                    v.leftovers[e.player] != null
                                ? pointCardsBrief(v.leftovers[e.player]!)
                                : '';
                            if (brief.isEmpty) return label(e.player);
                            return Row(
                              children: [
                                Flexible(child: label(e.player)),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: label(
                                    '($brief)',
                                    size: 12,
                                    color: muted,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 74,
                      child: label(switch (e.source) {
                        ScoreSource.leftover => '余牌分',
                        ScoreSource.capture => '抓分',
                        ScoreSource.bomb => '喜钱',
                        ScoreSource.finish => '走牌奖励',
                        ScoreSource.pending => '桌面待收',
                      }, color: muted),
                    ),
                    SizedBox(
                      width: 58,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: label(
                          '+${e.points}',
                          color: teamColor(e.team),
                          size: 16,
                          bold: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
    width: 560,
  );
}
