import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

import 'grant.dart';

const _host = MethodChannel('qianjiang/host');

Future<Issuer?> localIssuer() async {
  if (!Platform.isAndroid) return Issuer.local();
  try {
    final seed = await _host.invokeMethod<Uint8List>('phoneSeed');
    if (seed == null || seed.length != 32) return null;
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    final phone = await Issuer.phone(
      pair,
      (cert) => _host.invokeMethod<void>('saveBinding', cert),
    );
    final cert = await _host.invokeMethod<String>(
      'phoneBinding',
      phone.deviceRequest,
    );
    if (cert != null) {
      try {
        await phone.bind(cert, issuerKey);
      } on AccessError {
        // An obsolete certificate should still allow manual re-binding.
      }
    }
    return phone;
  } on PlatformException {
    return null;
  }
}
