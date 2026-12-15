import 'dart:convert';

import '../audio/game_audio.dart';

import 'dart:typed_data';

import '../players/avatar.dart';

import 'package:material_ui/material_ui.dart';
export 'package:material_ui/material_ui.dart';

const ink = Color(0xff082b2d),
    deep = Color(0xff051e23),
    jade = Color(0xff12675e),
    gold = Color(0xffffd48a),
    line = Color(0x887fb7a5),
    paper = Color(0xfffff1cf),
    mint = Color(0xff8aebcd),
    red = Color(0xffaf3724),
    muted = Color(0xffb2cdc1);

TextStyle type(
  double n, {
  Color color = paper,
  bool brush = false,
  bool bold = false,
  double space = 0,
}) => TextStyle(
  fontSize: n,
  fontFamily: brush ? 'MaShan' : null,
  fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
  height: 1.2,
  letterSpacing: space,
  color: color,
);

Widget label(
  String s, {
  double size = 14,
  Color color = paper,
  bool bold = false,
  bool brush = false,
  double space = 0,
  String? fontFamily,
}) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Text(
    s,
    maxLines: 1,
    style: type(
      size,
      color: color,
      bold: bold,
      brush: brush,
      space: space,
    ).copyWith(fontFamily: fontFamily),
  ),
);

BoxDecoration panel({
  Color color = ink,
  double radius = 14,
  Color border = line,
}) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  color: color,
  border: Border.all(color: border),
  boxShadow: const [
    BoxShadow(color: Color(0x3500080e), offset: Offset(0, 3), blurRadius: 8),
  ],
);

enum Tone { flame, teal, glass, amber, caution }

class Command extends StatelessWidget {
  const Command(
    this.text,
    this.onTap, {
    super.key,
    this.icon,
    this.tone = Tone.teal,
    this.width,
    this.height = 42,
    this.size = 16,
    this.brush = false,
    this.fontFamily,
  });
  final String? fontFamily;
  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final Tone tone;
  final double? width;
  final double height, size;
  final bool brush;
  @override
  Widget build(BuildContext context) {
    final colors = switch (tone) {
      Tone.flame => const [Color(0xffe46938), Color(0xffa22118)],
      Tone.amber => const [Color(0xffffdf97), Color(0xffe6a94f)],
      Tone.teal => const [Color(0xff218778), Color(0xff0a514b)],
      Tone.glass => const [Color(0xe0164142), Color(0xf00a2b30)],
      Tone.caution => const [Color(0xff56312e), Color(0xff381f24)],
    };
    final edge = switch (tone) {
      Tone.glass => line,
      Tone.teal => const Color(0xff90d5bc),
      Tone.caution => const Color(0xffffa28d),
      _ => gold,
    };
    final fg = tone == Tone.amber
        ? deep
        : tone == Tone.caution
        ? const Color(0xffffc1ab)
        : paper;
    final radius = BorderRadius.circular(height * .28);
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null ? 0.46 : 1,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
            border: Border.all(color: edge, width: 1.1),
            boxShadow: [
              BoxShadow(color: colors.last, offset: const Offset(0, 2)),
              const BoxShadow(
                color: Color(0x40000a10),
                blurRadius: 8,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap == null
                  ? null
                  : () {
                      GameAudio.current?.effect(Cue.tap);
                      onTap!();
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: size * 1.18, color: fg),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        text,
                        style: type(
                          size,
                          color: fg,
                          bold: !brush,
                          brush: brush,
                          space: brush ? 2 : 0,
                        ).copyWith(fontFamily: fontFamily),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoundKey extends StatelessWidget {
  const RoundKey(
    this.icon,
    this.title,
    this.tap, {
    super.key,
    this.diameter = 40,
  });
  final IconData icon;
  final String title;
  final VoidCallback tap;
  final double diameter;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: title,
    child: Semantics(
      label: title,
      button: true,
      child: Container(
        height: diameter,
        width: diameter,
        decoration: panel(
          radius: 30,
          border: const Color(0xb4f7cc81),
          color: const Color(0xde092e31),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: tap,
            child: Icon(icon, color: gold, size: diameter * .54),
          ),
        ),
      ),
    ),
  );
}

class Portrait extends StatelessWidget {
  const Portrait(
    this.face, {
    super.key,
    this.d = 43,
    this.tint = gold,
    this.ai = false,
  });
  final String face;
  final double d;
  final Color tint;
  final bool ai;
  static final _photos = <String, Uint8List>{};
  Widget _image() {
    if (!face.startsWith(Avatar.prefix)) {
      return Image.asset('assets/avatars/$face.png', fit: BoxFit.cover);
    }
    if (_photos.length >= 12 && !_photos.containsKey(face)) {
      _photos.remove(_photos.keys.first);
    }
    final bytes = _photos.putIfAbsent(
      face,
      () => base64Decode(face.substring(Avatar.prefix.length)),
    );
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Image.asset('assets/avatars/0.png'),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.center,
    children: [
      Container(
        width: d,
        height: d,
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: deep,
          border: Border.all(
            color: ai ? const Color(0xffffbd6f) : tint,
            width: 1.6,
          ),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
        ),
        child: ClipOval(child: _image()),
      ),
      if (ai)
        Positioned(
          bottom: -3,
          right: -4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xffffb657),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: deep, width: 1.4),
            ),
            child: const Text(
              'AI',
              style: TextStyle(
                color: Color(0xff40210d),
                fontSize: 11,
                fontWeight: FontWeight.w900,
                height: 1.1,
              ),
            ),
          ),
        ),
    ],
  );
}

class Band extends StatelessWidget {
  const Band(
    this.heading, {
    super.key,
    required this.back,
    this.trailing = const [],
    this.sub = '',
  });
  final String heading, sub;
  final VoidCallback back;
  final List<Widget> trailing;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: Row(
      children: [
        Tooltip(
          message: '返回',
          child: Command(
            '回大厅',
            back,
            icon: Icons.arrow_back_rounded,
            width: 94,
            height: 37,
            tone: Tone.glass,
          ),
        ),
        const SizedBox(width: 12),
        label(heading, size: 25, bold: true, color: gold),
        const SizedBox(width: 12),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: label(sub, size: 13, color: muted),
          ),
        ),
        ...trailing,
      ],
    ),
  );
}

/// Give the focused field the full height when the landscape keyboard opens.
class ActionBody extends StatelessWidget {
  const ActionBody({
    super.key,
    required this.children,
    required this.action,
    this.pinAction = false,
  });
  final bool pinAction;
  final List<Widget> children;
  final Widget action;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final editing =
          box.maxHeight < 155 && View.of(context).viewInsets.bottom > 0;
      if (editing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted || !FocusScope.of(context).hasFocus) return;
          final field = FocusManager.instance.primaryFocus?.context;
          if (field != null && field.mounted) {
            Scrollable.ensureVisible(field, alignment: .5);
          }
        });
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            fit: pinAction ? FlexFit.tight : FlexFit.loose,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
                if (editing)
                  IconButton(
                    tooltip: '收起键盘',
                    onPressed: () => FocusScope.of(context).unfocus(),
                    icon: const Icon(Icons.keyboard_hide_rounded, color: gold),
                  ),
              ],
            ),
          ),
          if (!editing) ...[const SizedBox(height: 9), action],
        ],
      );
    },
  );
}

Future<T?> sheet<T>(
  BuildContext context,
  String title,
  Widget body, {
  double width = 460,
  bool fixed = false,
}) => showDialog<T>(
  context: context,
  barrierColor: const Color(0xb0001015),
  builder: (ctx) => Dialog(
    insetAnimationDuration: Duration.zero,
    insetPadding: EdgeInsets.symmetric(
      horizontal: 16,
      vertical: MediaQuery.viewInsetsOf(ctx).bottom > 0 ? 0 : 8,
    ),
    backgroundColor: Colors.transparent,
    child: Container(
      width: width,
      padding: MediaQuery.viewInsetsOf(ctx).bottom > 0
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 2)
          : const EdgeInsets.fromLTRB(17, 5, 17, 12),
      decoration: panel(
        color: const Color(0xff0a3234),
        border: const Color(0xb6f1c982),
        radius: 20,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final tiny = box.maxHeight < 155;
          final content = Material(
            type: MaterialType.transparency,
            child: body,
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!tiny) ...[
                SizedBox(
                  height: 38,
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: label(
                            title,
                            size: 22,
                            bold: true,
                            color: gold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.maybePop(ctx),
                        icon: const Icon(Icons.close_rounded, color: muted),
                        tooltip: '关闭',
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
                const Divider(color: line, height: 6),
                const SizedBox(height: 6),
              ],
              Flexible(
                child: fixed ? content : SingleChildScrollView(child: content),
              ),
            ],
          );
        },
      ),
    ),
  ),
);

Future<bool> confirm(
  BuildContext c,
  String title,
  String message,
  String action,
) async =>
    await sheet<bool>(
      c,
      title,
      Column(
        children: [
          Text(message, style: type(15)),
          const SizedBox(height: 20),
          Command(
            action,
            () => Navigator.pop(c, true),
            tone: Tone.flame,
            width: 180,
          ),
        ],
      ),
      width: 380,
    ) ??
    false;

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        backgroundColor: deep,
        content: Text(
          text,
          textAlign: TextAlign.center,
          style: type(15, color: gold),
        ),
      ),
    );
}

class Medallion extends CustomPainter {
  const Medallion();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x45ffda92);
    canvas.translate(size.width / 2, size.height / 2);
    final r = size.shortestSide * .48;
    for (final f in [1.0, .94, .55]) {
      canvas.drawCircle(Offset.zero, r * f, p);
    }
    for (var i = 0; i < 12; i++) {
      final path = Path()
        ..moveTo(0, -r * .88)
        ..quadraticBezierTo(r * .27, -r * .54, 0, -r * .15)
        ..quadraticBezierTo(-r * .27, -r * .54, 0, -r * .88);
      canvas.drawPath(path, p);
      canvas.rotate(3.14159265 / 6);
    }
  }

  @override
  bool shouldRepaint(Medallion oldDelegate) => false;
}
