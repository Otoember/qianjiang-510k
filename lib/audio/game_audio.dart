import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local/session.dart';
import '../edition.dart';
import '../qianjiang_510k.dart';
import 'music_mixer.dart';

export 'music_mixer.dart' show Music;

enum Cue {
  tap,
  pick,
  drop,
  tick,
  pass,
  deal,
  card,
  pair,
  triple,
  sweep,
  enter,
  ready,
  turn,
  hint,
  run,
  train,
  single,
  double,
  take,
  coins,
  finish,
  pause,
  back,
  win,
  loss,
  draw,
  endgame,
  mixed,
  suited,
  bomb4,
  bomb5,
  bomb6,
  bomb7,
  bomb8,
  joker,
  kings,
}

Cue playCue(Play play) => switch (play.bomb) {
  Bomb.mixed510k => Cue.mixed,
  Bomb.diamonds510k ||
  Bomb.clubs510k ||
  Bomb.hearts510k ||
  Bomb.spades510k => Cue.suited,
  Bomb.four => Cue.bomb4,
  Bomb.five => Cue.bomb5,
  Bomb.six => Cue.bomb6,
  Bomb.seven => Cue.bomb7,
  Bomb.eight => Cue.bomb8,
  Bomb.joker => Cue.joker,
  Bomb.fourJokers => Cue.kings,
  null => switch (play.pattern) {
    Pattern.pair => Cue.pair,
    Pattern.triple => Cue.triple,
    Pattern.pairRun => Cue.run,
    Pattern.tripleRun => Cue.train,
    _ => Cue.card,
  },
};

/// Compare public events, not object identities. Network snapshots are rebuilt
/// on every update and the last play may survive a trick boundary.
class SoundScene {
  Scene? _scene;
  int _ready = 0, _players = 0;
  int? _game, _card;
  String? _turn;
  bool _paused = false, _urgent = false, _turnAlerted = false;
  int _bonus = 0, _captured = 0;
  Music? music;
  void update(LocalSession s, void Function(Cue, int) sound) {
    final previous = _scene;
    _scene = s.scene;
    if (s.scene == Scene.hall || s.scene == Scene.room) {
      music = s.scene == Scene.hall ? Music.lake : Music.lantern;
      final players = s.seats.whereType<String>().length;
      if (s.scene == Scene.room) {
        if (previous != s.scene || players > _players) {
          sound(Cue.enter, 0);
        } else if (s.ready.length > _ready) {
          sound(Cue.ready, 0);
        }
      }
      _ready = s.ready.length;
      _players = players;
      _game = null;
      _urgent = false;
      _paused = false;
      return;
    }
    final v = s.view;
    final first =
        _game != v.game || previous == Scene.result && s.scene == Scene.table;
    final last = s.lastPlay;
    final id = last?.cards.first.id;
    final bonus = v.scores.values.fold(0, (sum, x) => sum + x.bombBonus);
    final captured = v.scores.values.fold(0, (sum, x) => sum + x.capturedScore);
    final urgent =
        v.remaining.values.reduce((a, b) => a + b) <= 24 ||
        v.finishOrder.isNotEmpty;
    final result = s.scene == Scene.result;
    music = result || s.paused
        ? null
        : urgent
        ? Music.race
        : Music.river;
    if (first || _turn != v.turn) _turnAlerted = false;
    if (desktopTable &&
        !_turnAlerted &&
        !result &&
        s.myMove &&
        !s.covered &&
        !s.autoPassing) {
      _turnAlerted = true;
      sound(Cue.turn, first ? 480 : 270);
    }
    if (first) {
      if (!result && v.remaining.values.every((n) => n == 27)) {
        sound(Cue.deal, 0);
      }
    } else if (s.paused != _paused) {
      sound(s.paused ? Cue.pause : Cue.back, 0);
    } else if (!s.paused && previous == Scene.table) {
      final played = last != null && id != _card;
      if (played) {
        sound(playCue(last.play), 0);
        final count = v.remaining[last.player];
        if (!result && count == 0) {
          sound(Cue.finish, 260);
        } else if (count == 1 || count == 2) {
          sound(count == 1 ? Cue.single : Cue.double, 230);
        }
      } else if (v.turn != _turn && !result) {
        sound(v.freeLead ? Cue.sweep : Cue.pass, 0);
      }
      if (bonus > _bonus) {
        sound(Cue.coins, 360);
      } else if (captured > _captured) {
        sound(Cue.take, 160);
      }
      if (!result && urgent && !_urgent && v.finishOrder.isEmpty) {
        sound(Cue.endgame, 330);
      }
      if (!desktopTable &&
          !result &&
          s.myMove &&
          (s.solo || s.online) &&
          _turn != v.turn &&
          !s.autoPassing) {
        sound(Cue.turn, 270);
      }
    }
    if (result && previous == Scene.table) {
      final outcome = v.gameOutcome;
      final seat = v.seats.indexOf(s.online ? s.actor : s.host);
      final shared = !s.online && !s.solo;
      sound(
        outcome == null || outcome == Outcome.draw || seat < 0 || shared
            ? Cue.draw
            : outcome.index == seat % 2
            ? Cue.win
            : Cue.loss,
        1050,
      );
    }
    _game = v.game;
    _turn = v.turn;
    _card = id;
    _captured = captured;
    _bonus = bonus;
    _paused = s.paused;
    _urgent = urgent;
  }
}

class GameAudio {
  GameAudio(this.session);
  static GameAudio? current;
  final LocalSession session;
  final scene = SoundScene();
  final _music = MusicMixer();
  final _effects = List.generate(5, (_) => AudioPlayer());
  final _busy = <AudioPlayer>{};
  final _pending = <Timer>{};
  final _tap = Stopwatch()..start();
  int _index = 0;
  bool _active = true, _closed = false;
  double musicVolume = .26, effectsVolume = .58;
  Scene? _stage;
  SharedPreferencesAsync? get _prefs => session.store;

  Future<void> start() async {
    try {
      musicVolume = (await _prefs?.getDouble('sound.music') ?? musicVolume)
          .clamp(0, 1);
      effectsVolume = (await _prefs?.getDouble('sound.fx') ?? effectsVolume)
          .clamp(0, 1);
      if (Platform.isAndroid) {
        final context = AudioContext(
          android: const AudioContextAndroid(
            audioFocus: AndroidAudioFocus.none,
          ),
        );
        await Future.wait(_effects.map((p) => p.setAudioContext(context)));
      }
    } catch (e) {
      debugPrint('音频初始化失败 $e');
    }
    if (_closed) return;
    current = this;
    session.addListener(_update);
    _update();
  }

  void _update() {
    if (_stage != session.scene || session.paused) _cancel();
    _stage = session.scene;
    scene.update(session, (cue, delay) {
      if (!_active || effectsVolume == 0) return;
      if (delay == 0) {
        effect(cue);
        return;
      }
      late final Timer timer;
      timer = Timer(Duration(milliseconds: delay), () {
        _pending.remove(timer);
        if (desktopTable &&
            cue == Cue.turn &&
            (session.scene != Scene.table ||
                !session.myMove ||
                session.covered ||
                session.autoPassing)) {
          return;
        }
        effect(cue);
      });
      _pending.add(timer);
    });
    _sync();
  }

  void _cancel() {
    for (final t in _pending) {
      t.cancel();
    }
    _pending.clear();
  }

  void foreground(bool active) {
    if (_active == active) return;
    _active = active;
    if (!active) {
      _cancel();
      _silence();
    }
    _sync();
  }

  void _silence() {
    for (final p in _effects) {
      unawaited(
        p.stop().catchError((Object e) {
          debugPrint('停止音效失败 $e');
        }),
      );
    }
  }

  Future<void> effect(Cue cue) async {
    if (!_active || _closed || effectsVolume <= 0) return;
    if (cue == Cue.tap || cue == Cue.pick || cue == Cue.drop) {
      if (_tap.elapsedMilliseconds < 45) return;
      _tap.reset();
    }
    final player = _effects[_index++ % _effects.length];
    if (!_busy.add(player)) return;
    try {
      await player.stop();
      if (_active && !_closed && effectsVolume > 0) {
        await player.play(
          AssetSource('audio/${cue.name}.wav'),
          volume: effectsVolume,
        );
        if (!_active || effectsVolume == 0) await player.stop();
      }
    } catch (e) {
      debugPrint('音效播放失败 $e');
    } finally {
      _busy.remove(player);
    }
  }

  void _sync() => _music.update(scene.music, musicVolume, active: _active);

  void volume(bool music, double value) {
    if (music) {
      musicVolume = value;
      _sync();
    } else {
      effectsVolume = value;
      if (value == 0) {
        _cancel();
        _silence();
      }
    }
  }

  Future<void> save() async {
    try {
      await _prefs?.setDouble('sound.music', musicVolume);
      await _prefs?.setDouble('sound.fx', effectsVolume);
    } catch (e) {
      debugPrint('音量保存失败 $e');
    }
  }

  Future<void> dispose() async {
    _closed = true;
    if (current == this) current = null;
    session.removeListener(_update);
    _cancel();
    await _music.dispose();
    for (final p in _effects) {
      await p.dispose();
    }
  }
}
