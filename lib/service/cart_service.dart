import 'dart:async';

import 'package:get/get.dart';

import '../model/cart_item_model.dart';
import '../model/deal_model.dart';
import '../model/reservation_model.dart';
import '../repository/order_repo.dart';
import '../util/log_service.dart';
import 'api_exception.dart';

/// App-wide bag and the stock holds backing it.
class CartService extends GetxService {
  CartService({
    required this.orderRepo,
    DateTime Function()? now,
    this.onFlashDealsExpired,
    this.onReservationNotice,
  }) : _now = now ?? DateTime.now;

  final OrderRepo orderRepo;
  final DateTime Function() _now;
  final void Function(List<DealModel>)? onFlashDealsExpired;
  final void Function(String)? onReservationNotice;
  Timer? _expiryTimer;
  bool _closed = false;

  final items = <CartItemModel>[].obs;
  final itemCount = 0.obs;
  final isCheckingOut = false.obs;

  bool get hasPendingReservations => items.any((item) => item.isReserving);
  bool isReserving(int dealId) =>
      items.any((item) => item.deal.id == dealId && item.isReserving);
  num get total => items.fold(0, (sum, item) => sum + item.lineTotal);

  bool add(DealModel deal) {
    if (_closed || isCheckingOut.value) return false;
    _removeExpired();
    if (deal.flashSaleExpiredAt(_now())) return false;
    final existing = items.firstWhereOrNull((item) => item.deal.id == deal.id);
    if (existing?.isReserving == true ||
        (existing?.quantity ?? 0) >= deal.quantityLeft) {
      return false;
    }

    final item = existing ?? CartItemModel(deal: deal);
    item.isReserving = true;
    if (existing == null) items.add(item);
    _publish();
    unawaited(_reserve(item));
    return true;
  }

  Future<void> _reserve(CartItemModel item) async {
    final ReservationModel reservation;
    try {
      reservation = await orderRepo.reserve(item.deal.id);
    } catch (error) {
      LogService.error('reserving deal ${item.deal.id} failed', error);
      if (_closed || !items.contains(item)) return;
      final message = error is ApiException && error.statusCode == 409
          ? 'Stock changed before we could hold ${item.deal.name}. Try again.'
          : 'Could not hold ${item.deal.name}. Please try again.';
      _rollback(item, message);
      return;
    }

    if (_closed ||
        !items.contains(item) ||
        item.deal.flashSaleExpiredAt(_now()) ||
        reservation.isExpiredAt(_now())) {
      unawaited(_release(reservation));
      if (!_closed && items.contains(item)) {
        _removeExpired();
        if (items.contains(item)) {
          _rollback(item,
              'The hold for ${item.deal.name} expired. Try adding it again.');
        }
      }
      return;
    }
    item.reservations.add(reservation);
    item.isReserving = false;
    _publish();
  }

  void _rollback(CartItemModel item, String message) {
    item.isReserving = false;
    if (item.reservations.isEmpty) items.remove(item);
    _publish();
    onReservationNotice?.call(message);
  }

  void decrement(int dealId) {
    if (isCheckingOut.value) return;
    final item = items.firstWhereOrNull((item) => item.deal.id == dealId);
    if (item == null) return;
    if (item.reservations.isNotEmpty) {
      unawaited(_release(item.reservations.removeLast()));
    } else {
      // Removing a pending line invalidates its request; a late hold is released.
      items.remove(item);
    }
    if (item.quantity == 0) items.remove(item);
    _publish();
  }

  void remove(int dealId) {
    if (isCheckingOut.value) return;
    final item = items.firstWhereOrNull((item) => item.deal.id == dealId);
    if (item == null) return;
    _removeLine(item);
    _publish();
  }

  List<CartItemModel>? beginCheckout() {
    if (_closed || isCheckingOut.value) return null;
    _removeExpired();
    if (items.isEmpty || hasPendingReservations) return null;
    final snapshot = [
      for (final item in items)
        CartItemModel(deal: item.deal, reservations: item.reservations),
    ];
    isCheckingOut.value = true;
    _expiryTimer?.cancel();
    return snapshot;
  }

  void endCheckout({required bool discardSubmittedHolds}) {
    if (discardSubmittedHolds) {
      for (final item in items.toList()) {
        _removeLine(item);
      }
    }
    isCheckingOut.value = false;
    if (discardSubmittedHolds) {
      _publish();
    } else {
      _removeExpired();
    }
  }

  void _removeLine(CartItemModel item) {
    items.remove(item);
    for (final reservation in item.reservations) {
      unawaited(_release(reservation));
    }
  }

  Future<void> _release(ReservationModel reservation) async {
    try {
      await orderRepo.releaseReservation(reservation.id);
    } catch (error) {
      // A failed release still expires server-side at its original deadline.
      LogService.error('releasing reservation ${reservation.id} failed', error);
    }
  }

  void _removeExpired() {
    if (_closed || isCheckingOut.value) return;
    final now = _now();
    final expiredFlashDeals = <DealModel>[];
    var expiredHolds = false;
    for (final item in items.toList()) {
      if (item.deal.flashSaleExpiredAt(now)) {
        expiredFlashDeals.add(item.deal);
        _removeLine(item);
        continue;
      }
      item.reservations.removeWhere((reservation) {
        if (!reservation.isExpiredAt(now)) return false;
        expiredHolds = true;
        unawaited(_release(reservation));
        return true;
      });
      if (item.quantity == 0) items.remove(item);
    }
    if (expiredFlashDeals.isNotEmpty || expiredHolds) {
      _publish();
    } else {
      _scheduleExpiry();
    }
    if (expiredFlashDeals.isNotEmpty) {
      onFlashDealsExpired?.call(expiredFlashDeals);
    }
    if (expiredHolds) {
      onReservationNotice?.call(
        'Your stock hold expired. Add the removed items again to reserve them.',
      );
    }
  }

  void _publish() {
    items.refresh();
    itemCount.value = items.fold(0, (sum, item) => sum + item.quantity);
    _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (_closed || isCheckingOut.value) return;
    DateTime? next;
    for (final item in items) {
      for (final end in [
        item.deal.flashSaleEndsAt,
        item.reservationExpiresAt
      ]) {
        if (end != null && (next == null || end.isBefore(next))) next = end;
      }
    }
    if (next == null) return;
    const minimumDelay = Duration(milliseconds: 1);
    final remaining = next.difference(_now());
    _expiryTimer = Timer(
      remaining < minimumDelay ? minimumDelay : remaining,
      _removeExpired,
    );
  }

  @override
  void onClose() {
    _closed = true;
    _expiryTimer?.cancel();
    super.onClose();
  }
}
