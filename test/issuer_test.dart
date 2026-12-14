import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/access/grant.dart';
import 'package:qianjiang_510k/access/host_access.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'access_test.dart' show FakeVault;
import 'ui_test.dart' show mount, press;

void main() {
  testWidgets('完整版手机绑定前只能申请绑定，绑定后可签发成员激活码', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String copied = '';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final root = await Ed25519().newKeyPair();
    final key = await root.extractPublicKey();
    final admin = Issuer(root);
    final phone = await Issuer.phone(
      await Ed25519().newKeyPair(),
      (_) async {},
    );
    final session = LocalSession(issuer: phone);
    final access = HostAccess(FakeVault(), key: key);
    await mount(t, session, const Size(710, 385));
    await press(t, '授权');
    expect(find.text('生成并复制激活码'), findsNothing);
    await press(t, '复制手机绑定码');
    expect(copied, phone.deviceRequest);
    await phone.bind(await admin.delegate(copied), key);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await press(t, '授权');
    await t.enterText(find.byType(TextField), await access.request());
    await press(t, '24 小时');
    await press(t, '生成并复制激活码');
    await access.activate(copied);
    expect(access.countdown, '24 小时 0 分');
    access.dispose();
    session.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('电脑需要明确确认才能签署手机绑定凭证', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String copied = '';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final pair = await Ed25519().newKeyPair();
    final session = LocalSession(issuer: Issuer(pair));
    final phone = await Issuer.phone(
      await Ed25519().newKeyPair(),
      (_) async {},
    );
    await mount(t, session, const Size(710, 385));
    await press(t, '授权');
    await t.enterText(find.byType(TextField), phone.deviceRequest!);
    await t.pumpAndSettle();
    await press(t, '生成并复制绑定凭证');
    expect(copied, isEmpty);
    await press(t, '确认绑定');
    await phone.bind(copied, await pair.extractPublicKey());
    expect(phone.needsBinding, isFalse);
    session.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('管理员在大厅选择 12 小时后可将激活码发回申请手机', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String copied = '';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final pair = await Ed25519().newKeyPair();
    final access = HostAccess(FakeVault(), key: await pair.extractPublicKey());
    final session = LocalSession(issuer: Issuer(pair));
    await mount(t, session, const Size(710, 385));
    await press(t, '授权');
    await t.enterText(find.byType(TextField), await access.request());
    await press(t, '12 小时');
    await press(t, '生成并复制激活码');
    await access.activate(copied);
    expect(access.countdown, '12 小时 0 分');
    access.dispose();
    session.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
