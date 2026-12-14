import 'dart:async';
import 'dart:convert';

import 'dart:math';

import '../qianjiang_510k.dart';
import '../players/turn_clock.dart';
import 'room.dart';
import 'pipe.dart';

import 'wire.dart';

String secret() {
  final r = Random.secure();
  return base64Url.encode(List.generate(24, (_) => r.nextInt(256)));
}

class GameHub {
  GameHub(this.room) {
    _tokens[room.host] = secret();
  }
  final LanRoom room;
  final String code = (100000 + Random.secure().nextInt(900000)).toString();
  final _tokens = <String, String>{};
  final _peers = <String, GamePipe>{};
  final _sockets = <GamePipe>{};
  final _syncing = <String>{};
  bool _closed = false;
  String get hostKey => _tokens[room.host]!;

  final _sentRoster = <GamePipe, int>{};
  int _outgoing = 0;
  void _send(GamePipe ws, Json message) {
    if (ws.open) {
      ws.add(jsonEncode({...message, 'messageId': ++_outgoing}));
    }
  }

  void _state(String name) {
    final ws = _peers[name];
    if (ws == null) return;
    _send(ws, {
      ...room.snapshot(name),
      if (room.stage == 'table') ...{
        // Other seats must not learn that this player has no legal reply.
        if (_autoPassPlayer == name) 'autoPass': true,
        'turnMs':
            (_autoPassPlayer == name
                    ? _clock.remaining
                    : _clock.remainingFor(
                        Duration(seconds: room.rules.turnSeconds),
                      ))
                .inMilliseconds,
      },
      'sync': _syncing.contains(name),
      if (_sentRoster[ws] != room.rosterRevision) 'avatars': room.avatars,
    });
    _sentRoster[ws] = room.rosterRevision;
  }

  final _clock = TurnClock();
  int _timedTurn = -1;
  String? _autoPassPlayer;
  Timer? _computerTimer;
  Timer? _swapTimer;
  int? _pendingSwap;
  void _scheduleSwap() {
    final id = room.swapRequest?.id;
    if (id == _pendingSwap) return;
    _swapTimer?.cancel();
    _pendingSwap = id;
    if (id == null) return;
    _swapTimer = Timer(const Duration(seconds: 30), () {
      if (_closed || room.swapRequest?.id != id) return;
      room.clearSwap('换座申请已过期');
      room.revision++;
      _broadcast();
    });
  }

  void _broadcast() {
    if (_closed) return;
    _scheduleSwap();
    if (room.playing) {
      final turn = room.turnNumber;
      if (_timedTurn != turn) {
        _timedTurn = turn;
        _autoPassPlayer = room.autoPassPlayer;
        _clock.reset(
          _autoPassPlayer == null
              ? Duration(seconds: room.rules.turnSeconds)
              : autoPassDuration,
          onTimeout: () {
            if (!_closed && room.actTimeout(turn)) _broadcast();
          },
        );
      }
      _clock.resume();
    } else {
      _clock.pause();
    }
    _computerTimer?.cancel();
    if (room.computerTurn) {
      final expected = room.revision;
      _computerTimer = Timer(_clock.remainingFor(room.computerWaitTime), () {
        if (!_closed && room.actComputer(expected)) _broadcast();
      });
    }
    for (final name in _peers.keys) {
      _state(name);
    }
  }

  void accept(GamePipe ws, {bool local = false}) {
    if (_closed || _sockets.length >= 12) {
      unawaited(ws.close());
      return;
    }
    _sockets.add(ws);
    String? bound;
    var seq = 0;
    final deadline = Timer(const Duration(seconds: 12), () {
      if (bound == null) ws.close();
    });
    void lost() {
      deadline.cancel();
      _sockets.remove(ws);
      _sentRoster.remove(ws);
      if (_closed || bound == null || _peers[bound] != ws) return;
      _peers.remove(bound);
      _syncing.remove(bound);
      room.disconnected(bound!);
      _broadcast();
    }

    ws.messages.listen(
      (raw) async {
        if (_closed) return;
        try {
          if (raw is! String || raw.length > (bound == null ? 26000 : 4096)) {
            throw const LanError('请求无效');
          }
          final m = jsonDecode(raw) as Json;
          if (bound == null) {
            if (m['op'] != 'join' || m['version'] != Wire.version) {
              throw const LanError('客户端版本不一致');
            }
            if (m['code'] != code) throw const LanError('房间号错误');
            final id = m['name'] as String;
            final token = _tokens[id];
            if (token != null) {
              if (m['token'] != token || (id == room.host && !local)) {
                throw const LanError('昵称已被使用，请换个昵称或用原设备重连');
              }
              final old = _peers.remove(id);
              if (old != null) {
                old.close(4001, 'replaced');
                room.disconnected(id);
              }
            } else {
              if (m['token'] != null) throw const LanError('原座位已释放');
              room.join(id, avatar: m['avatar']);
              _tokens[id] = secret();
            }
            bound = id;
            deadline.cancel();
            _peers[id] = ws;
            _send(ws, {'type': 'welcome', 'token': _tokens[id]});
            if (room.offline.contains(id)) _syncing.add(id);
            _broadcast();
            return;
          }
          final id = bound!;
          if (_peers[id] != ws) return;
          if (m['op'] == 'snapshot') {
            _state(id);
            return;
          }
          if (m['op'] == 'sync') {
            if (_syncing.contains(id) && m['revision'] == room.revision) {
              _syncing.remove(id);
              room.synced(id);
              _broadcast();
            } else {
              _state(id);
            }
            return;
          }
          if (m['seq'] is! int || m['seq'] != seq + 1) {
            throw const LanError('重复或乱序请求');
          }
          seq++;
          if (m['op'] == 'leave' || m['op'] == 'remove') {
            final target = m['op'] == 'leave' ? id : m['name'] as String;
            if (target != id &&
                (id != room.host ||
                    (!room.offline.contains(target) &&
                        m['revision'] != room.revision))) {
              throw const LanError('仅房主可管理当前座位');
            }
            room.remove(target);
            _tokens.remove(target);
            _syncing.remove(target);
            _peers.remove(target)?.close(4000, 'left');
          } else {
            final check = room.checkAccess;
            if (check != null &&
                id == room.host &&
                (m['op'] == 'start' || m['op'] == 'next')) {
              final allowed = await check();
              if (_closed || _peers[id] != ws) return;
              if (!allowed) throw const LanError('开房权限已到期，请返回大厅重新申请');
            }
            room.command(id, m);
          }
          _broadcast();
        } catch (e) {
          final message = switch (e) {
            LanError() => e.message,
            RuleViolation() => '操作被拒绝，请按当前牌权出牌',
            _ => '请求格式错误',
          };
          _send(ws, {
            'type': 'error',
            'message': message,
            'fatal': bound == null,
          });
          if (bound == null) {
            ws.close(4003, 'denied');
          } else {
            _state(bound!);
          }
        }
      },
      onDone: lost,
      onError: (Object _) => lost(),
      cancelOnError: true,
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _swapTimer?.cancel();
    _clock.pause();
    _computerTimer?.cancel();
    for (final ws in _sockets.toList()) {
      _send(ws, {'type': 'closed'});
      unawaited(ws.close(4000, 'closed'));
    }
  }
}
