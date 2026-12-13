import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import '../deal_fixture.dart';

/// A participant has a permanently bound identity. Only the referee below
/// sees all four snapshots, and no move generator receives the referee.
final class LocalPlayer {
  LocalPlayer._(this.id, this._table);
  final String id;
  final LocalTable _table;

  GameView get view => _table.engine.viewFor(id);
  void ready([bool value = true]) =>
      _table._act(() => _table.engine.setReady(id, ready: value));
  void start() => _table._act(() => _table.engine.start(id));
  void pass() => _table._act(() => _table.engine.pass(id));
  void endMatch() => _table._act(() => _table.engine.endMatch(id));

  TablePlay play(List<int> ids) {
    final accepted = _table.engine.play(id, ids);
    expect(accepted.player, id);
    expect(accepted.cards.map((c) => c.id), unorderedEquals(ids));
    _table._verify(accepted);
    return accepted;
  }

  TablePlay first(int count) =>
      play(view.ownHand.take(count).map((c) => c.id).toList());
}

final class LocalTable {
  LocalTable({required Random random, RuleConfig? rules, String host = 'A'})
    : engine = GameEngine(
        host: host,
        players: players,
        random: random,
        rules: rules,
        clock: () => DateTime.utc(2026, 12, 12),
      ) {
    _verify();
  }
  final GameEngine engine;
  late final _players = {for (final id in players) id: LocalPlayer._(id, this)};
  LocalPlayer operator [](String id) => _players[id]!;
  LocalPlayer get current => this[engine.turn!];
  final _owners = <int, String>{};
  int _game = 0;
  int checks = 0;

  void _act(void Function() action) {
    action();
    _verify();
  }

  void open() {
    for (final p in _players.values) {
      p.ready();
    }
    this[engine.host].start();
  }

  void disconnect(String id) => _act(() => engine.disconnect(id));
  void resume(String id) => _act(() => engine.confirmResynced(id));

  void passAround() {
    for (
      var i = 0;
      i < 3 && engine.phase == Phase.playing && !current.view.freeLead;
      i++
    ) {
      current.pass();
    }
    if (engine.phase == Phase.playing) expect(current.view.freeLead, isTrue);
  }

  void shed({int keep = 0}) {
    final p = current;
    final tail = p.view.ownHand.skip(keep).toList().reversed;
    for (final card in tail) {
      p.play([card.id]);
      passAround();
    }
  }

  List<Object?> _public(GameView v) => [
    v.phase,
    v.game,
    v.trick,
    v.turn,
    v.freeLead,
    v.rules,
    v.seats,
    v.ready,
    v.offline,
    v.cumulativeScores,
    v.gameOutcome,
    v.matchOutcome,
    v.passed,
    v.finishOrder,
    v.remaining,
    v.pendingScore,
    for (final id in players) v.callFor(id),
    for (final p in v.table)
      [
        p.player,
        p.play.pattern,
        p.play.rank,
        p.play.groups,
        p.play.bomb,
        p.cards.map((c) => c.id).toList(),
      ],
    for (final s in v.scores.entries)
      (
        s.key,
        s.value.capturedScore,
        s.value.bombBonus,
        s.value.finishBonus,
        s.value.totalScore,
      ),
  ];

  List<Object?> _snapshot() => [
    for (final p in _players.values) [..._public(p.view), p.view.ownHand],
    engine.ledger,
    engine.history,
    engine.outcome,
  ];

  /// A rejection must leave every private view and every ledger unchanged.
  void reject(void Function() action, Violation why) {
    final before = _snapshot();
    expect(
      action,
      throwsA(isA<RuleViolation>().having((e) => e.reason, 'reason', why)),
    );
    expect(_snapshot(), before);
    _verify();
  }

  void _verify([TablePlay? accepted]) {
    checks++;
    final views = {for (final p in _players.values) p.id: p.view};
    final ref = views.values.first;
    final common = _public(ref);
    final observed = <int, String>{};
    for (final entry in views.entries) {
      final v = entry.value;
      expect(v.player, entry.key);
      if (v != ref) {
        expect(
          _public(v),
          common,
          reason: 'action $checks, player ${v.player}',
        );
      }
      expect(v.ownHand.length, ref.remaining[v.player]);
      for (final c in v.ownHand) {
        if (observed.containsKey(c.id)) {
          fail('Card ${c.id} occurred twice at action $checks');
        }
        observed[c.id] = v.player;
      }
    }
    if (ref.game != _game) {
      _game = ref.game;
      expect(observed.keys, unorderedEquals(List.generate(108, (i) => i)));
      expect(ref.remaining.values, everyElement(27));
      _owners
        ..clear()
        ..addAll(observed);
    }
    if (accepted != null) {
      for (final c in accepted.cards) {
        expect(_owners.remove(c.id), accepted.player);
      }
    }
    if (ref.phase == Phase.betweenGames || ref.phase == Phase.ended) {
      expect(observed, isEmpty);
    } else {
      expect(
        observed,
        _owners,
        reason: 'unexpected private hand change at $checks',
      );
    }
  }
}
