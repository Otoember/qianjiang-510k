import 'dart:io';

import 'discovery.dart';
import 'room.dart';
import 'signaling.dart';

/// Accept the same invitation in the native app, a copied message or a browser.
class Invitation {
  const Invitation(this.code, {this.remote, this.ip, this.port});
  final String code;
  final String? remote, ip;
  final int? port;
  static Future<Invitation> parse(String value) async {
    final input = value.trim();
    if (input.isEmpty) throw const LanError('请输入房间号，或粘贴好友发来的邀请');
    final remote = RegExp(r'QJ1\.[0-9]{6}\.[A-Za-z0-9_-]{43}(?![A-Za-z0-9_-])')
        .firstMatch(input)?[0];
    if (remote != null) {
      final room = await Rendezvous.guest(remote);
      return Invitation(room.code, remote: remote);
    }
    if (input.contains('QJ1.')) throw const LanError('请粘贴房主发来的完整邀请码');
    final six = RegExp(r'^\d{6}$');
    if (six.hasMatch(input)) return Invitation(input);
    final address = RegExp(
      r'^(?:http://)?([0-9.]+):([0-9]{1,5})(?:/?#|\s+)(\d{6})$',
    ).firstMatch(input);
    if (address != null) {
      final ip = InternetAddress.tryParse(address[1]!);
      final port = int.parse(address[2]!);
      if (ip != null && Discovery.local(ip) && port > 0 && port <= 65535) {
        return Invitation(address[3]!, ip: ip.address, port: port);
      }
    }
    throw const LanError('请检查六位房间号，或复制完整的邀请链接');
  }
}
