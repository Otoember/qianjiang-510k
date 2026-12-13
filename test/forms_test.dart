import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'ui_test.dart' show mount, press, tap;

void main() {
  for (final entry in ['创建房间', '加入房间', '编辑资料', '玩法设置']) {
    testWidgets('横屏大键盘打开后，$entry 的输入框保持可见', (t) async {
      final s = LocalSession();
      if (entry == '玩法设置') s.create();
      await mount(t, s, const Size(800, 360));
      await press(t, entry);
      final field = find.byType(TextField).last;
      await t.ensureVisible(field);
      await t.enterText(field, '123');
      t.view.padding = const FakeViewPadding(top: 40);
      t.view.viewInsets = const FakeViewPadding(bottom: 252);
      await t.pumpAndSettle();
      expect(field.hitTestable(), findsOneWidget);
      final rect = t.getRect(field);
      expect(rect.top, greaterThanOrEqualTo(40));
      expect(rect.bottom, lessThanOrEqualTo(108));
      expect(t.widget<TextField>(field).controller!.text, '123');
      if (entry == '加入房间') {
        expect(find.text('粘贴').hitTestable(), findsOneWidget);
      }
      await tap(t, find.byTooltip('收起键盘'));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).controller!.text, '123');
      expect(find.byTooltip('关闭'), findsOneWidget);
    });
  }

  testWidgets('粘贴邀请码保留完整内容，不自动加入，空剪贴板不覆盖已有输入', (t) async {
    var clipboard =
        '  QJ1.123456.abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG  ';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final s = LocalSession();
    await mount(t, s, const Size(1280, 720));
    await press(t, '加入房间');
    await press(t, '粘贴');
    final input = t.widget<TextField>(find.byType(TextField).last).controller!;
    expect(input.text, clipboard.trim());
    expect(s.online, isFalse);
    final before = input.text;
    clipboard = '';
    await press(t, '粘贴');
    expect(input.text, before);
    expect(find.text('请先复制好友发来的邀请'), findsOneWidget);
  });
}
