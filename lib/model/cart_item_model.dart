import 'deal_model.dart';
import 'reservation_model.dart';

class CartItemModel {
  final DealModel deal;
  final List<ReservationModel> reservations;
  bool isReserving = false;

  CartItemModel({
    required this.deal,
    Iterable<ReservationModel> reservations = const [],
  }) : reservations = reservations.toList();

  int get quantity => reservations.length + (isReserving ? 1 : 0);

  DateTime? get reservationExpiresAt {
    DateTime? earliest;
    for (final reservation in reservations) {
      final end = reservation.expiresAt;
      if (earliest == null || end.isBefore(earliest)) earliest = end;
    }
    return earliest;
  }

  num get lineTotal => deal.price * quantity;
}
