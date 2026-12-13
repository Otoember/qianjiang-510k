import '../players/computer.dart';
import '../network/wire.dart';

/// Seat offsets are relative to the host, so the next room can start at seat 1.
class SeatPreset {
  SeatPreset({this.fast = false, this.allow = true, List<Difficulty?>? levels})
    : levels = levels ?? List.filled(4, null);
  final bool fast, allow;
  final List<Difficulty?> levels;
  Json toJson() => {
    'levels': [for (final d in levels) d?.name],
    'fast': fast,
    'allow': allow,
  };
  factory SeatPreset.read(Json json) {
    final values = json['levels'] as List;
    if (values.length != 4 || values.first != null) {
      throw const FormatException();
    }
    return SeatPreset(
      fast: json['fast'],
      allow: json['allow'],
      levels: [
        for (final d in values) d == null ? null : Difficulty.values.byName(d),
      ],
    );
  }

  factory SeatPreset.fromRoom(
    List<String?> seats,
    String host,
    ComputerSeats ai,
    bool allow,
  ) {
    final start = seats.indexOf(host);
    return SeatPreset(
      fast: ai.fast,
      allow: allow,
      levels: [for (var i = 0; i < 4; i++) ai.levels[seats[(start + i) % 4]]],
    );
  }
}
