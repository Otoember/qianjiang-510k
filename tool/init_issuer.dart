import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

// Run once on the administrator's Windows account. Never export the seed.
Future<void> main() async {
  final dir = Directory(
    '${Platform.environment['LOCALAPPDATA']}/Qianjiang510K',
  );
  final file = File('${dir.path}/issuer.key');
  final public = File('lib/access/issuer_public.dart');
  if (!Platform.isWindows || public.existsSync() && !file.existsSync()) {
    throw StateError('请在原管理员电脑上操作，找不到原密钥时请先恢复备份。');
  }
  dir.createSync(recursive: true);
  final algorithm = Ed25519();
  if (!file.existsSync()) {
    final pair = await algorithm.newKeyPair();
    final seed = await pair.extractPrivateKeyBytes();
    file.createSync(exclusive: true);
    await file.writeAsBytes(seed, flush: true);
  }
  final pair = await algorithm.newKeyPairFromSeed(await file.readAsBytes());
  final pin = base64Url.encode((await pair.extractPublicKey()).bytes);
  if (public.existsSync() && !public.readAsStringSync().contains(pin)) {
    throw StateError('现有签发密钥与项目不匹配');
  }
  public.parent.createSync(recursive: true);
  public.writeAsStringSync("const issuerPublicKey = '$pin';\n");
}
