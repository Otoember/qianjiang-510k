import 'dart:convert';

/// Built-ins are tiny string IDs. Photos are re-encoded square thumbnails.
abstract final class Avatar {
  static const names = [
    '小狐',
    '团团',
    '白兔',
    '小虎',
    '黑猫',
    '小熊',
    '企鹅',
    '青蛙',
    '花猫',
    '考拉',
    '小猪',
    '小鸡',
  ];
  static const prefix = 'data:image/png;base64,';
  static const size = 64;
  static String? checked(Object? raw) {
    if (raw == null) return null;
    if (raw is! String || raw.length > 25000) throw const FormatException();
    if (RegExp(r'^(?:[0-9]|1[01])$').hasMatch(raw)) return raw;
    if (!raw.startsWith(prefix)) throw const FormatException();
    final data = base64Decode(raw.substring(prefix.length));
    if (data.length < 45 ||
        base64.encode(data.sublist(0, 16)) != 'iVBORw0KGgoAAAANSUhEUg==' ||
        data.buffer.asByteData().getUint32(16) != size ||
        data.buffer.asByteData().getUint32(20) != size) {
      throw const FormatException();
    }
    return raw;
  }

  static String available(Iterable<String> used, int seed) {
    for (var offset = 0; offset < names.length; offset++) {
      final id = '${(seed + offset) % names.length}';
      if (!used.contains(id)) return id;
    }
    return '0';
  }

  static void update(Map<String, String> avatars, List<String?> seats) {
    avatars.removeWhere((id, _) => !seats.contains(id));
    for (final (i, id) in seats.indexed) {
      if (id == null) continue;
      avatars[id] ??= available(avatars.values, i);
    }
  }
}
