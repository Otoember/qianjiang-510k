import '../qianjiang_510k.dart';
import 'kit.dart';

const ranks = [
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '10',
  'J',
  'Q',
  'K',
  'A',
  '2',
  '黑 Joker',
  '红 Joker',
];
const suits = ['方块', '梅花', '红心', '黑桃'];

String pointCardsBrief(Iterable<PlayingCard> cards) {
  var fives = 0, tens = 0, kings = 0;
  for (final c in cards) {
    if (c.rank == Rank.five) fives++;
    if (c.rank == Rank.ten) tens++;
    if (c.rank == Rank.king) kings++;
  }
  return [
    if (fives > 0) '5×$fives',
    if (tens > 0) '10×$tens',
    if (kings > 0) 'K×$kings',
  ].join('·');
}

String cardName(PlayingCard c) => c.rank.isJoker
    ? ranks[c.rank.index]
    : '${suits[c.suit!.index]}${ranks[c.rank.index]}';

String playName(Play p) => switch (p.pattern) {
  Pattern.single => '单张',
  Pattern.pair => '对子',
  Pattern.triple => '坎',
  Pattern.pairRun => p.groups == 2 ? '两组连对' : '三组连对',
  Pattern.tripleRun => p.groups == 2 ? '两组连坎' : '三组连坎',
  Pattern.bomb => bombName(p.bomb!),
};
String bombName(Bomb bomb) => switch (bomb) {
  Bomb.four => '四炸',
  Bomb.five => '五炸',
  Bomb.six => '六炸',
  Bomb.seven => '七炸',
  Bomb.eight => '八炸',
  Bomb.mixed510k => '杂色510K',
  Bomb.diamonds510k => '方块510K',
  Bomb.clubs510k => '梅花510K',
  Bomb.hearts510k => '红心510K',
  Bomb.spades510k => '黑桃510K',
  Bomb.joker => '王炸',
  Bomb.fourJokers => '双王炸',
};

String pairName(Rank r) => switch (r) {
  Rank.smallJoker => '小王',
  Rank.bigJoker => '大王',
  _ => ranks[r.index],
};

String optionName(OptionalPlay p) => switch (p) {
  OptionalPlay.pair => '对子',
  OptionalPlay.triple => '坎',
  OptionalPlay.twoPairs => '两组连对',
  OptionalPlay.threePairs => '三组连对',
  OptionalPlay.twoTriples => '两组连坎',
  OptionalPlay.threeTriples => '三组连坎',
};

class Pip extends CustomPainter {
  const Pip(this.suit, this.color);
  final Suit? suit;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    canvas.scale(size.width / 100, size.height / 100);
    switch (suit) {
      case Suit.diamonds:
        canvas.drawPath(
          Path()
            ..moveTo(50, 0)
            ..lineTo(91, 50)
            ..lineTo(50, 100)
            ..lineTo(9, 50)
            ..close(),
          p,
        );
      case Suit.clubs:
        for (final o in const [
          Offset(50, 27),
          Offset(26, 58),
          Offset(74, 58),
        ]) {
          canvas.drawCircle(o, 25, p);
        }
        canvas.drawPath(_stem(), p);
      case Suit.hearts:
      case Suit.spades:
        if (suit == Suit.spades) {
          canvas.drawPath(_stem(), p);
          canvas.translate(0, 82);
          canvas.scale(1, -.85);
        }
        canvas.drawPath(
          Path()
            ..moveTo(50, 98)
            ..cubicTo(41, 80, 1, 58, 1, 31)
            ..cubicTo(1, 1, 32, -5, 50, 20)
            ..cubicTo(68, -5, 99, 1, 99, 31)
            ..cubicTo(99, 58, 59, 80, 50, 98),
          p,
        );
      case null:
        canvas.drawPath(
          Path()
            ..moveTo(13, 75)
            ..lineTo(3, 25)
            ..lineTo(31, 47)
            ..lineTo(50, 8)
            ..lineTo(69, 47)
            ..lineTo(97, 25)
            ..lineTo(87, 75)
            ..close(),
          p,
        );
        canvas.drawRect(const Rect.fromLTWH(15, 82, 70, 8), p);
    }
  }

  Path _stem() => Path()
    ..moveTo(50, 40)
    ..quadraticBezierTo(52, 90, 73, 98)
    ..lineTo(27, 98)
    ..quadraticBezierTo(48, 90, 50, 40);
  @override
  bool shouldRepaint(Pip old) => old.color != color || old.suit != suit;
}

class Face extends StatelessWidget {
  const Face(
    this.card, {
    super.key,
    this.selected = false,
    this.corner = 21,
    this.full = true,
    this.hero = false,
    this.compact = false,
  });
  final PlayingCard card;
  final bool selected, full, hero, compact;
  final double corner;
  @override
  Widget build(BuildContext context) {
    final warm =
        card.suit == Suit.hearts ||
        card.suit == Suit.diamonds ||
        card.rank == Rank.bigJoker;
    final color = warm ? const Color(0xffbc2624) : const Color(0xff122036);
    final index = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: corner,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (card.rank.isJoker)
              Text(
                'J\nO\nK\nE\nR',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: corner * .79,
                  height: .95,
                  fontWeight: FontWeight.w900,
                  color: color,
                ),
              )
            else ...[
              SizedBox(
                height: corner * 1.04,
                child: label(
                  ranks[card.rank.index],
                  size: corner * 1.12,
                  bold: true,
                  color: color,
                ),
              ),
              CustomPaint(
                size: Size.square(corner * .78),
                painter: Pip(card.suit, color),
              ),
            ],
          ],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: selected
              ? const [Color(0xffffec99), Color(0xffffbf4d)]
              : const [Color(0xfffffef9), Color(0xfff3e7ce)],
        ),
        border: Border.all(
          color: selected ? Colors.orange : const Color(0xffada790),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x65000b14),
            blurRadius: 4,
            offset: Offset(-1, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          if (compact && card.rank.isJoker)
            Positioned(
              left: 3,
              right: 3,
              top: 5,
              bottom: 6,
              child: Column(
                children: [
                  FittedBox(
                    child: Text(
                      'Joker',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Expanded(
                    child: Center(
                      child: SizedBox.square(
                        dimension: 23,
                        child: CustomPaint(painter: Pip(null, color)),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (!compact)
            Positioned(left: 1, top: 2, bottom: 2, width: corner, child: index)
          else
            Positioned(
              top: 6,
              left: 3,
              right: 3,
              child: Row(
                children: [
                  Expanded(
                    child: label(
                      ranks[card.rank.index],
                      size: 25,
                      bold: true,
                      color: color,
                    ),
                  ),
                  CustomPaint(
                    size: const Size.square(15),
                    painter: Pip(card.suit, color),
                  ),
                ],
              ),
            ),
          if (full)
            Positioned(
              right: 1,
              width: corner,
              bottom: 2,
              top: 2,
              child: RotatedBox(quarterTurns: 2, child: index),
            ),
          if (compact && !card.rank.isJoker)
            Positioned(
              bottom: 5,
              right: 12,
              child: CustomPaint(
                size: const Size.square(19),
                painter: Pip(card.suit, color.withValues(alpha: .25)),
              ),
            ),
          if (full)
            Center(
              child: FractionallySizedBox(
                widthFactor: hero ? .47 : .32,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: CustomPaint(painter: Pip(card.suit, color)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CardFan extends StatelessWidget {
  const CardFan({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 230,
    height: 135,
    child: Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        for (final (i, r) in [Rank.five, Rank.ten, Rank.king].indexed)
          Positioned(
            top: i == 1 ? 0 : 14,
            left: 76 + (i - 1) * 50.0,
            child: Transform.rotate(
              angle: (i - 1) * .32,
              child: SizedBox(
                width: 80,
                height: 114,
                child: Face(
                  Deck.cards.firstWhere(
                    (c) =>
                        c.rank == r &&
                        c.suit == [Suit.spades, Suit.hearts, Suit.spades][i],
                  ),
                  corner: 23,
                  hero: true,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Spread extends StatelessWidget {
  const Spread(
    this.cards, {
    super.key,
    this.selected = const {},
    this.toggle,
    this.height = 82,
    this.maxStep = 49,
  });
  final List<PlayingCard> cards;
  final Set<int> selected;
  final ValueChanged<int>? toggle;
  final double height, maxStep;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (cards.isEmpty) return const SizedBox.shrink();
      final lift = toggle == null ? 0.0 : 12.0;
      final w = height * .71;
      final step = cards.length == 1
          ? w
          : ((box.maxWidth - w) / (cards.length - 1)).clamp(
              0.0,
              maxStep < w ? maxStep : w,
            );
      final compact = height < 68 && toggle != null;
      final corner = compact
          ? 25.0
          : (step - 2).clamp(12.0, (height * .27).clamp(12.0, 23.0));
      return Center(
        child: SizedBox(
          width: w + (cards.length - 1) * step,
          height: height + lift,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, c) in cards.indexed)
                AnimatedPositioned(
                  key: ValueKey('card-${c.id}'),
                  duration: const Duration(milliseconds: 105),
                  curve: Curves.easeOut,
                  left: i * step,
                  top: selected.contains(c.id) ? 0 : lift,
                  width: w,
                  height: height,
                  child: Semantics(
                    label: cardName(c),
                    selected: selected.contains(c.id),
                    button: toggle != null,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: toggle == null ? null : () => toggle!(c.id),
                      child: Face(
                        c,
                        selected: selected.contains(c.id),
                        corner: corner,
                        compact: compact,
                        full:
                            !compact &&
                            (i == cards.length - 1 || step > w * .75),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
