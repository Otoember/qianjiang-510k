import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import 'issuer_public.dart';

const grantHours = [6, 12, 24];
final _requestPattern = RegExp(r'^QJ1\.[A-Za-z0-9_-]{32}$');

class AccessError implements Exception {
  const AccessError(this.message);
  final String message;
}

final _ed = Ed25519();
final issuerKey = SimplePublicKey(
  base64Url.decode(issuerPublicKey),
  type: KeyPairType.ed25519,
);

List<int> _message(String request, int hours) =>
    ascii.encode('qianjiang510k/host/v1/$request/$hours');

class Issuer {
  Issuer(this._key) : deviceRequest = null, _save = null;
  Issuer._phone(this._key, this.deviceRequest, this._save);
  final String? deviceRequest;
  final Future<void> Function(String)? _save;
  String? _certificate;
  bool get needsBinding => deviceRequest != null && _certificate == null;

  static Future<Issuer> phone(
    SimpleKeyPair pair,
    Future<void> Function(String) save,
  ) async {
    final pub = await pair.extractPublicKey();
    return Issuer._phone(pair, 'QJD1.${base64Url.encode(pub.bytes)}', save);
  }

  Future<String> delegate(String input) async {
    final request = input.trim();
    if (deviceRequest != null || !_devicePattern.hasMatch(request)) {
      throw const AccessError('请使用电脑为完整版手机绑定授权');
    }
    final pub = request.substring(5);
    if (base64Url.encode(base64Url.decode(pub)) != pub) {
      throw const AccessError('手机绑定码无效');
    }
    final sig = await _ed.sign(_delegation(pub), keyPair: _key);
    return 'QJC1.$pub.${base64Url.encode(sig.bytes)}';
  }

  Future<void> bind(String input, SimplePublicKey root) async {
    final parts = input.trim().split('.');
    if (parts.length != 3 ||
        parts.first != 'QJC1' ||
        deviceRequest != 'QJD1.${parts[1]}' ||
        !await _valid(root, _delegation(parts[1]), parts.last)) {
      throw const AccessError('请粘贴管理员电脑发给本机的绑定凭证');
    }
    await _save!(input.trim());
    _certificate = '${parts[1]}.${parts.last}';
  }

  final SimpleKeyPair _key;

  static Future<Issuer?> local() async {
    if (!Platform.isWindows) return null;
    try {
      final file = File(
        '${Platform.environment['LOCALAPPDATA']}/Qianjiang510K/issuer.key',
      );
      if (!await file.exists()) return null;
      final pair = await _ed.newKeyPairFromSeed(await file.readAsBytes());
      if ((await pair.extractPublicKey()) != issuerKey) return null;
      return Issuer(pair);
    } catch (_) {
      return null;
    }
  }

  Future<String> sign(String input, int hours) async {
    final request = input.trim();
    if (!_requestPattern.hasMatch(request) || !grantHours.contains(hours)) {
      throw const AccessError('请粘贴完整的申请码');
    }
    if (needsBinding) throw const AccessError('请先绑定管理员电脑');
    final signature = await _ed.sign(_message(request, hours), keyPair: _key);
    if (_certificate != null) {
      return 'QJA2.$hours.$_certificate.${base64Url.encode(signature.bytes)}';
    }
    return 'QJA1.$hours.${base64Url.encode(signature.bytes)}';
  }
}

Future<int> verifyGrant(
  String request,
  String grant,
  SimplePublicKey key,
) async {
  const invalid = AccessError('激活码不匹配，请确认使用本机本次申请的激活码');
  if (grant.length > 240 || !_requestPattern.hasMatch(request)) throw invalid;
  final parts = grant.split('.');
  final phone = parts.first == 'QJA2' && parts.length == 5;
  if (!phone && (parts.length != 3 || parts.first != 'QJA1')) throw invalid;
  final hours = int.tryParse(parts[1]);
  if (hours == null || !grantHours.contains(hours) || parts[1] != '$hours') {
    throw invalid;
  }
  if (phone) {
    final pub = parts[2];
    if (!_devicePattern.hasMatch('QJD1.$pub') ||
        !await _valid(key, _delegation(pub), parts[3])) {
      throw invalid;
    }
    key = SimplePublicKey(base64Url.decode(pub), type: KeyPairType.ed25519);
  }
  if (!await _valid(key, _message(request, hours), parts.last)) throw invalid;
  return hours;
}

final _devicePattern = RegExp(r'^QJD1\.[A-Za-z0-9_-]{43}=$');
List<int> _delegation(String pub) =>
    ascii.encode('qianjiang510k/phone-issuer/v1/$pub');

Future<bool> _valid(
  SimplePublicKey key,
  List<int> message,
  String encoded,
) async {
  if (encoded.length != 88) return false;
  try {
    final bytes = base64Url.decode(encoded);
    return bytes.length == 64 &&
        base64Url.encode(bytes) == encoded &&
        await _ed.verify(message, signature: Signature(bytes, publicKey: key));
  } catch (_) {
    return false;
  }
}
