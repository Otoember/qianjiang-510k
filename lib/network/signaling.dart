import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:mqtt_client/mqtt_client.dart';

import 'room.dart';

typedef BrokerFactory = MqttClient Function(String clientId);

/// A public topic carries only short-lived authenticated SDP. The host's
/// public key is in the invitation, never in MQTT. Each dial uses a new key.
class Rendezvous {
  Rendezvous._(this.code, this.hostKey, this._pair, this.topic);
  final String code, topic;
  final SimplePublicKey hostKey;
  final SimpleKeyPair _pair;
  String get invitation => 'QJ1.$code.${_encode(hostKey.bytes)}';
  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
  static Future<Rendezvous> host(String code) async {
    final pair = await X25519().newKeyPair();
    return _make(code, await pair.extractPublicKey(), pair);
  }

  static Future<Rendezvous> guest(String invitation) async {
    final m = RegExp(r'^QJ1\.([0-9]{6})\.([A-Za-z0-9_-]{43})$')
        .firstMatch(invitation.trim());
    if (m == null) throw const LanError('请粘贴房主发来的完整邀请码');
    final key = base64Url.decode(base64Url.normalize(m[2]!));
    if (_encode(key) != m[2]) throw const LanError('邀请码格式不正确');
    return _make(
      m[1]!,
      SimplePublicKey(key, type: KeyPairType.x25519),
      await X25519().newKeyPair(),
    );
  }

  static Future<Rendezvous> _make(
    String code,
    SimplePublicKey hostKey,
    SimpleKeyPair pair,
  ) async {
    final digest = await Sha256().hash([
      ...hostKey.bytes,
      ...ascii.encode(code),
    ]);
    return Rendezvous._(
      code,
      hostKey,
      pair,
      'qj510k/1/${_encode(digest.bytes)}',
    );
  }

  Future<String> get guestId async =>
      _encode((await _pair.extractPublicKey()).bytes);
  static final _cipher = AesGcm.with256bits();
  Future<SecretKey> _secret(String id, String type) async {
    final guest = SimplePublicKey(
      base64Url.decode(base64Url.normalize(id)),
      type: KeyPairType.x25519,
    );
    final remote = await _pair.extractPublicKey() == hostKey ? guest : hostKey;
    final shared = await X25519().sharedSecretKey(
      keyPair: _pair,
      remotePublicKey: remote,
    );
    if ((await shared.extractBytes()).every((b) => b == 0)) {
      throw const FormatException();
    }
    return Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    ).deriveKey(secretKey: shared, info: utf8.encode('$topic/$id/$type'));
  }

  Future<String> encode(String id, String type, String sdp) async {
    final key = await _secret(id, type);
    final bytes = utf8.encode(
      jsonEncode([DateTime.now().millisecondsSinceEpoch, sdp]),
    );
    final box = await _cipher.encrypt(bytes, secretKey: key);
    return '$type.$id.${base64Encode(box.concatenation())}';
  }

  Future<String> decode(String id, String type, String frame) async {
    if (!frame.startsWith('$type.$id.') || frame.length > 65536) {
      throw const FormatException();
    }
    final key = await _secret(id, type);
    final box = SecretBox.fromConcatenation(
      base64Decode(frame.split('.').last),
      nonceLength: 12,
      macLength: 16,
    );
    final data = jsonDecode(
      utf8.decode(await _cipher.decrypt(box, secretKey: key)),
    ) as List;
    final age = DateTime.now().millisecondsSinceEpoch - (data.first as int);
    if (age.abs() > 150000) throw const FormatException('Expired');
    return data.last as String;
  }
}

/// A publisher is deliberately not exposed to the game engine.
class SignalBus {
  SignalBus(this.factory, this.topic, this.onFrame, this.offline);
  final BrokerFactory factory;
  final String topic;
  final void Function(String) onFrame;
  final void Function() offline;
  MqttClient? _client;
  StreamSubscription<dynamic>? _sub;
  bool _closed = false;
  Future<void> start() async {
    final random = Random.secure();
    final id =
        'qj${List.generate(18, (_) => random.nextInt(16).toRadixString(16)).join()}';
    final c = _client = factory(id);
    final ack = Completer<void>();
    c.setProtocolV311();
    c.keepAlivePeriod = 20;
    c.disconnectOnNoResponsePeriod = 8;
    c.connectTimeoutPeriod = 6500;
    c.onDisconnected = () {
      if (!_closed && ack.isCompleted) offline();
    };
    c.onSubscribed = (t) {
      if (t == topic && !ack.isCompleted) ack.complete();
    };
    try {
      await c.connect().timeout(const Duration(seconds: 10));
      if (_closed ||
          c.connectionStatus?.state != MqttConnectionState.connected) {
        throw StateError('MQTT');
      }
      _sub = c.updates!.listen((batch) {
        for (final item in batch) {
          if (item.topic != topic || item.payload is! MqttPublishMessage) {
            continue;
          }
          final message = item.payload as MqttPublishMessage;
          final bytes = message.payload.message;
          if (!message.header!.retain && bytes.length <= 65536 && !_closed) {
            onFrame(utf8.decode(bytes, allowMalformed: true));
          }
        }
      });
      c.subscribe(topic, MqttQos.atLeastOnce);
      await ack.future.timeout(const Duration(seconds: 6));
    } catch (_) {
      close();
      throw const LanError('连接失败，请换个网络再试');
    }
  }

  void publish(String ciphertext) {
    if (_closed ||
        _client?.connectionStatus?.state != MqttConnectionState.connected) {
      throw const LanError('网络连接已断开');
    }
    final payload = MqttClientPayloadBuilder()..addString(ciphertext);
    _client!.publishMessage(
      topic,
      MqttQos.atLeastOnce,
      payload.payload!,
      retain: false,
    );
  }

  void close() {
    _closed = true;
    unawaited(_sub?.cancel());
    try {
      _client?.disconnect();
    } catch (_) {}
  }
}
