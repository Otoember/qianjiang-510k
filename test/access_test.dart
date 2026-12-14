import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/access/grant.dart';
import 'package:qianjiang_510k/access/host_access.dart';

class FakeVault implements HostVault {
  int boot = 5, ms = 3000;
  String? data;
  @override
  Future<BootTime> now() async => (boot: boot, ms: ms);
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String text) async {
    data = text;
  }
}

void main() {
  late FakeVault vault;
  late Issuer admin;
  late SimplePublicKey key;
  late HostAccess access;
  final denied = throwsA(isA<AccessError>());
  setUp(() async {
    final pair = await Ed25519().newKeyPair();
    key = await pair.extractPublicKey();
    admin = Issuer(pair);
    vault = FakeVault();
    access = HostAccess(vault, key: key);
  });
  tearDown(() => access.dispose());

  test('授权只绑定本机，手机不能转授，拒绝冒名电脑及篡改凭证', () async {
    final phone = await Issuer.phone(
      await Ed25519().newKeyPair(),
      (_) async {},
    );
    final other = await Issuer.phone(
      await Ed25519().newKeyPair(),
      (_) async {},
    );
    final request = await access.request();
    await expectLater(phone.sign(request, 6), denied);
    final cert = await admin.delegate(phone.deviceRequest!);
    await expectLater(other.bind(cert, key), denied);
    final fake = Issuer(await Ed25519().newKeyPair());
    await expectLater(
      phone.bind(await fake.delegate(phone.deviceRequest!), key),
      denied,
    );
    await phone.bind(cert, key);
    await expectLater(phone.delegate(other.deviceRequest!), denied);
    final grant = await phone.sign(request, 6);
    await expectLater(
      access.activate(grant.replaceFirst('.6.', '.24.')),
      denied,
    );
    await expectLater(
      access.activate(
        grant.replaceFirst(
          grant.split('.')[3],
          (await admin.delegate(other.deviceRequest!)).split('.').last,
        ),
      ),
      denied,
    );
    await expectLater(
      verifyGrant(
        await HostAccess(FakeVault(), key: key).request(),
        grant,
        key,
      ),
      denied,
    );
    await access.activate(grant);
    await expectLater(access.activate(grant), denied);
  });
  for (final hours in grantHours) {
    test('手机签发 $hours 小时，签发端和成员端重启应用后仍可核验', () async {
      final pair = await Ed25519().newKeyPair();
      String saved = '';
      final first = await Issuer.phone(pair, (value) async {
        saved = value;
      });
      await first.bind(await admin.delegate(first.deviceRequest!), key);
      final phone = await Issuer.phone(pair, (_) async {});
      await phone.bind(saved, key);
      final grant = await phone.sign(await access.request(), hours);
      expect(grant, startsWith('QJA2.'));
      await access.activate(grant);
      access.dispose();
      access = HostAccess(vault, key: key);
      expect(await access.refresh(), isTrue);
      expect(access.countdown, '$hours 小时 0 分');
    });
    test('首次激活 $hours 小时，退出重进不重置，仅按开机毫秒数到期', () async {
      final request = await access.request();
      expect(await access.request(), request);
      final code = await admin.sign(request, hours);
      vault.ms += 60000;
      await access.activate(code);
      expect(access.active, isTrue);
      vault.ms += Duration(hours: hours).inMilliseconds - 5000;
      access.dispose();
      access = HostAccess(vault, key: key);
      expect(await access.refresh(), true);
      expect(access.remaining.inMilliseconds, inInclusiveRange(4000, 5000));
      await expectLater(access.activate(code), denied);
      vault.ms += 5000;
      expect(await access.refresh(), false);
      await expectLater(access.activate(code), denied);
      expect(await access.request(), isNot(request));
      await expectLater(access.activate(code), denied);
    });
  }
  test('拒绝其他设备、篡改时长、未知签发者与并发重复提交', () async {
    final other = HostAccess(FakeVault(), key: key);
    addTearDown(other.dispose);
    await other.request();
    final request = await access.request();
    final code = await admin.sign(request, 6);
    await expectLater(other.activate(code), denied);
    await expectLater(access.activate(code.replaceAll('.6.', '.24.')), denied);
    final fake = Issuer(await Ed25519().newKeyPair());
    await expectLater(access.activate(await fake.sign(request, 6)), denied);
    await expectLater(admin.sign(request, 1), denied);
    final first = access.activate(code);
    await expectLater(access.activate(code), denied);
    await first;
    await expectLater(access.request(), denied);
  });
  test('申请超过半小时、重启、计时回退均不能续期', () async {
    final code = await admin.sign(await access.request(), 12);
    vault.ms += HostAccess.window.inMilliseconds;
    await expectLater(access.activate(code), denied);
    final fresh = await admin.sign(await access.request(), 12);
    await access.activate(fresh);
    vault.ms--;
    expect(await access.refresh(), false);
    vault.boot++;
    vault.ms += 300000;
    expect(await access.refresh(), false);
    await access.request();
    await expectLater(access.activate(fresh), denied);
    vault.data = null;
    await expectLater(access.activate(fresh), denied);
  });
}
