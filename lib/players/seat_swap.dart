/// Names identify the two players. A reply belongs to one specific invitation.
class SeatSwap {
  const SeatSwap(this.from, this.to, this.id);
  final String from, to;
  final int id;

  bool involves(String name) => name == from || name == to;

  Map<String, dynamic> toJson() => {'from': from, 'to': to, 'id': id};
  factory SeatSwap.read(Map<String, dynamic> data) =>
      SeatSwap(data['from'], data['to'], data['id']);
}

void moveSeat(List<String?> seats, String name, int dest) {
  final old = seats.indexOf(name);
  seats[old] = seats[dest];
  seats[dest] = name;
}
