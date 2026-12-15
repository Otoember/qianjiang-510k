import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/audio/music_mixer.dart';

class TestTrack implements AudioPlayer {
  double gain = 0;
  final edges = <double>[];
  ReleaseMode? loopMode;
  bool playing = false;
  int starts = 0;
  String path = '';
  Completer<void>? loading;
  @override
  Future<void> setReleaseMode(ReleaseMode mode) async {
    loopMode = mode;
  }

  @override
  Future<void> setSource(Source source) async {
    path = (source as AssetSource).path;
    await loading?.future;
  }

  @override
  Future<void> setVolume(double level) async {
    gain = level;
  }

  @override
  Future<void> resume() async {
    edges.add(gain);
    playing = true;
    starts++;
  }

  @override
  Future<void> pause() async {
    edges.add(gain);
    playing = false;
  }

  @override
  Future<void> dispose() async {
    playing = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const step = Duration(milliseconds: 20);
  late MusicMixer mixer;
  late List<TestTrack> tracks;
  Future<void> start(WidgetTester t) async {
    tracks = [];
    mixer = MusicMixer(
      createPlayer: () {
        final p = TestTrack();
        tracks.add(p);
        return p;
      },
    );
    mixer.update(Music.lake, .6);
    await t.pump();
    await t.pump(const Duration(milliseconds: 1200));
    expect(tracks.single.gain, .6);
  }

  testWidgets('新曲未就绪时旧曲继续，交叠平滑且总功率稳定', (t) async {
    await start(t);
    final first = tracks.single;
    mixer.update(Music.lantern, .6);
    final next = tracks.last;
    next.loading = Completer<void>();
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(first.gain, .6);
    expect(next.starts, 0);
    next.loading!.complete();
    await t.pump();
    expect(next.path, 'audio/lantern.mp3');
    var previous = .6;
    for (int i = 1; i <= 84; i++) {
      await t.pump(step);
      expect(first.gain, inInclusiveRange(previous - .02, previous));
      expect(
        first.gain * first.gain + next.gain * next.gain,
        closeTo(.36, .00001),
      );
      if (i == 41) {
        expect(next.gain, closeTo(.424, .015));
        expect(first.playing && next.playing, isTrue);
      }
      previous = first.gain;
    }
    expect(first.playing, isFalse);
    expect(next.gain, .6);
    expect(first.edges, [0, 0]);
    expect(next.edges, [0]);
    expect(next.loopMode, ReleaseMode.loop);
    await mixer.dispose();
  });
  testWidgets('快速切回大厅时从中途音量反向过渡，拖动音量不会重新播放', (t) async {
    await start(t);
    mixer.update(Music.lantern, .6);
    await t.pump();
    await t.pump(const Duration(milliseconds: 800));
    final gain = tracks.first.gain;
    expect(gain, inInclusiveRange(.38, .5));
    mixer.update(Music.lake, .6);
    await t.pump(step);
    expect(tracks.first.gain, closeTo(gain, .001));
    mixer.update(Music.lake, .3);
    await t.pump(step);
    expect(tracks.first.gain, closeTo(gain / 2, .005));
    await t.pump(const Duration(seconds: 2));
    expect(tracks.first.gain, .3);
    expect(tracks.first.starts, 1);
    expect(tracks.last.playing, isFalse);
    await mixer.dispose();
  });
  testWidgets('后台和静音及时停播，过期加载不会抢回声音', (t) async {
    await start(t);
    mixer.update(Music.river, .6);
    final stale = tracks.last;
    stale.loading = Completer<void>();
    await t.pump();
    mixer.update(Music.river, .6, active: false);
    await t.pump(step);
    expect(tracks.first.playing, isFalse);
    mixer.update(Music.race, .6);
    await t.pump();
    stale.loading!.complete();
    await t.pump(const Duration(milliseconds: 600));
    expect(stale.starts, 0);
    expect(tracks.last.gain, greaterThan(0));
    mixer.update(Music.race, 0);
    await t.pump(step);
    expect(tracks.any((p) => p.playing), isFalse);
    await mixer.dispose();
  });
  testWidgets('结算留出尾音，在胜负提示前收完', (t) async {
    await start(t);
    mixer.update(null, .6);
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    expect(tracks.single.gain, inInclusiveRange(.36, .5));
    await t.pump(const Duration(milliseconds: 530));
    expect(tracks.single.playing, isFalse);
    await mixer.dispose();
  });
}
