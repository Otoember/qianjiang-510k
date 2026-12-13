/// Common ordered, message-oriented transport used by both LAN and WebRTC.
abstract interface class GamePipe {
  bool get open;
  int? get closeCode;
  Stream<dynamic> get messages;
  void add(String data);
  Future<void> close([int? code, String? reason]);
}
