import 'dart:async';

import 'package:clock/clock.dart';

import '../qianjiang_510k.dart';

const playNoticeDuration = Duration(milliseconds: 1100);
const callNoticeDuration = Duration(milliseconds: 1500);
const lastPlayDuration = Duration(milliseconds: 1500);
const bonusNoticeDuration = Duration(milliseconds: 1600);
const scoreNoticeDuration = Duration(milliseconds: 1800);
const autoPassDuration = Duration(seconds: 5);

bool hasNoReply(GameView view) =>
    view.phase == Phase.playing &&
    view.turn == view.player &&
    view.table.isNotEmpty &&
    suggestions(view).isEmpty;

/// The first lead of a deal has no preceding score animation.
Duration computerWait(
  GameView view,
  Duration thinkTime, {
  bool bonus = false,
  TablePlay? lastPlay,
}) {
  final closed = view.freeLead && view.trick > 1;
  final played = view.table.lastOrNull;
  final warning =
      played != null &&
      view.passed.isEmpty &&
      view.callFor(played.player) != null;
  final finishing =
      closed &&
      lastPlay != null &&
      view.finishOrder.lastOrNull == lastPlay.player;
  final notices =
      (finishing ? lastPlayDuration : Duration.zero) +
      (closed ? scoreNoticeDuration : Duration.zero) +
      (bonus
          ? bonusNoticeDuration
          : warning
          ? callNoticeDuration
          : Duration.zero);
  // Even a five-second room must allow the AI to choose before the timeout.
  final deadline =
      Duration(seconds: view.rules.turnSeconds) -
      const Duration(milliseconds: 100);
  // Local games may expose the host's view during a bot turn. Use the
  // actual acting seat, preserving all award and last-card notices.
  final actor = view.seats.indexOf(view.turn ?? '');
  final followingPartner =
      actor >= 0 && played?.player == view.seats[actor ^ 2];
  final delay = followingPartner
      ? Duration(milliseconds: (thinkTime.inMilliseconds ~/ 2).clamp(0, 350))
      : thinkTime;
  return notices + delay > deadline ? deadline : notices + delay;
}

/// No strategy or hand search on timeout. Following a play always allows passing.
List<int>? timeoutMove(GameView view) {
  if (!view.freeLead) return null;
  final smallest = view.ownHand.reduce(
    (a, b) => a.rank.index <= b.rank.index ? a : b,
  );
  return [smallest.id];
}

/// Use monotonic time on devices and the test binding's clock in simulated games.
class TurnClock {
  final _watch = clock == const Clock() ? Stopwatch() : clock.stopwatch();
  Duration _limit = Duration.zero;
  Timer? _alarm;
  void Function()? _onTimeout;

  Duration get remaining => remainingFor(_limit);

  Duration remainingFor(Duration limit) {
    final left = limit - _watch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  bool get running => _watch.isRunning;

  // Remote displays have no alarm. Only the owner of the game can make a move.
  void reset(Duration limit, {void Function()? onTimeout}) {
    pause();
    _watch.reset();
    _limit = limit;
    _onTimeout = onTimeout;
  }

  void pause() {
    _watch.stop();
    _alarm?.cancel();
    _alarm = null;
  }

  void resume() {
    if (running) return;
    _watch.start();
    final callback = _onTimeout;
    if (callback != null) _alarm = Timer(remaining, callback);
  }
}
