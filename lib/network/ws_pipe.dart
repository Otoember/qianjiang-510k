import 'dart:io';

import 'pipe.dart';

class WsPipe implements GamePipe {
  WsPipe(this.socket) {
    socket.pingInterval = const Duration(seconds: 4);
  }
  final WebSocket socket;
  @override
  bool get open => socket.readyState == WebSocket.open;
  @override
  int? get closeCode => socket.closeCode;
  @override
  Stream<dynamic> get messages => socket;
  @override
  void add(String data) => socket.add(data);
  @override
  Future<void> close([int? code, String? reason]) async {
    await socket.close(code, reason);
  }
}
