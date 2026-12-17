import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/network/peer.dart';
import 'package:qianjiang_510k/network/room.dart';
import 'package:qianjiang_510k/network/server.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

const players = ['A', 'B', 'C', 'D'];
Future<void> until(bool Function() done) async {
  final sw = Stopwatch()..start();
  while (!done()) {
    if (sw.elapsed.inSeconds >= 6) fail('Timeout waiting for LAN state');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  late LanServer server;
  final peers = <String, LanPeer>{};
  final errors = <String>[];
  const addr = String.fromEnvironment('TEST_IP', defaultValue: '127.0.0.1');
  LanPeer device(String name, {String? token, String? code}) => LanPeer(
    name: name,
    address: name == 'A' ? '127.0.0.1' : addr,
    port: server.port,
    code: code ?? server.code,
    token: token,
    onState: (m) {
      if (m['view'] != null) Wire.view(m, Wire.rules(m['config']));
    },
    onStatus: errors.add,
  );
  Future<void> settle() async {
    await until(
      () => peers.values.every(
        (p) => p.current?['revision'] == server.room.revision,
      ),
    );
  }

  Future<void> command(String name, String op, [Json fields = const {}]) async {
    final old = server.room.revision;
    peers[name]!.send(op, fields);
    await until(() => server.room.revision > old);
    await settle();
  }

  GameView view(String name) {
    final m = peers[name]!.current!;
    return Wire.view(m, Wire.rules(m['config']));
  }

  setUp(() async {
    errors.clear();
    peers.clear();
    server = await LanServer.open(
      'A',
      html: 'table',
      random: Random(23),
      address: addr == '127.0.0.1'
          ? InternetAddress.loopbackIPv4
          : InternetAddress.anyIPv4,
    );
    for (final id in players) {
      final p = device(id, token: id == 'A' ? server.hostKey : null);
      peers[id] = p;
      await p.connect();
    }
    await settle();
  });
  tearDown(() async {
    for (final p in peers.values) {
      p.close();
    }
    await server.close();
  });
  Future<void> start() async {
    for (final p in peers.values) {
      p.send('ready', {'value': true});
    }
    await until(() => server.room.ready.length == 4);
    await settle();
    await command('A', 'start');
  }

  test('同队同时投票按连接身份结算，跨队不可见，撤回和拒绝后继续', () async {
    await start();
    final leader = view('A').turn!;
    final id = view(leader).ownHand.first.id;
    await command(leader, 'play', {
      'ids': [id],
    });
    final next = view('A').turn!;
    await command(next, 'pass');
    final turn = view('A').turn!;
    final turnNumber = server.room.turnNumber;
    await command('A', 'surrender', {'action': 'vote', 'player': 'B'});
    expect(view('A').surrenderOption, Surrender.withdraw);
    expect(view('C').surrenderOption, Surrender.accept);
    expect(view('B').surrenderOption, Surrender.vote);
    await command('C', 'surrender', {'action': 'accept', 'decline': true});
    await command('A', 'surrender', {'action': 'vote'});
    await command('A', 'surrender', {'action': 'withdraw'});
    expect(view('C').surrenderOption, Surrender.vote);
    expect(view('D').turn, turn);
    expect(server.room.turnNumber, turnNumber);
    peers['B']!.send('surrender', {'action': 'vote'});
    peers['D']!.send('surrender', {'action': 'vote'});
    await until(() => server.room.stage == 'result');
    await settle();
    for (final p in players) {
      final v = view(p);
      expect(v.surrendered, Team.b);
      expect(v.matchOutcome, Outcome.teamA);
      expect(v.moves, hasLength(2));
      expect(v.moves.last.cards, isEmpty);
      expect(v.moves.expand((m) => m.cards).single.id, id);
      expect(v.ownHand, isEmpty);
    }
  }, skip: !Platform.isWindows);

  test('自定义禁用与计分开关同步到四个座位，余牌分与累计一致', () async {
    final config = Wire.config(
      RuleConfig(
        countLeftovers: true,
        bonusEnabled: false,
        disabledBombs: {Bomb.joker},
        disabledPlays: {OptionalPlay.twoPairs},
        bombOrder: Bomb.values.reversed.toList(),
        pairOrder: Rank.values.reversed.toList(),
      ),
    );
    await command('A', 'config', {'config': config});
    await start();
    for (final id in players) {
      expect(Wire.config(view(id).rules), config);
    }
    final first = view('A').turn!;
    final other = Team.values[1 - players.indexOf(first) % 2];
    while (server.room.stage == 'table') {
      final id = view('A').turn!;
      final v = view(id);
      if (v.freeLead) {
        await command(id, 'play', {
          'ids': [v.ownHand.first.id],
        });
      } else {
        await command(id, 'pass');
      }
    }
    for (final id in players) {
      final v = view(id);
      expect(v.leftovers, hasLength(2));
      final expected = v.leftovers.values
          .expand((x) => x)
          .fold<int>(0, (a, c) => a + c.points);
      expect(expected, greaterThan(0));
      expect(v.scores[other]!.leftoverScore, expected);
      expect(v.cumulativeScores[other], expected);
    }
    expect(errors, isEmpty);
  });
  test('真实套接字四人两局，四份视图、出牌、过牌、累计及终局一致', () async {
    await command('A', 'config', {
      'config': Wire.config(
        RuleConfig(
          targetGames: 2,
          direction: Direction.counterclockwise,
          teamMode: TeamMode.random,
        ),
      ),
    });
    for (var game = 1; game <= 2; game++) {
      await start();
      final hands = {
        for (final id in players) id: view(id).ownHand.map((c) => c.id).toSet(),
      };
      expect(
        hands.values.expand((x) => x),
        unorderedEquals(List.generate(108, (i) => i)),
      );
      final initialSeats = view('A').seats;
      final seen = <String>{};
      var steps = 0;
      while (server.room.stage == 'table') {
        expect(++steps, lessThan(433));
        final turn = view('A').turn!;
        final v = view(turn);
        seen.add(turn);
        final options = suggestions(v);
        if (options.isEmpty || (!v.freeLead && steps % 3 == 0)) {
          await command(turn, 'pass');
        } else {
          final ids = options.first.map((c) => c.id).toList();
          await command(turn, 'play', {'ids': ids});
          hands[turn]!.removeAll(ids);
        }
        for (final id in players) {
          final state = view(id);
          expect(state.player, id);
          expect(state.seats, initialSeats);
          expect(state.remaining, view('A').remaining);
          expect(state.turn, view('A').turn);
          expect(state.pendingScore, view('A').pendingScore);
          expect(
            state.ownHand.map((c) => c.id),
            unorderedEquals(state.turn == null ? <int>[] : hands[id]!),
          );
          expect(peers[id]!.current!['ledger'], peers['A']!.current!['ledger']);
        }
      }
      expect(seen, unorderedEquals(players));
      expect(view('B').game, game);
      expect(view('C').gameOutcome, isNotNull);
      if (game == 1) await command('A', 'next');
    }
    expect(view('A').matchOutcome, isNotNull);
    expect(view('D').cumulativeScores, view('A').cumulativeScores);
    expect(errors, isEmpty);
  });
  test('断线立刻暂停，拒绝冒名，凭据恢复手牌与牌权', () async {
    await start();
    final id = view('A').turn!;
    await command(id, 'play', {
      'ids': [view(id).ownHand.first.id],
    });
    final prior = view('D');
    final token = peers.remove('D')!;
    token.close();
    await until(() => server.room.offline.contains('D'));
    await settle();
    expect(view('B').phase, Phase.paused);
    peers['A']!.send('pass');
    await until(() => errors.isNotEmpty);
    await expectLater(device('D').connect(), throwsA(isA<LanError>()));
    final p = device('D', token: token.token);
    peers['D'] = p;
    await p.connect();
    await until(() => server.room.offline.isEmpty);
    await settle();
    final restored = view('D');
    expect(restored.ownHand, prior.ownHand);
    expect(restored.turn, prior.turn);
    expect(restored.pendingScore, prior.pendingScore);
    expect(restored.phase, Phase.playing);
    await command(restored.turn!, 'pass');
  });
  test('错误口令、满员、非房主配置、伪造身份、重复和过期操作', () async {
    await expectLater(
      device('E', code: '000000').connect(),
      throwsA(isA<LanError>()),
    );
    await expectLater(device('E').connect(), throwsA(isA<LanError>()));
    peers['C']!.send('config', {
      'config': Wire.config(RuleConfig(sixBonus: 1)),
    });
    await until(() => errors.isNotEmpty);
    expect(server.room.rules.sixBonus, 100);
    await start();
    final id = view('A').turn!;
    final other = id == 'A' ? 'B' : 'A';
    final ids = [view(id).ownHand.first.id];
    peers[other]!.send('play', {'name': id, 'ids': ids, 'score': 9999});
    await until(() => errors.length == 2);
    expect(view('C').turn, id);
    final p = peers[id]!;
    p.send('play', {'ids': ids});
    p.send('play', {'ids': ids});
    await until(() => errors.length == 3);
    await settle();
    expect(view(id).ownHand, hasLength(26));
    expect(view(id).table, hasLength(1));
    expect(view(id).scores[Team.a]!.totalScore, 0);
  });
  test('两人同时离线，第一人重连后继续暂停，第二人恢复后方可继续', () async {
    await start();
    final first = view('A').turn!;
    await command(first, 'play', {
      'ids': [view(first).ownHand.first.id],
    });
    final before = view('B');
    for (final id in ['B', 'D']) {
      peers[id]!.background(true);
    }
    await until(() => server.room.offline.length == 2);
    peers['B']!.background(false);
    await until(
      () => server.room.offline.length == 1 && view('B').phase == Phase.paused,
    );
    expect(view('B').ownHand, before.ownHand);
    expect(view('B').pendingScore, before.pendingScore);
    expect(server.room.offline, {'D'});
    peers['D']!.background(false);
    await until(() => server.room.offline.isEmpty);
    await settle();
    expect(view('A').phase, Phase.playing);
    expect(view('B').turn, before.turn);
    await command(before.turn!, 'pass');
  });
  test('房主移出两席，WebSocket 真人与两名 AI 同局，重连沿用原身份', () async {
    for (final name in ['C', 'D']) {
      peers.remove(name);
      await command('A', 'remove', {'name': name});
    }
    final settings = {
      'levels': [null, null, 'normal', 'hard'],
      'fast': true,
      'allowJoin': false,
    };
    peers['B']!.send('admin', settings);
    await until(() => errors.isNotEmpty);
    expect(server.room.computers.levels, isEmpty);
    await command('A', 'admin', settings);
    expect(peers['B']!.current!['bots'], hasLength(2));
    await start();
    await command('A', 'pause');
    expect(view('B').phase, Phase.paused);
    final pausedTurn = server.room.turnNumber;
    final left = peers['B']!.current!['turnMs'];
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await command('A', 'resume');
    expect(view('B').phase, Phase.playing);
    expect(server.room.turnNumber, pausedTurn);
    expect(peers['B']!.current!['turnMs'], closeTo(left, 50));
    final saved = view('B').ownHand.toList();
    peers['B']!.background(true);
    await until(() => view('A').phase == Phase.paused);
    final revision = server.room.revision;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(server.room.revision, revision);
    peers['B']!.background(false);
    await until(() => server.room.offline.isEmpty);
    await settle();
    expect(view('B').ownHand, saved);
    var count = 0;
    while (server.room.stage == 'table' && count++ < 12) {
      final id = view('A').turn!;
      if (!peers.containsKey(id)) {
        final rev = server.room.revision;
        await until(() => server.room.revision > rev);
        await settle();
      } else {
        final v = view(id);
        await command(id, v.freeLead ? 'play' : 'pass', {
          'ids': [v.ownHand.first.id],
        });
      }
    }
    expect(
      view('A').remaining.entries
          .where((e) => !peers.containsKey(e.key) && e.value < 27),
      isNotEmpty,
    );
  });
  test('手机网页同源升级和重新发送相同序号', () async {
    final old = peers.remove('D')!;
    old.close();
    await until(() => server.room.offline.contains('D'));
    final socket = await WebSocket.connect(
      'ws://$addr:${server.port}/game',
      headers: {'Origin': 'http://$addr:${server.port}'},
    );
    addTearDown(socket.close);
    final messages = <Json>[];
    socket.listen((raw) => messages.add(jsonDecode(raw as String) as Json));
    socket.add(
      jsonEncode({
        'op': 'join',
        'name': 'D',
        'version': Wire.version,
        'code': server.code,
        'token': old.token,
      }),
    );
    await until(() => messages.length >= 2);
    expect(messages.last['sync'], true);
    socket.add(
      jsonEncode({'op': 'sync', 'revision': messages.last['revision']}),
    );
    await until(() => server.room.offline.isEmpty);
    final msg = jsonEncode({
      'op': 'ready',
      'epoch': 0,
      'value': true,
      'seq': 1,
    });
    socket
      ..add(msg)
      ..add(msg);
    await until(() => messages.any((m) => m['type'] == 'error'));
    expect(server.room.ready, {'D'});
  });
}
