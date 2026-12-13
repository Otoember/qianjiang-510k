import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import '../deal_fixture.dart';
import 'table.dart';

void main() {
  for (var length = 1; length <= 8; length++) {
    final size = length;
    test('同点 $size 张，所有可实发点数组合双向比较', () {
      final ranks = size <= 2 ? '3456789TJQKA2xX' : '3456789TJQKA2';
      var checked = 0;
      for (var i = 0; i < ranks.length; i++) {
        for (var j = 0; j < ranks.length; j++) {
          final available = i >= 13 ? 2 : 8;
          if (i == j && size * 2 > available) continue;
          final t = LocalTable(
            random: ArrangedRandom([ranks[i] * size, ranks[j] * size, '', '']),
          )..open();
          t['A'].first(size);
          if (j > i) {
            t['B'].first(size);
            expect(t['C'].view.table.last.player, 'B');
          } else {
            t.reject(() => t['B'].first(size), Violation.tooWeak);
            expect(t['C'].view.table.single.player, 'A');
          }
          checked++;
        }
      }
      expect(checked, [225, 223, 169, 169, 156, 156, 156, 156][size - 1]);
    });
  }
}
