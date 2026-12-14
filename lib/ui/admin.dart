import '../local/session.dart';
import '../players/computer.dart';
import 'kit.dart';

void admin(BuildContext context, LocalSession session) {
  if (!session.canEdit) return;
  sheet<void>(context, '管理员设置', _Admin(session), width: 620, fixed: true);
}

class _Admin extends StatefulWidget {
  const _Admin(this.s);
  final LocalSession s;
  @override
  State<_Admin> createState() => _AdminState();
}

class _AdminState extends State<_Admin> {
  late final s = widget.s;
  late final original = List.of(s.seats);
  late final choices = [for (final p in original) s.computers.levels[p]];
  late bool fast = s.computers.fast, allow = s.allowJoin;
  bool human(int i) =>
      original[i] != null && !s.computers.contains(original[i]);

  bool unchanged() {
    if (s.canEdit &&
        s.scene == Scene.room &&
        List.generate(4, (i) => s.seats[i] == original[i]).every((x) => x)) {
      return true;
    }
    Navigator.pop(context);
    toast(context, '座位已有变化，请重新打开管理员设置');
    return false;
  }

  Future<void> remove(String player) async {
    if (await confirm(context, '移出房间', '确认移除 $player？此操作会释放该座位。', '确认移除') &&
        mounted &&
        unchanged()) {
      s.remove(player);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ActionBody(
    action: Command('保存管理员设置', () {
      if (!unchanged()) return;
      s.manage(choices, fast: fast, allow: allow);
      Navigator.pop(context);
    }, tone: Tone.flame),
    children: [
      Row(
        children: [
          Expanded(
            child: label(
              'AI 玩家 · ${choices.whereType<Difficulty>().length} 席',
              size: 18,
              bold: true,
              color: gold,
            ),
          ),
          Command(
            '填满空位',
            () => setState(() {
              for (var i = 0; i < 4; i++) {
                if (!human(i)) choices[i] ??= Difficulty.normal;
              }
            }),
            height: 35,
            width: 102,
          ),
          const SizedBox(width: 8),
          Command(
            '清空 AI',
            () => setState(() => choices.fillRange(0, 4, null)),
            height: 35,
            width: 96,
            tone: Tone.glass,
          ),
        ],
      ),
      const SizedBox(height: 6),
      for (var i = 0; i < 4; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(
                width: 60,
                child: label('第 ${i + 1} 席', size: 14, color: muted),
              ),
              if (human(i)) ...[
                Expanded(
                  child: label(
                    '${original[i]} · ${original[i] == s.host
                        ? '房主'
                        : s.offline.contains(original[i])
                        ? '已离线'
                        : '真人'}',
                    size: 15,
                  ),
                ),
                if (original[i] != s.host)
                  Command(
                    '移除',
                    () => remove(original[i]!),
                    width: 78,
                    height: 32,
                    tone: Tone.glass,
                  ),
              ] else
                for (final d in <Difficulty?>[null, ...Difficulty.values])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Command(
                        d?.label ?? '空位',
                        () => setState(() => choices[i] = d),
                        height: 33,
                        size: 15,
                        fontFamily: 'QJDifficulty',
                        tone: choices[i] == d
                            ? (d == null ? Tone.teal : Tone.amber)
                            : Tone.glass,
                      ),
                    ),
                  ),
            ],
          ),
        ),
      const Divider(color: line, height: 5),
      Row(
        children: [
          Flexible(
            child: CheckboxListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              title: const Text('允许新玩家加入'),
              value: allow,
              onChanged: (x) => setState(() => allow = x!),
            ),
          ),
          Flexible(
            child: CheckboxListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              title: const Text('AI 快速出牌'),
              value: fast,
              onChanged: (x) => setState(() => fast = x!),
            ),
          ),
        ],
      ),
    ],
  );
}
