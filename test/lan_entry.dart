// Run separately: the real six-digit discovery listener needs its fixed port.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/ui/room.dart';

import 'ui_test.dart' show mount, press;
import 'lan_test.dart' show until;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets('加入房间实际连到房主，六位号和邀请链接均可直接入座', (t) async {
    final host = LocalSession(), guest = LocalSession();
    const size = Size(568, 320);
    Future<void> io(Future<void> Function() action) async {
      final ok = await t.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          await action();
          return true;
        }, _Sockets()),
      );
      expect(ok, true);
      await t.pumpAndSettle();
    }

    try {
      await mount(t, guest, size);
      await io(() async => host.hostLan('127.0.0.1', '东湖'));
      expect(host.discoverable, true);
      for (final invite in [host.code!, host.inviteUrl]) {
        await press(t, '加入房间');
        await t.enterText(find.byType(TextFormField).first, '莲心');
        await t.enterText(find.byType(TextFormField).last, invite);
        expect(find.text('立即加入').hitTestable(), findsOneWidget);
        final command = t.widget<Command>(find.widgetWithText(Command, '立即加入'));
        await io(() async {
          command.onTap!();
          await until(() => guest.scene == Scene.room);
        });
        expect(find.byType(Room), findsOneWidget);
        expect(find.text('立即加入'), findsNothing);
        expect(guest.seats, host.seats);
        expect(guest.face('东湖'), isNot(guest.face('莲心')));
        await io(() async {
          guest.leaveLan();
          await until(() => !host.seats.contains('莲心'));
        });
      }
    } finally {
      await io(() async {
        guest.leaveLan();
        host.leaveLan();
      });
    }
  });
}
