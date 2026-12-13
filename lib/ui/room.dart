import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'console.dart';
import 'admin.dart';
import 'kit.dart';
import 'info.dart';
import 'lan.dart';

class Room extends StatelessWidget {
  const Room(this.s, {super.key});
  final LocalSession s;
  void choose(BuildContext c, int i) {
    final id = s.seats[i];
    if (s.computers.contains(id)) {
      if (s.canEdit) admin(c, s);
      return;
    }
    if (s.online) {
      if (id == null) {
        s.swap(i);
      } else if (s.offline.contains(id) && s.isHost && !s.locked) {
        confirm(c, '清理座位', '移除已离线的 $id？', '移除').then((yes) {
          if (yes) s.clearSeat(id);
        });
      } else if (s.canSwap && id != s.actor && !s.offline.contains(id)) {
        s.swap(i);
      }
      return;
    }
    if (id == null) {
      sit(c, s, i);
      return;
    }
    s.switchTo(id);
  }

  Widget seat(BuildContext c, int i) {
    final id = s.seats[i],
        chosen = id == s.actor,
        team = i.isEven ? mint : gold;
    final random = s.rules.teamMode == TeamMode.random && !s.locked;
    final tag = random
        ? '待分队'
        : i.isEven
        ? '甲队'
        : '乙队';
    final ready = s.ready.contains(id);
    return Semantics(
      button: true,
      child: GestureDetector(
        key: ValueKey('seat$i'),
        onTap: () => choose(c, i),
        child: Container(
          width: 164,
          height: 78,
          alignment: Alignment.center,
          decoration: panel(
            color: chosen ? const Color(0xff1c6356) : const Color(0xe0062b2f),
            border: chosen ? gold : line,
            radius: 16,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: id == null
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.add_circle_outline,
                      color: muted,
                      size: 24,
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          label(
                            !s.allowJoin
                                ? '暂停加入'
                                : s.online
                                ? (random ? '等待加入' : '空位 · 换座')
                                : '点击入座',
                            size: 16,
                          ),
                          label('第 ${i + 1} 席 · $tag', size: 12, color: muted),
                        ],
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Portrait(
                      s.face(id),
                      d: 42,
                      tint: random ? paper : team,
                      ai: s.computers.contains(id),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label(
                            s.computers.contains(id)
                                ? id.replaceFirst('AI·', '')
                                : id,
                            size: 16,
                            bold: true,
                          ),
                          const SizedBox(height: 3),
                          label(
                            '$tag${s.host == id ? ' · 房主' : ''}',
                            color: random ? paper : team,
                            size: 12,
                          ),
                          label(
                            s.computers.contains(id)
                                ? '${s.computers.levels[id]!.label} · 已准备'
                                : s.offline.contains(id)
                                ? '已离线'
                                : ready
                                ? '已准备'
                                : '未准备',
                            size: 12,
                            color: ready ? mint : muted,
                          ),
                        ],
                      ),
                    ),
                    if (chosen)
                      const Icon(Icons.check_circle, size: 16, color: gold)
                    else if (s.online &&
                        s.canSwap &&
                        !s.offline.contains(id) &&
                        !s.computers.contains(id))
                      const Icon(Icons.swap_horiz, size: 18, color: gold),
                  ],
                ),
        ),
      ),
    );
  }

  void swap(BuildContext c) {
    sheet<void>(
      c,
      '${s.actor} · 选择新座位',
      Column(
        children: [
          for (final (i, id) in s.seats.indexed)
            if (id != s.actor)
              ListTile(
                title: Text('第 ${i + 1} 席 · ${id ?? '空位'}'),
                subtitle: Text(
                  s.offline.contains(id) ? '已离线' : s.swapPreview(i),
                ),
                trailing: Text(
                  id == null || s.computers.contains(id) ? '换座' : '申请换座',
                  style: type(14, color: gold),
                ),
                enabled: !s.offline.contains(id),
                onTap: s.offline.contains(id)
                    ? null
                    : () {
                        if (s.seats[i] == id) s.swap(i);
                        Navigator.pop(c);
                      },
              ),
          label('换座后所有人需重新准备', color: gold),
        ],
      ),
      width: 360,
    );
  }

  Widget swapPanel() {
    final r = s.swapRequest!;
    final incoming = r.to == s.actor;
    final other = incoming ? r.from : r.to;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label(
          s.online ? '换座申请' : '请交给 ${s.actor} 确认',
          color: gold,
          size: 18,
          bold: true,
        ),
        const SizedBox(height: 10),
        Center(child: Portrait(s.face(other), d: 44)),
        const SizedBox(height: 7),
        label(incoming ? '$other 想和你换座' : '等待 $other 同意', bold: true, size: 16),
        const SizedBox(height: 6),
        label(s.swapPreview(s.seats.indexOf(other)), color: mint, size: 15),
        const SizedBox(height: 6),
        label('换座后，大家需重新准备', color: muted, size: 13),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Command(
                incoming ? '拒绝' : '撤回申请',
                () => s.replySeat(r.id, false),
                tone: Tone.glass,
              ),
            ),
            if (incoming) ...[
              const SizedBox(width: 8),
              Expanded(
                child: Command(
                  '同意换座',
                  () => s.replySeat(r.id, true),
                  tone: Tone.amber,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Future<void> leave(BuildContext c) async {
    final isHost = s.actor == s.host;
    if (await confirm(
      c,
      isHost ? '解散房间' : '离开座位',
      isHost ? '本机四个座位将清空，已完成的战绩会保留。' : '确认让 ${s.actor} 离开房间？',
      isHost ? '确认解散' : '确认离座',
    )) {
      if (isHost) {
        s.lobby(dissolve: true);
      } else {
        s.remove(s.actor);
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final chosen = s.ready.contains(s.actor);
    final random = s.rules.teamMode == TeamMode.random;
    return Column(
      children: [
        Band(
          s.p2p
              ? '远程好友房'
              : s.online
              ? '房间 ${s.code}'
              : s.solo
              ? '单人练习'
              : '共用设备',
          sub: s.p2p
              ? '远程 · ${s.status}'
              : s.online
              ? 'Wi-Fi · ${s.address}:${s.port}'
              : s.locked
              ? '第 ${s.gameNumber + 1} 局准备中'
              : s.solo
              ? ''
              : '在这台设备轮流玩',
          back: () => s.online ? leaveNetwork(c, s) : s.lobby(),
          trailing: [
            if (s.canEdit) ...[
              Command(
                '管理员',
                () => admin(c, s),
                icon: Icons.manage_accounts_rounded,
                tone: Tone.glass,
                width: 103,
                height: 37,
              ),
              const SizedBox(width: 7),
            ],
            if (!s.locked && s.online && s.isHost)
              Command(
                '邀请',
                () => invite(c, s),
                icon: Icons.qr_code_2,
                tone: Tone.amber,
                width: 95,
                height: 37,
              ),
            if (!s.locked && !s.online && s.allowJoin && s.seats.contains(null))
              Command(
                '添加玩家',
                () => sit(c, s, s.seats.indexOf(null)),
                icon: Icons.person_add_alt_1_rounded,
                width: 114,
                height: 37,
                tone: Tone.amber,
              ),
            const SizedBox(width: 9),
            Command(
              '玩法设置',
              () => console(c, s),
              icon: s.canEdit ? Icons.tune : Icons.lock_outline,
              width: 112,
              height: 37,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(26, 32, 26, 32),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(160),
                            gradient: const RadialGradient(
                              colors: [Color(0xff237c67), Color(0xff0c4842)],
                            ),
                            border: Border.all(
                              color: const Color(0xffb88e53),
                              width: 3,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0xff472c20),
                                spreadRadius: 6,
                              ),
                              BoxShadow(
                                color: Colors.black54,
                                blurRadius: 20,
                                spreadRadius: 6,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const CustomPaint(
                      size: Size.square(135),
                      painter: Medallion(),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        label(
                          '${s.ready.length} / 4',
                          size: 26,
                          color: gold,
                          bold: true,
                        ),
                        label('已准备', color: paper),
                      ],
                    ),
                    for (final (i, a) in [
                      Alignment.bottomCenter,
                      Alignment.centerLeft,
                      Alignment.topCenter,
                      Alignment.centerRight,
                    ].indexed)
                      Align(alignment: a, child: seat(c, i)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Container(
                width: 228,
                decoration: panel(
                  color: const Color(0xf3082a2f),
                  border: const Color(0x99e5bb76),
                ),
                padding: const EdgeInsets.all(14),
                child: s.swapRequest?.involves(s.actor) == true
                    ? swapPanel()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          label(
                            '当前玩家 · ${s.actor}',
                            size: 18,
                            color: gold,
                            bold: true,
                          ),
                          const SizedBox(height: 8),
                          label(
                            s.solo
                                ? '单人练习 · 三名 AI 已准备'
                                : s.online
                                ? (s.offline.isNotEmpty
                                      ? '离线：${s.offline.join('、')}'
                                      : s.isHost
                                      ? !s.allowJoin
                                            ? '已暂停加入 · 在管理员中开启'
                                            : s.seats.contains(null)
                                            ? s.p2p
                                                  ? '复制邀请码，发给好友'
                                                  : '好友可扫码或粘贴链接加入'
                                            : '座位已满'
                                      : '已连接 · 等待房主开局')
                                : s.canEdit
                                ? '点「管理员」可添加 AI 对手'
                                : '点击座位切换玩家，分别准备',
                            size: 13,
                            color: muted,
                          ),
                          const Divider(height: 22, color: line),
                          label(
                            '${s.direction} · ${s.mode} · 每人 ${s.rules.turnSeconds} 秒',
                            bold: true,
                            size: 15,
                          ),
                          const SizedBox(height: 6),
                          label(
                            random
                                ? '开局随机分队'
                                : s.swapNote.isNotEmpty
                                ? s.swapNote
                                : s.swapRequest != null
                                ? '其他玩家正在申请换座'
                                : s.canSwap && s.online
                                ? '点玩家申请换座 · 对面是队友'
                                : '坐对面的是队友',
                            color: s.swapNote.isEmpty ? muted : gold,
                          ),
                          const Spacer(),
                          if (!s.locked ||
                              (s.online && !(s.manual && s.isHost))) ...[
                            Row(
                              children: [
                                if (s.canSwap) ...[
                                  Expanded(
                                    child: Command(
                                      '换座',
                                      () => swap(c),
                                      icon: Icons.swap_horiz_rounded,
                                      height: 38,
                                      tone: Tone.amber,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  child: Command(
                                    s.isHost
                                        ? '解散'
                                        : s.online
                                        ? '退出'
                                        : '离座',
                                    () => s.online
                                        ? leaveNetwork(c, s)
                                        : leave(c),
                                    icon: s.isHost
                                        ? Icons.cancel_outlined
                                        : Icons.logout_rounded,
                                    height: 38,
                                    tone: Tone.caution,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (s.locked && s.manual && (!s.online || s.isHost))
                            TextButton(
                              onPressed: s.actor == s.host
                                  ? () => s.endMatch()
                                  : null,
                              child: const Text('结束比赛'),
                            ),
                          Command(
                            chosen ? '取消准备' : '我准备好了',
                            s.toggleReady,
                            tone: chosen ? Tone.glass : Tone.teal,
                          ),
                          const SizedBox(height: 11),
                          Command(
                            s.online && !s.isHost
                                ? '等待房主开局'
                                : s.ready.length == 4 && s.actor != s.host
                                ? '请切换至房主'
                                : '开始游戏',
                            s.canStart ? s.start : null,
                            tone: Tone.flame,
                            icon: Icons.play_arrow_rounded,
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
      ],
    );
  }
}
