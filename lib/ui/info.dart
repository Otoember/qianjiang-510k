import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';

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

void rulesDialog(BuildContext c) {
  const sections = [
    ('开局与组队', '四人玩两副牌，每人 27 张。坐对面的是队友，每局随机选一人先出。'),
    (
      '出牌顺序',
      '从小到大为 3 到 A、2、黑 Joker（小王）、红 Joker（大王）。单张、对子、坎都要同型且更大。两组连对只能升一级，三组连对、两组或三组连坎可以跳级。连牌不含 2 和王。',
    ),
    (
      '炸弹 · 从小到大',
      '杂色 510K ＜ 四炸 ＜ 王炸 ＜ 方块 510K ＜ 梅花 510K ＜ 红心 510K ＜ 五炸 ＜ 黑桃 510K ＜ 六炸 ＜ 七炸 ＜ 八炸 ＜ 双王炸。普通炸弹同张数比点数。允许拆炸。',
    ),
    (
      '拿分与接风',
      '5 计 5 分，10 和 K 各计 10 分。其余玩家都过后由最后出牌者收分再领出。过后可重新跟牌。有人出完立即收分，队友接风，不可再压。',
    ),
    (
      '胜负',
      '喜钱出牌即得，被压仍保留。同队两人走完即结束，余牌作废。12 走加 50，13 走加 20，23 走不加分。按抓分、喜钱与奖励总和定胜负。',
    ),
  ];
  sheet<void>(
    c,
    '潜江玩法',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, body) in sections) ...[
          label(name, color: gold, bold: true, size: 16),
          const SizedBox(height: 5),
          Text(body, style: type(14).copyWith(height: 1.55)),
          const SizedBox(height: 13),
        ],
      ],
    ),
    width: 540,
  );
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
  final lines = s.ledger;
  sheet<void>(
    c,
    '积分明细 · 第 ${s.view.game} 局',
    Column(
      children: [
        if (lines.isEmpty) const Text('本局还没有积分记录'),
        for (final e in lines.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 70,
                  child: label('第 ${e.trick} 轮', color: muted),
                ),
                Expanded(child: label('${e.team.label} · ${e.player}')),
                SizedBox(
                  width: 80,
                  child: label(switch (e.source) {
                    ScoreSource.pending => '桌面待抓',
                    ScoreSource.capture => '抓分',
                    ScoreSource.bomb => '喜钱',
                    ScoreSource.finish => '走牌奖励',
                  }),
                ),
                SizedBox(
                  width: 70,
                  child: label(
                    '+${e.points}',
                    color: e.source == ScoreSource.pending ? muted : gold,
                    bold: true,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
