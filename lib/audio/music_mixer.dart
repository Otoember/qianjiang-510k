import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

enum Music {
  lake('湖上清风'),
  lantern('灯下等友'),
  river('水巷行牌'),
  race('龙舟争先');

  const Music(this.title);
  final String title;
}

/// One lazy player per piece. Preparing a new track never stops the current
/// one, and reversing a transition reuses the playing position and gain.
class MusicMixer {
  MusicMixer({AudioPlayer Function()? createPlayer})
    : _create = createPlayer ?? AudioPlayer.new;

  final AudioPlayer Function() _create;
  final _players = <Music, AudioPlayer>{};
  final _ready = <Music, Future<void>>{};
  final _gains = <Music, double>{};
  Future<void> _writes = Future.value();
  Music? _target;
  double _volume = 0;
  int _revision = 0;
  bool _closed = false;
  bool _levelQueued = false;

  Future<void> _prepare(Music track) async {
    final player = _players.putIfAbsent(track, _create);
    if (Platform.isAndroid) {
      await player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            audioFocus: AndroidAudioFocus.none,
          ),
        ),
      );
    }
    await player.setReleaseMode(ReleaseMode.loop);
    await player.setVolume(0);
    await player.setSource(AssetSource('audio/${track.name}.mp3'));
  }

  // Source preparation may be slow. Keep it outside the volume write queue
  // so that mute and focus loss never have to wait for a file to load.
  void update(Music? track, double volume, {bool active = true}) {
    if (_closed) return;
    final silent = !active || volume == 0;
    final next = silent ? null : track;
    final level = silent ? 0.0 : volume;
    if (next == _target && _volume == level) return;
    final same = next == _target;
    _target = next;
    _volume = level;
    if (same && !silent) {
      // During a fade each tick already reads the latest master volume.
      if (!_levelQueued) {
        _levelQueued = true;
        _enqueue(() async {
          _levelQueued = false;
          await _apply();
        });
      }
      return;
    }
    final revision = ++_revision;
    if (next == null) {
      _enqueue(() => _fade(null, revision, immediate: silent));
    } else {
      unawaited(_start(next, revision));
    }
  }

  Future<void> _start(Music track, int revision) async {
    try {
      await (_ready[track] ??= _prepare(track));
    } catch (error) {
      _ready.remove(track);
      if (revision == _revision) {
        _target = null;
        _enqueue(() => _fade(null, revision));
      }
      debugPrint('配乐加载失败 $error');
      return;
    }
    if (revision == _revision) _enqueue(() => _fade(track, revision));
  }

  void _enqueue(Future<void> Function() action) {
    _writes = _writes.then((_) => action()).catchError((Object error) {
      debugPrint('背景音乐切换失败 $error');
    });
  }

  Future<void> _apply() async {
    await Future.wait([
      for (final e in _gains.entries)
        _players[e.key]!.setVolume(e.value * _volume),
    ]);
  }

  Future<void> _fade(
    Music? next,
    int revision, {
    bool immediate = false,
  }) async {
    if (revision != _revision) return;
    if (_gains.isEmpty && next == null) return;
    final from = Map.of(_gains);
    if (next != null && !from.containsKey(next)) {
      final player = _players[next]!;
      await player.setVolume(0);
      if (revision != _revision) return;
      await player.resume();
      _gains[next] = 0;
    }

    // Finish fading before the result cue at 1050 ms. Use elapsed time
    // rather than assuming that platform volume writes take a fixed time.
    final durationMs = next == null
        ? 950
        : from.isEmpty
        ? 1100
        : 1650;
    final watch = clock.stopwatch()..start();
    while (revision == _revision) {
      final t = immediate
          ? 1.0
          : (watch.elapsedMilliseconds / durationMs).clamp(0.0, 1.0);
      final angle = math.pi / 2 * t * t * (3 - 2 * t);
      final outGain = t == 1 ? 0.0 : math.cos(angle);
      final inGain = math.sin(angle);
      // Interpolate power, including the target's existing contribution
      // when the user returns to a track that was fading out.
      _gains.updateAll((track, _) {
        final outgoing = (from[track] ?? 0) * outGain;
        return track == next
            ? math.sqrt(outgoing * outgoing + inGain * inGain).clamp(0.0, 1.0)
            : outgoing;
      });
      await _apply();
      if (t == 1) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (revision != _revision) return;
    for (final track in _gains.keys.toList()) {
      if (track == next) continue;
      await _players[track]!.pause();
      _gains.remove(track);
    }
  }

  Future<void> dispose() async {
    _closed = true;
    _revision++;
    await _writes;
    // _start handles preparation errors and ignores stale requests.
    await Future.wait(
      _ready.values.map((ready) => ready.catchError((Object _) {})),
    );
    await Future.wait(_players.values.map((p) => p.dispose()));
  }
}
