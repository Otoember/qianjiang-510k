import 'dart:io';
import 'dart:math';

import 'package:qianjiang_510k/players/computer.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qianjiang_510k/main.dart';
import 'package:qianjiang_510k/local/session.dart';

import 'deal_fixture.dart';

import 'package:qianjiang_510k/ui/console.dart';
import 'package:qianjiang_510k/ui/room.dart';

class _LocalSockets extends HttpOverrides {}

void main() {
  if (!const bool.fromEnvironment('PREVIEWS')) return;
  testWidgets('render landscape previews', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(844, 390);
    await t.runAsync(() async {
      Future<void> load(String family, String path) async {
        final f = FontLoader(family)
          ..addFont(
            File(path).readAsBytes().then((x) => ByteData.sublistView(x)),
          );
        await f.load();
      }

      await load('Preview', 'C:/Windows/Fonts/msyh.ttc');
      await load('MaShan', 'assets/fonts/MaShanZheng-Regular.ttf');
      await load(
        'MaterialIcons',
        '.tools/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      );
    });
    final s = LocalSession(
      random: ArrangedRandom(['35555TTK', '436TTTTTTKKKK', '4', '5555KKK']),
    );
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: QianjiangApp(s, font: 'Preview'),
      ),
    );
    await t.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/images/lake.png'),
        t.element(find.byType(Scaffold)),
      );
    });
    Future<void> snap(String name) async {
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final root =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await root.toImage(pixelRatio: 1.5);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
          name == 'invite' ? '.tools/invite.png' : 'docs/previews/$name.png',
        );
        await file.parent.create(recursive: true);
        await file.writeAsBytes(png!.buffer.asUint8List());
        image.dispose();
      });
    }

    await t.runAsync(() async {
      for (var i = 0; i < 12; i++) {
        await precacheImage(
          AssetImage('assets/avatars/$i.png'),
          t.element(find.byType(Scaffold)),
        );
      }
    });
    await snap('hall');
    for (final pair in [('设置', 'profile'), ('加入房间', 'join')]) {
      await t.tap(find.text(pair.$1));
      await snap(pair.$2);
      await t.tap(find.byTooltip('关闭'));
      await t.pumpAndSettle();
    }
    await t.runAsync(
      () => HttpOverrides.runWithHttpOverrides(
        () => s.hostLan('127.0.0.1', '江上客'),
        _LocalSockets(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('邀请'));
    await snap('invite');
    await t.runAsync(
      () => File('.tools/invite.txt').writeAsString(s.inviteUrl),
    );
    Navigator.pop(t.element(find.byType(Room)));
    await t.pumpAndSettle();
    s.leaveLan();
    await t.pumpAndSettle();
    s.create();
    await t.pumpAndSettle();
    await t.tap(find.text('管理员'));
    await t.pumpAndSettle();
    await t.tap(find.text('填满空位'));
    await snap('admin');
    Navigator.pop(t.element(find.byType(Room)));
    await t.pumpAndSettle();
    s.join(1, '柳岸');
    s.join(2, '阿卓');
    s.join(3, '听雨');
    for (final id in s.seats.skip(1)) {
      s.switchTo(id!);
      s.toggleReady();
    }
    s.switchTo(s.host);
    await snap('room');
    console(t.element(find.byType(Room)), s);
    await snap('console');
    Navigator.pop(t.element(find.byType(Room)));
    await t.pumpAndSettle();
    s.toggleReady();
    s.start();
    await snap('handoff');
    void play(int n) {
      s.cover(false);
      s.act(s.view.ownHand.take(n).map((c) => c.id).toList());
    }

    void pass() {
      s.cover(false);
      s.act(null);
    }

    void around() {
      while (s.scene == Scene.table && !s.view.freeLead) {
        pass();
      }
    }

    void shed(int keep) {
      final hand = s.view.ownHand.skip(keep).toList().reversed;
      for (final card in hand) {
        s.cover(false);
        s.act([card.id]);
        around();
      }
    }

    play(1);
    s.cover(false);
    await t.pumpAndSettle();
    await t.tap(find.text('提示'));
    // Continue the scripted draw through the settlement screen.
    play(1);
    around();
    shed(2);
    play(1);
    s.cover(false);
    await snap('warning');
    play(1);
    around();
    shed(0);
    shed(0);
    await snap('result');
    s.lobby(dissolve: true);
    await t.pumpAndSettle();
    final training = LocalSession(random: Random(5));
    training.create(practice: true);
    training.toggleReady();
    training.start();
    while (training.scene == Scene.table) {
      if (training.botTurn) {
        await t.pump(const Duration(milliseconds: 1100));
      } else {
        training.act(chooseMove(training.view, Difficulty.normal));
      }
    }
    s.records.insert(0, training.records.single);
    training.dispose();
    await t.tap(find.text('战绩'));
    await snap('history');
    await t.tap(find.text('查看详情').first);
    await snap('history-detail');
    await t.tap(find.text('得分明细'));
    await snap('history-credits');
    await t.tap(find.byTooltip('关闭'));
    await t.pumpAndSettle();
    final other = LocalSession(
      random: ArrangedRandom(['5TK', 'xX22AAKKQJJTT99888877665534', '', '']),
    );
    other.create();
    for (final (i, name) in ['柳岸', '阿卓', '听雨'].indexed) {
      other.join(i + 1, name);
      other.toggleReady();
    }
    other.switchTo(other.host);
    other.toggleReady();
    other.start();
    other.cover(false);
    other.act(other.view.ownHand.take(3).map((card) => card.id).toList());
    other.cover(false);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: QianjiangApp(other, font: 'Preview'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('提示'));
    await snap('table');
    await t.tap(find.byTooltip('切换单双排'));
    await snap('large');
    final practice = LocalSession(
      random: ArrangedRandom(['5TK', '', '', ''], starter: 3),
    );
    practice.create(practice: true);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: QianjiangApp(practice, font: 'Preview'),
      ),
    );
    other.dispose();
    await snap('practice');
    practice.toggleReady();
    practice.start();
    await t.pump(const Duration(milliseconds: 1100));
    await snap('bots');
    practice.lobby(dissolve: true);
  });
}
