import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'room.dart';
import 'pipe.dart';
import 'ws_pipe.dart';
import 'server.dart';
import 'wire.dart';

/// One device, one connection. The first snapshot completes the join.
class LanPeer {
  LanPeer({
    required this.address,
    required this.port,
    required this.code,
    required this.name,
    this.token,
    this.avatar,
    this.dial,
    required this.onState,
    required this.onStatus,
  });
  final String address, code, name;
  final int port;
  final void Function(Json state) onState;
  final void Function(String message) onStatus;
  String? token;
  final String? avatar;
  final Future<GamePipe> Function()? dial;
  GamePipe? _socket;
  Timer? _retry;
  bool _stopped = false, _opening = false;
  int _seq = 0;
  Json? current;
  bool _suspended = false;
  bool get connected =>
      !_stopped && !_suspended && _socket?.open == true && !_opening;

  Future<void> connect() async {
    if (_opening || _stopped || _suspended || connected) return;
    final ip = dial == null ? InternetAddress.tryParse(address) : null;
    if (dial == null &&
        (ip == null || !LanServer.lanAddress(ip) || port < 1 || port > 65535)) {
      throw const LanError('请输入房主显示的完整地址');
    }
    _opening = true;
    final initial = Completer<void>();
    final http = dial == null
        ? (HttpClient()..connectionTimeout = const Duration(seconds: 5))
        : null;
    try {
      final ws = dial != null
          ? await dial!()
          : WsPipe(
              await WebSocket.connect(
                'ws://$address:$port/game',
                customClient: http,
                compression: CompressionOptions.compressionOff,
              ).timeout(const Duration(seconds: 7)),
            );
      if (_stopped || _suspended) {
        await ws.close();
        return;
      }
      _socket = ws;
      _seq = 0;
      void lost() {
        if (_socket != ws || _stopped) return;
        _socket = null;
        if (!initial.isCompleted) {
          initial.completeError(const LanError('连接中断'));
        } else if (ws.closeCode == 4000 || ws.closeCode == 4001) {
          _stopped = true;
          onStatus('房间已关闭或已离座');
        } else {
          _later();
        }
      }

      ws.messages.listen(
        (raw) {
          if (_socket != ws || _stopped) return;
          try {
            final m = jsonDecode(raw as String) as Json;
            switch (m['type']) {
              case 'welcome':
                token = m['token'] as String;
              case 'state':
                if (m['version'] != Wire.version || m['you'] != name) {
                  throw const LanError('房间数据不匹配');
                }
                if (current != null && m['revision'] < current!['revision']) {
                  return;
                }
                current = m;
                _opening = false;
                onState(m);
                if (m['sync'] == true) {
                  ws.add(jsonEncode({'op': 'sync', 'revision': m['revision']}));
                }
                if (!initial.isCompleted) initial.complete();
              case 'error':
                if (m['fatal'] == true) {
                  _stopped = true;
                  if (!initial.isCompleted) {
                    initial.completeError(LanError(m['message']));
                  }
                } else {
                  onStatus(m['message']);
                }
              case 'closed':
                _stopped = true;
                onStatus('房主已解散房间');
            }
          } catch (_) {
            ws.close(4002, 'invalid');
          }
        },
        onDone: lost,
        onError: (Object _) => lost(),
        cancelOnError: true,
      );
      ws.add(
        jsonEncode({
          'op': 'join',
          'version': Wire.version,
          'name': name,
          'code': code,
          'token': token,
          if (token == null && avatar != null) 'avatar': avatar,
        }),
      );
      await initial.future.timeout(const Duration(seconds: 6));
    } catch (e) {
      final previous = _socket;
      _socket = null;
      unawaited(previous?.close());
      if (e is LanError) rethrow;
      if (dial != null) throw const LanError('连接失败，请换个网络再试');
      throw const LanError('请确认已连同一 Wi-Fi 或热点，并检查邀请链接');
    } finally {
      _opening = false;
      http?.close();
    }
  }

  void _later([String? cause]) {
    if (_stopped || _suspended) return;
    onStatus(cause == null ? '连接中断，正在重连…' : '$cause · 重试中');
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 2), () async {
      if (_opening) {
        _later();
        return;
      }
      try {
        await connect();
      } catch (e) {
        if (_stopped) {
          onStatus(e.toString());
        } else {
          _later(e.toString());
        }
      }
    });
  }

  void send(String op, [Json fields = const {}]) {
    if (!connected || current == null) return;
    _socket!.add(
      jsonEncode({
        ...fields,
        'op': op,
        'seq': ++_seq,
        'epoch': current!['epoch'],
        'revision': current!['revision'],
      }),
    );
  }

  void background(bool value) {
    if (_stopped || _suspended == value || current == null) return;
    _suspended = value;
    if (value) {
      _retry?.cancel();
      final old = _socket;
      _socket = null;
      unawaited(old?.close());
      onStatus('等待恢复连接');
    } else {
      _later();
    }
  }

  void close() {
    _stopped = true;
    _retry?.cancel();
    unawaited(_socket?.close());
    _socket = null;
  }
}
