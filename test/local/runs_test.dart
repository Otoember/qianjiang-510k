import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import '../deal_fixture.dart';
import 'table.dart';

typedef Run = ({int start, int width, int groups, String faces});

void main() {
  const ranks = '3456789TJQKA';
  final runs = <Run>[
    for (final width in [2, 3])
      for (final groups in [2, 3])
        for (var start = 0; start + groups <= ranks.length; start++)
          (
            start: start,
            width: width,
            groups: groups,
            faces: ranks
                .substring(start, start + groups)
                .split('')
                .map((r) => r * width)
                .join(),
          ),
  ];
  for (final lead in runs) {
    test('首出 ${lead.faces}，逐一尝试42种连对与连坎', () {
      for (final reply in runs) {
        final t = LocalTable(
          random: ArrangedRandom([lead.faces, reply.faces, '', '']),
        )..open();
        final p = t['A'].first(lead.faces.length);
        expect(
          p.play.pattern,
          lead.width == 2 ? Pattern.pairRun : Pattern.tripleRun,
        );
        expect(p.play.groups, lead.groups);
        final same = lead.groups == reply.groups && lead.width == reply.width;
        final allowed =
            same &&
            (lead.faces.length == 4
                ? reply.start == lead.start + 1
                : reply.start > lead.start);
        if (allowed) {
          t['B'].first(reply.faces.length);
          expect(t['D'].view.table.last.player, 'B', reason: reply.faces);
        } else {
          t.reject(() => t['B'].first(reply.faces.length), Violation.tooWeak);
        }
      }
    });
  }
  test('禁止牌型从发牌后直接提交，拒绝后仍可正常领出', () {
    for (final bad in [
      '',
      '34567',
      'TJQKA',
      '3334',
      '33344',
      'xxX',
      'xXX',
      '3355',
      '3355JJ',
      '2233',
      'AA22',
      '22xx',
      'AAxx',
      'KKAA22',
      'AA22xx',
      '33445566',
      '333555',
      '2223333',
      '33344455',
      '333444555666',
      'AAA222',
      '222333',
      'KKKAAA222',
      '333444666',
      'T5x',
      '55K',
      'xX3',
      '33xX',
      '5555TTTT',
    ]) {
      final t = LocalTable(random: ArrangedRandom([bad, '', '', '']))..open();
      t.reject(() => t['A'].first(bad.length), Violation.invalidPlay);
      t['A'].first(1);
      expect(t.current.id, 'B', reason: bad);
    }
  });
}
