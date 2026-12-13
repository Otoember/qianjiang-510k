import 'dart:async';
import 'dart:convert';

import 'package:webrtc_interface/webrtc_interface.dart';

import 'pipe.dart';

typedef PeerFactory = Future<RTCPeerConnection> Function(
  Map<String, dynamic> config,
);

/// Non-trickle ICE. Exchange the completed SDP once per direction, including
/// candidates gathered up to the deadline. Never request media tracks.
class RtcPipe implements GamePipe {
  RtcPipe._(this._pc) {
    _pc.onDataChannel = _attach;
    _pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        unawaited(close());
      }
    };
    _deadline = Timer(const Duration(seconds: 38), close);
  }
  static Future<RtcPipe> create(PeerFactory factory) async => RtcPipe._(
    await factory({
      'iceServers': [
        {'urls': 'stun:stun.cloudflare.com:3478'},
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
      'sdpSemantics': 'unified-plan',
      'iceTransportPolicy': 'all',
    }),
  );
  final RTCPeerConnection _pc;
  RTCDataChannel? _dc;
  final _in = StreamController<String>();
  final _opened = Completer<bool>();
  final _done = Completer<void>();
  Future<void> _sending = Future.value();
  late final Timer _deadline;
  Timer? _timer;
  final _silence = Stopwatch();
  StringBuffer _buffer = StringBuffer();
  bool _closed = false;
  bool hasReflexive = false;
  @override
  int? closeCode;
  @override
  bool get open => !_closed && _opened.isCompleted;
  @override
  Stream<String> get messages => _in.stream;
  Future<bool> get connected => _opened.future;
  Future<void> get done => _done.future;
  static const _label = 'qj510k-v1';

  void _attach(RTCDataChannel dc) {
    if (_closed || _dc != null || dc.label != _label) {
      unawaited(dc.close());
      return;
    }
    _dc = dc;
    dc.onMessage = (message) {
      if (_closed) return;
      _silence.reset();
      try {
        if (message.isBinary) throw const FormatException();
        final frame = message.text;
        if (frame == '?') {
          _send('!');
          return;
        }
        if (frame == '!') return;
        if (frame.startsWith('x')) {
          unawaited(close(int.tryParse(frame.substring(1))));
          return;
        }
        if (frame.length > 12001 ||
            !(frame.startsWith('+') || frame.startsWith('.'))) {
          throw const FormatException();
        }
        _buffer.write(frame.substring(1));
        if (_buffer.length > 524288) throw const FormatException();
        if (frame.startsWith('.')) {
          final text = utf8.decode(base64Decode(_buffer.toString()));
          _buffer = StringBuffer();
          _in.add(text);
        }
      } catch (_) {
        unawaited(close());
      }
    };
    void status(RTCDataChannelState? state) {
      if (_closed) return;
      if (state == RTCDataChannelState.RTCDataChannelOpen &&
          !_opened.isCompleted) {
        _deadline.cancel();
        _silence.start();
        _timer = Timer.periodic(const Duration(seconds: 3), (_) {
          if (_silence.elapsed.inSeconds >= 12) {
            unawaited(close());
          } else {
            _send('?');
          }
        });
        _opened.complete(true);
      } else if (state == RTCDataChannelState.RTCDataChannelClosed) {
        unawaited(close());
      }
    }

    dc.onDataChannelState = status;
    status(dc.state);
  }

  Future<String> _local(RTCSessionDescription s) async {
    final gathering = Completer<void>();
    _pc.onIceGatheringState = (v) {
      if (v == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !gathering.isCompleted) {
        gathering.complete();
      }
    };
    await _pc.setLocalDescription(s);
    await gathering.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
    final sdp = (await _pc.getLocalDescription())!.sdp!;
    hasReflexive = sdp.contains(' typ srflx');
    return sdp;
  }

  Future<String> offer() async {
    _attach(
      await _pc.createDataChannel(_label, RTCDataChannelInit()..ordered = true),
    );
    return _local(
      await _pc.createOffer({
        'mandatory': {
          'OfferToReceiveAudio': false,
          'OfferToReceiveVideo': false,
        },
      }),
    );
  }

  Future<void> _remote(String sdp, String type) async {
    if (sdp.length > 32768 ||
        !sdp.contains('m=application ') ||
        RegExp(r'^m=(?!application )', multiLine: true).hasMatch(sdp)) {
      throw const FormatException('Expected data-only SDP');
    }
    await _pc.setRemoteDescription(RTCSessionDescription(sdp, type));
  }

  Future<String> answer(String offer) async {
    await _remote(offer, 'offer');
    return _local(await _pc.createAnswer({}));
  }

  Future<void> accept(String answer) => _remote(answer, 'answer');

  void _send(String frame) {
    _sending = _sending
        .then((_) => _dc!.send(RTCDataChannelMessage(frame)))
        .catchError((Object _) {
          unawaited(close());
        });
  }

  @override
  void add(String data) {
    if (!open) return;
    final text = base64Encode(utf8.encode(data));
    for (var i = 0; i < text.length; i += 12000) {
      final end = i + 12000;
      _send(
        end >= text.length
            ? '.${text.substring(i)}'
            : '+${text.substring(i, end)}',
      );
    }
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    if (_closed) return;
    if (open && code != null) _send('x$code');
    _closed = true;
    closeCode = code;
    _timer?.cancel();
    _deadline.cancel();
    if (!_opened.isCompleted) _opened.complete(false);
    unawaited(_in.close());
    _done.complete();
    try {
      await _sending.timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    try {
      await _dc?.close();
    } catch (_) {}
    try {
      await _pc.close();
    } catch (_) {}
    try {
      await _pc.dispose();
    } catch (_) {}
  }
}
