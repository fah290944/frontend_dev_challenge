import 'dart:async';

import 'package:get/get.dart';

import '../model/cart_item_model.dart';
import '../model/deal_model.dart';
import '../util/log_service.dart';

/// App-wide cart. Lives for the whole session.
///
/// NOTE: the starter cart is purely local — it does not reserve stock on the
/// backend. See the "Reservations" feature task in PROBLEM.md.
class CartService extends GetxService {
  CartService({
    DateTime Function()? now,
    this.onFlashDealsExpired,
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final void Function(List<DealModel>)? onFlashDealsExpired;
  Timer? _expiryTimer;

  final items = <CartItemModel>[].obs;
  final itemCount = 0.obs;

  bool add(DealModel deal) {
    removeExpiredFlashDeals();
    if (deal.flashSaleExpiredAt(_now())) return false;
    final existing = items.firstWhereOrNull((i) => i.deal.id == deal.id);
    if (existing != null) {
      if (existing.quantity >= deal.quantityLeft) {
        LogService.log('cart: cannot add more of deal ${deal.id}');
        return false;
      }
      existing.quantity++;
      items.refresh();
    } else {
      items.add(CartItemModel(deal: deal));
    }
    _recount();
    _scheduleExpiry();
    return true;
  }

  void decrement(int dealId) {
    final existing = items.firstWhereOrNull((i) => i.deal.id == dealId);
    if (existing == null) return;
    existing.quantity--;
    if (existing.quantity <= 0) {
      items.removeWhere((i) => i.deal.id == dealId);
    } else {
      items.refresh();
    }
    _recount();
    _scheduleExpiry();
  }

  void remove(int dealId) {
    items.removeWhere((i) => i.deal.id == dealId);
    _recount();
    _scheduleExpiry();
  }

  void clear() {
    items.clear();
    _recount();
    _scheduleExpiry();
  }

  void removeExpiredFlashDeals() {
    final now = _now();
    final expired = items
        .where((item) => item.deal.flashSaleExpiredAt(now))
        .map((item) => item.deal)
        .toList();
    if (expired.isNotEmpty) {
      items.removeWhere((item) => item.deal.flashSaleExpiredAt(now));
      _recount();
    }
    _scheduleExpiry();
    if (expired.isNotEmpty) onFlashDealsExpired?.call(expired);
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    DateTime? next;
    for (final item in items) {
      final end = item.deal.flashSaleEndsAt;
      if (end != null && (next == null || end.isBefore(next))) next = end;
    }
    if (next == null) return;
    final remaining = next.difference(_now());
    _expiryTimer = Timer(
      remaining < const Duration(milliseconds: 1)
          ? const Duration(milliseconds: 1)
          : remaining,
      removeExpiredFlashDeals,
    );
  }

  @override
  void onClose() {
    _expiryTimer?.cancel();
    super.onClose();
  }

  num get total => items.fold(0, (sum, i) => sum + i.lineTotal);

  void _recount() {
    itemCount.value = items.fold(0, (sum, i) => sum + i.quantity);
  }
}
