import 'dart:async';

import 'pipe.dart';
import 'room.dart';
import 'rtc.dart';
import 'signaling.dart';

typedef Progress = void Function(String text);
String _description(RtcPipe pipe) =>
    pipe.hasReflexive ? '已找到可用地址' : '当前网络可能限制联机';

class P2pHost {
  P2pHost(this.room, this.broker, this.factory, this.accept, this.report);
  final Rendezvous room;
  final BrokerFactory broker;
  final PeerFactory factory;
  final void Function(GamePipe) accept;
  final Progress report;
  final _seen = <String, DateTime>{};
  final _pipes = <RtcPipe>{};
  SignalBus? _bus;
  Timer? _retry;
  bool _closed = false;
  int _pending = 0;

  Future<void> start() async {
    final bus = SignalBus(broker, room.topic, _incoming, _recover);
    _bus = bus;
    await bus.start();
    if (!_closed) report('房间已创建，等待好友加入');
  }

  void _recover() {
    if (_closed || _retry?.isActive == true) return;
    report('正在重新连接，牌局可以继续');
    _retry = Timer(const Duration(seconds: 6), () async {
      _bus?.close();
      try {
        await start();
      } catch (_) {
        _recover();
      }
    });
  }

  Future<void> _incoming(String encoded) async {
    if (_closed ||
        _pending >= 5 ||
        _pipes.length >= 8 ||
        !encoded.startsWith('o.')) {
      return;
    }
    final id = encoded.split('.')[1];
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(id)) return;
    final now = DateTime.now();
    _seen.removeWhere((_, t) => now.difference(t).inMinutes > 5);
    if (_seen.containsKey(id) || _seen.length > 256) return;
    _pending++;
    RtcPipe? pipe;
    try {
      final offer = await room.decode(id, 'o', encoded);
      if (_closed || _seen.containsKey(id)) return;
      _seen[id] = now;
      report('好友正在加入');
      final link = pipe = await RtcPipe.create(factory);
      if (_closed) {
        await link.close();
        return;
      }
      _pipes.add(link);
      unawaited(
        link.done.then((_) {
          _pipes.remove(link);
        }),
      );
      final sdp = await link.answer(offer);
      _bus!.publish(await room.encode(id, 'a', sdp));
      if (!await link.connected || _closed) {
        if (!_closed) report('连接超时 · ${_description(link)}');
        return;
      }
      accept(link);
      report('连接成功 · ${_description(link)}');
    } catch (_) {
      await pipe?.close();
      if (!_closed && _seen.containsKey(id)) report('连接失败，请重试');
    } finally {
      _pending--;
    }
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _bus?.close();
    for (final pipe in _pipes.toList()) {
      unawaited(pipe.close(4000));
    }
  }
}

/// Reconnect with fresh ICE, a fresh exchange key and the original seat token.
class P2pDialer {
  P2pDialer(this.invitation, this.broker, this.factory, this.report);
  final String invitation;
  final BrokerFactory broker;
  final PeerFactory factory;
  final Progress report;
  SignalBus? _bus;
  RtcPipe? _pipe;
  bool _cancelled = false;
  Future<GamePipe> dial() async {
    final room = await Rendezvous.guest(invitation);
    final id = await room.guestId;
    final reply = Completer<String>();
    final bus = _bus = SignalBus(
      broker,
      room.topic,
      (raw) async {
        if (reply.isCompleted || !raw.startsWith('a.$id.')) return;
        try {
          final answer = await room.decode(id, 'a', raw);
          if (!reply.isCompleted) reply.complete(answer);
        } catch (_) {
          /* Unauthenticated publication. */
        }
      },
      () {
        if (!reply.isCompleted) reply.complete('');
      },
    );
    RtcPipe? pipe;
    try {
      report('正在查找房间…');
      await bus.start();
      if (_cancelled) throw const LanError('连接已取消');
      report('正在检查网络…');
      final link = _pipe = pipe = await RtcPipe.create(factory);
      if (_cancelled) throw const LanError('连接已取消');
      final offer = await link.offer();
      bus.publish(await room.encode(id, 'o', offer));
      report('${_description(link)} · 等待房主响应');
      final answer = await reply.future.timeout(
        const Duration(seconds: 16),
        onTimeout: () => '',
      );
      if (answer.isEmpty) throw const LanError('房主未响应，请核对邀请码、设备时间');
      await link.accept(answer);
      report('正在加入房间…');
      if (!await link.connected) {
        throw LanError('连接失败，${_description(link)}。请更换网络');
      }
      report('连接成功 · ${_description(link)}');
      return link;
    } catch (e) {
      await pipe?.close();
      if (e is LanError) rethrow;
      throw const LanError('加入失败，请换个网络再试');
    } finally {
      bus.close();
    }
  }

  void close() {
    _cancelled = true;
    _bus?.close();
    unawaited(_pipe?.close());
  }
}
