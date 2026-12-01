import 'package:rescu/service/fake_api_service.dart';

class ReservationApi extends FakeApiService {
  ReservationApi({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final released = <String>[];
  final requested = <int>[];
  List<Map<String, dynamic>>? submitted;
  Future<Map<String, dynamic>> Function(int, int)? onReserve;
  Future<Map<String, dynamic>> Function()? onCheckout;
  int _nextId = 0;

  Map<String, dynamic> hold(int dealId, int quantity) => {
        'id': 'hold-${++_nextId}',
        'dealId': dealId,
        'quantity': quantity,
        'expiresAt': _now().add(const Duration(minutes: 5)).toIso8601String(),
      };

  @override
  Future<Map<String, dynamic>> reserveDeal(int dealId,
      {int quantity = 1}) async {
    requested.add(dealId);
    final reserve = onReserve;
    return reserve == null
        ? hold(dealId, quantity)
        : await reserve(dealId, quantity);
  }

  @override
  Future<void> releaseReservation(String reservationId) async {
    released.add(reservationId);
  }

  @override
  Future<Map<String, dynamic>> checkout(
    List<Map<String, dynamic>> items,
  ) async {
    submitted = items;
    final checkout = onCheckout;
    if (checkout != null) return checkout();
    return {
      'id': 123,
      'pickupStart': _now().toIso8601String(),
      'pickupEnd': _now().add(const Duration(hours: 1)).toIso8601String(),
    };
  }
}
