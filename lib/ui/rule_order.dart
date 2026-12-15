import 'kit.dart';

class RuleSwitch extends StatelessWidget {
  const RuleSwitch(this.title, this.on, this.toggle, {super.key});
  final String title;
  final bool on;
  final VoidCallback? toggle;
  @override
  Widget build(BuildContext context) => Semantics(
    label: title,
    toggled: on,
    enabled: toggle != null,
    child: Tooltip(
      message: '$title · ${on ? '已启用' : '已禁用'}',
      child: InkWell(
        key: ValueKey('toggle-$title'),
        onTap: toggle,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 48,
          height: 36,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 42,
              height: 23,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: on ? mint : const Color(0xff516368),
                borderRadius: BorderRadius.circular(14),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 150),
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? deep : paper,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The order includes disabled items so enabling one restores its position.
class RuleOrder<T> extends StatelessWidget {
  const RuleOrder({
    super.key,
    required this.items,
    required this.name,
    this.disabled,
    required this.changed,
  });
  final List<T> items;
  final String Function(T) name;
  final Set<T>? disabled;
  final VoidCallback? changed;

  Widget tile(int i) {
    final item = items[i], title = name(item);
    final off = disabled?.contains(item) ?? false;
    Widget move(int step) {
      final j = i + step;
      final enabled = j >= 0 && j < items.length;
      return IconButton(
        tooltip: '$title${step < 0 ? '调小' : '调大'}',
        icon: Icon(
          step < 0
              ? Icons.keyboard_arrow_up_rounded
              : Icons.keyboard_arrow_down_rounded,
          size: 24,
        ),
        constraints: const BoxConstraints.tightFor(width: 34, height: 35),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        color: mint,
        onPressed: !enabled
            ? null
            : () {
                items[i] = items[j];
                items[j] = item;
                changed!();
              },
      );
    }

    return Container(
      height: 43,
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: off ? deep : const Color(0xff103f3e),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: off ? const Color(0x55ee9078) : const Color(0x445f9e92),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: label(
              '${i + 1}'.padLeft(2, '0'),
              size: 13,
              bold: true,
              color: off ? muted : gold,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: label(
                title,
                bold: true,
                size: 15,
                color: off ? muted : paper,
              ),
            ),
          ),
          if (off) label('禁用', size: 12, color: const Color(0xffffac96)),
          if (changed != null) ...[move(-1), move(1)],
          if (disabled != null)
            RuleSwitch(
              title,
              !off,
              changed == null
                  ? null
                  : () {
                      if (!disabled!.remove(item)) disabled!.add(item);
                      changed!();
                    },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = items
        .where((v) => !(disabled?.contains(v) ?? false))
        .map(name);
    return LayoutBuilder(
      builder: (c, box) {
        final cols = disabled == null
            ? (box.maxWidth < 580 ? 1 : 3)
            : (box.maxWidth < 610 ? 1 : 2);
        final rows = (items.length / cols).ceil();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                label('从小到大', size: 15, bold: true, color: gold),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: label(
                      changed == null
                          ? '按编号查看强弱'
                          : '↑ 调小　↓ 调大${disabled == null ? '' : '　·　关闭开关即可禁用'}',
                      color: muted,
                      size: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var col = 0; col < cols; col++) ...[
                  if (col > 0) const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: [
                        for (
                          var i = col * rows;
                          i < (col + 1) * rows && i < items.length;
                          i++
                        )
                          tile(i),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              active.isEmpty ? '本场不使用炸弹' : active.join('  ＜  '),
              style: type(13, color: mint).copyWith(height: 1.45),
            ),
          ],
        );
      },
    );
  }
}
