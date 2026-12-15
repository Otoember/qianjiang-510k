import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/audio/game_audio.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'ui_test.dart' show mount, press;

class _FakeAudio implements GameAudio {
  @override
  final scene = SoundScene();
  @override
  double musicVolume = .26;
  @override
  double effectsVolume = .58;
  @override
  void volume(bool music, double value) {
    if (music) {
      musicVolume = value;
    } else {
      effectsVolume = value;
    }
  }

  @override
  Future<void> effect(Cue cue) async {}
  @override
  Future<void> save() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('每个音频事件都能找到有效资源', () {
    for (final m in Music.values) {
      expect(
        File('assets/audio/${m.name}.mp3').lengthSync(),
        greaterThan(100000),
      );
    }
    for (final e in Cue.values) {
      final data = File('assets/audio/${e.name}.wav').readAsBytesSync();
      expect(String.fromCharCodes(data.take(4)), 'RIFF');
      expect(data.skip(44).any((x) => x != 0), isTrue);
    }
  });
  test('整局音乐切换，遮盖、揭牌及重复刷新不会重复触发出牌声', () {
    final s = LocalSession(random: Random(12));
    final audio = SoundScene();
    final heard = <Cue>[];
    final tracks = <Music?>{};
    void sync() {
      audio.update(s, (cue, delay) => heard.add(cue));
      tracks.add(audio.music);
      audio.update(s, (cue, delay) => fail('重复提示 $cue'));
    }

    s.addListener(sync);
    sync();
    s.create();
    s.toggleReady();
    for (var i = 1; i < 4; i++) {
      s.join(i, '玩家$i');
      s.toggleReady();
    }
    s.start();
    expect(s.scene, Scene.table);
    var played = 0;
    for (var step = 0; step < 450 && s.scene == Scene.table; step++) {
      s.cover(false);
      if (s.view.freeLead) {
        s.act([s.view.ownHand.first.id]);
        played++;
      } else {
        s.act(null);
      }
    }
    expect(s.scene, Scene.result);
    expect(tracks, containsAll([...Music.values, null]));
    expect(heard.where((x) => x == Cue.card), hasLength(played));
    expect(heard.where((x) => x == Cue.deal), hasLength(1));
    expect(heard.where((x) => x == Cue.draw), hasLength(1));
    expect(
      heard,
      containsAll([
        Cue.ready,
        Cue.single,
        Cue.double,
        Cue.sweep,
        Cue.pass,
        Cue.finish,
      ]),
    );
    s.dispose();
  });
  testWidgets('小屏横向个人设置可分别关闭音乐和音效', (t) async {
    final audio = _FakeAudio();
    GameAudio.current = audio;
    addTearDown(() => GameAudio.current = null);
    final s = LocalSession();
    await mount(t, s, const Size(568, 320));
    await press(t, '设置');
    await press(t, '声音');
    expect(find.text('音乐与音效'), findsOneWidget);
    await t.tap(find.byTooltip('静音').first);
    await t.pumpAndSettle();
    expect(audio.musicVolume, 0);
    expect(audio.effectsVolume, .58);
    await t.tap(find.byTooltip('静音'));
    await t.pumpAndSettle();
    expect(audio.effectsVolume, 0);
    s.dispose();
  });
}
