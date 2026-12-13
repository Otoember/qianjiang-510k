import '../local/session.dart';
import 'cards.dart';
import 'info.dart';
import 'kit.dart';
import 'lan.dart';

class Hall extends StatelessWidget {
  const Hall(this.s, {super.key});
  final LocalSession s;
  @override
  Widget build(BuildContext c) {
    return Stack(
      children: [
        Positioned(
          top: 7,
          left: 4,
          child: GestureDetector(
            onTap: () => preferences(c, s),
            child: Container(
              padding: const EdgeInsets.fromLTRB(4, 3, 16, 3),
              decoration: panel(radius: 40, color: const Color(0xc6092b2c)),
              child: Row(
                children: [
                  Portrait(s.avatar ?? '0', d: 41),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      label(s.nick, bold: true, size: 14),
                      label('编辑资料', color: mint, size: 11),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 7,
          right: 5,
          child: Row(
            children: [
              for (final (icon, name, tap)
                  in <(IconData, String, VoidCallback)>[
                    (Icons.menu_book_rounded, '规则', () => rulesDialog(c)),
                    (Icons.history_rounded, '战绩', () => historyDialog(c, s)),
                    (Icons.settings_outlined, '设置', () => preferences(c, s)),
                  ])
                Padding(
                  padding: const EdgeInsets.only(left: 13),
                  child: GestureDetector(
                    onTap: tap,
                    child: Column(
                      children: [
                        RoundKey(icon, name, tap),
                        const SizedBox(height: 4),
                        Text(
                          name,
                          style: type(13, bold: true).copyWith(
                            shadows: const [
                              Shadow(blurRadius: 4, color: Colors.black),
                              Shadow(blurRadius: 2, color: Colors.black),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Align(
          alignment: const Alignment(-.75, .30),
          child: SizedBox(
            width: 400,
            height: 249,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Positioned(top: 8, child: CardFan()),
                Positioned(
                  top: 92,
                  child: Stack(
                    children: [
                      Text(
                        '潜江510K',
                        style:
                            type(
                              85,
                              brush: true,
                              color: const Color(0xff633017),
                            ).copyWith(
                              shadows: const [
                                Shadow(
                                  blurRadius: 14,
                                  offset: Offset(0, 6),
                                  color: Colors.black,
                                ),
                                Shadow(
                                  blurRadius: 3,
                                  offset: Offset(0, 4),
                                  color: Color(0xff78351a),
                                ),
                              ],
                            ),
                      ),
                      Text(
                        '潜江510K',
                        style: TextStyle(
                          fontFamily: 'MaShan',
                          height: 1.2,
                          fontSize: 85,
                          foreground: Paint()
                            ..style = PaintingStyle.stroke
                            ..strokeWidth = 2
                            ..color = const Color(0xff703618),
                        ),
                      ),
                      ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (b) => const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xfffffff0),
                            Color(0xffffde8c),
                            Color(0xffec9525),
                          ],
                        ).createShader(b),
                        child: Text('潜江510K', style: type(85, brush: true)),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 210,
                  child: Row(
                    children: [
                      const _RuleLine(),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        decoration: panel(
                          color: const Color(0xad062629),
                          radius: 20,
                        ),
                        child: label(
                          '约上好友，来一局！',
                          color: gold,
                          size: 14,
                          space: 1,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const _RuleLine(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: const Alignment(.86, .26),
          child: SizedBox(
            width: 223,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.code == null) ...[
                  Command(
                    '创建房间',
                    () => roomDialog(c, s, host: true),
                    icon: Icons.add_circle_outline_rounded,
                    tone: Tone.flame,
                    height: 62,
                    size: 24,
                    width: 223,
                  ),
                  const SizedBox(height: 14),
                  Command(
                    '加入房间',
                    () => roomDialog(c, s, host: false),
                    icon: Icons.login_rounded,
                    tone: Tone.amber,
                    height: 62,
                    size: 24,
                    width: 223,
                  ),
                  const SizedBox(height: 14),
                  Command(
                    '单人练习',
                    () => s.create(practice: true),
                    icon: Icons.smart_toy_outlined,
                    tone: Tone.teal,
                    height: 54,
                    size: 20,
                    width: 223,
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 14,
                    ),
                    decoration: panel(),
                    child: label(
                      s.solo
                          ? '单人练习'
                          : '共用设备 · ${s.seats.whereType<String>().length} 人已入座',
                      size: 16,
                      color: gold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Command(
                    '返回房间',
                    s.create,
                    icon: Icons.login_rounded,
                    tone: Tone.flame,
                    width: 223,
                    height: 58,
                    size: 22,
                  ),
                  if (!s.locked && s.allowJoin && s.seats.contains(null)) ...[
                    const SizedBox(height: 14),
                    Command(
                      '添加玩家',
                      () => sit(c, s, s.seats.indexOf(null)),
                      icon: Icons.person_add_alt_1_rounded,
                      width: 223,
                      height: 50,
                      size: 19,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Command(
                    s.isHost ? '退出房间' : '切换至房主',
                    s.isHost
                        ? () => leaveLocal(c, s)
                        : () => s.switchTo(s.host),
                    icon: s.isHost ? Icons.logout : Icons.swap_horiz,
                    tone: Tone.glass,
                    width: 223,
                    height: 46,
                    size: 18,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(height: 1, width: 48, color: gold),
      Transform.rotate(
        angle: .785,
        child: Container(height: 5, width: 5, color: gold),
      ),
    ],
  );
}
