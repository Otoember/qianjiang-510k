import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'grant.dart';

typedef BootTime = ({int boot, int ms});

class HostVault {
  static const _channel = MethodChannel('qianjiang/host');
  Future<BootTime> now() async {
    final values = await _channel.invokeListMethod<int>('clock');
    if (values == null || values.first < 0 || values.last < 0) {
      throw const AccessError('无法读取开机时间');
    }
    return (boot: values.first, ms: values.last);
  }

  Future<String?> read() => _channel.invokeMethod<String>('read');
  Future<void> write(String text) => _channel.invokeMethod<void>('write', text);
}

/// All changes, including consuming a pending request, are serialized. The
/// sealed Android file is the only source of persisted activation timestamps.
class HostAccess extends ChangeNotifier {
  HostAccess(this.vault, {SimplePublicKey? key}) : _key = key ?? issuerKey;
  final HostVault vault;
  final SimplePublicKey _key;
  static const window = Duration(minutes: 30);
  Timer? _timer;
  final _watch = Stopwatch();
  Duration _left = Duration.zero;
  String status = '';
  bool _closed = false;
  Future<void> _tail = Future.value();
  Future<T> _queue<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Duration get remaining {
    final d = _left - _watch.elapsed;
    return d.isNegative ? Duration.zero : d;
  }

  bool get active => remaining > Duration.zero;
  String get countdown {
    final minutes = (remaining.inSeconds + 59) ~/ 60;
    return '${minutes ~/ 60} 小时 ${minutes % 60} 分';
  }

  void _update(Duration left, String message) {
    if (_closed) return;
    _left = left;
    status = message;
    _watch
      ..reset()
      ..start();
    _timer?.cancel();
    if (active) {
      _timer = Timer(
        left > const Duration(minutes: 1) ? const Duration(minutes: 1) : left,
        () => refresh(),
      );
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>?> _stored() async {
    final text = await vault.read();
    if (text == null) return null;
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Duration? _age(Map<String, dynamic> data, BootTime now) {
    final start = data['ms'] as int;
    if (data['boot'] != now.boot || start < 0 || start > now.ms) return null;
    return Duration(milliseconds: now.ms - start);
  }

  Future<bool> refresh() => _queue(() async {
    try {
      final data = await _stored();
      if (data == null || data['grant'] == null) {
        _update(Duration.zero, '');
      } else {
        final hours = await verifyGrant(data['request'], data['grant'], _key);
        final age = _age(data, await vault.now());
        if (age == null) {
          _update(Duration.zero, '手机已重启或计时异常，请重新申请');
        } else {
          final rest = Duration(hours: hours) - age;
          _update(rest, rest <= Duration.zero ? '开房权限已到期' : '');
        }
      }
    } catch (_) {
      _update(Duration.zero, '无法核验设备授权，请稍后重试');
    }
    return active;
  });

  Future<String> request() => _queue(() async {
    final old = await _stored();
    final now = await vault.now();
    if (old != null) {
      final age = _age(old, now);
      if (age != null) {
        if (old['grant'] == null && age < window) {
          return old['request'] as String;
        }
        if (old['grant'] != null &&
            age <
                Duration(
                  hours: await verifyGrant(old['request'], old['grant'], _key),
                )) {
          throw const AccessError('开房权限仍有效，无需重复申请');
        }
      }
    }
    final rng = Random.secure();
    final id =
        'QJ1.${base64Url.encode(List.generate(24, (_) => rng.nextInt(256)))}';
    await vault.write(
      jsonEncode({'request': id, 'boot': now.boot, 'ms': now.ms}),
    );
    return id;
  });

  Future<void> activate(String input) => _queue(() async {
    final data = await _stored();
    if (data == null) throw const AccessError('请先复制本机申请码');
    if (data['grant'] != null) throw const AccessError('这个申请已使用，请勿重复激活');
    final grant = input.trim();
    final hours = await verifyGrant(data['request'], grant, _key);
    final now = await vault.now();
    final age = _age(data, now);
    if (age == null || age >= window) throw const AccessError('申请已失效，请重新复制申请码');
    await vault.write(jsonEncode({...data, 'grant': grant, 'ms': now.ms}));
    final savedAge = _age({...data, 'ms': now.ms}, await vault.now());
    if (savedAge == null) throw const AccessError('无法核验开机时间，请重新申请');
    _update(Duration(hours: hours) - savedAge, '');
  });

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
