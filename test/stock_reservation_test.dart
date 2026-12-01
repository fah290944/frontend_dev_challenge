import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:rescu/feature/cart/cart_controller.dart';
import 'package:rescu/feature/cart/cart_screen.dart';
import 'package:rescu/model/deal_model.dart';
import 'package:rescu/repository/order_repo.dart';
import 'package:rescu/service/api_exception.dart';
import 'package:rescu/service/cart_service.dart';

import 'support/reservation_api.dart';

DealModel _deal(int id, {DateTime? flashDeadline}) => DealModel.fromJson({
      'id': id,
      'name': 'Deal $id',
      'price': 50,
      'quantityLeft': 3,
      'flashSaleEndsAt': flashDeadline?.toIso8601String(),
      'pickupWindow': {
        'start': '2026-12-02T05:00:00Z',
        'end': '2026-12-02T08:00:00Z',
      },
    });

Future<void> _settleRequests() => Future<void>.delayed(Duration.zero);

void main() {
  test('add updates instantly, then confirms the backend hold', () async {
    final api = ReservationApi();
    final response = Completer<Map<String, dynamic>>();
    api.onReserve = (_, __) => response.future;
    final cart = CartService(orderRepo: OrderRepo(api: api));
    addTearDown(cart.onClose);

    expect(cart.add(_deal(1)), isTrue);
    expect(cart.items.single.quantity, 1);
    expect(cart.total, 50);
    expect(cart.hasPendingReservations, isTrue);
    expect(cart.beginCheckout(), isNull);
    expect(cart.add(_deal(1)), isFalse);
    expect(api.requested, [1]);

    response.complete(api.hold(1, 1));
    await _settleRequests();
    expect(cart.hasPendingReservations, isFalse);
    expect(cart.items.single.reservations.single.id, 'hold-1');
    expect(cart.itemCount.value, 1);
  });

  test('409 rolls back the optimistic unit and preserves existing holds',
      () async {
    final api = ReservationApi();
    final notices = <String>[];
    final cart = CartService(
      orderRepo: OrderRepo(api: api),
      onReservationNotice: notices.add,
    );
    addTearDown(cart.onClose);
    cart.add(_deal(1));
    await _settleRequests();
    api.onReserve =
        (_, __) async => throw const ApiException('409', statusCode: 409);
    expect(cart.add(_deal(1)), isTrue);
    expect(cart.add(_deal(2)), isTrue);
    expect(cart.itemCount.value, 3);
    await _settleRequests();
    expect(cart.itemCount.value, 1);
    expect(cart.items.single.reservations.single.id, 'hold-1');
    expect(notices, hasLength(2));
    expect(notices.first, contains('Stock changed'));
    expect(api.released, isEmpty);
  });

  test('decrement releases one unit and removing a line releases the rest',
      () async {
    final api = ReservationApi();
    final cart = CartService(orderRepo: OrderRepo(api: api));
    addTearDown(cart.onClose);
    cart.add(_deal(1));
    await _settleRequests();
    cart.add(_deal(1));
    await _settleRequests();
    cart.decrement(1);
    expect(cart.items.single.quantity, 1);
    expect(api.released, ['hold-2']);
    cart.remove(1);
    expect(cart.items, isEmpty);
    expect(api.released, ['hold-2', 'hold-1']);
  });

  test('a late confirmation cannot restore a removed line', () async {
    final api = ReservationApi();
    final stale = Completer<Map<String, dynamic>>();
    final fresh = Completer<Map<String, dynamic>>();
    final cart = CartService(orderRepo: OrderRepo(api: api));
    addTearDown(cart.onClose);
    api.onReserve = (_, __) => stale.future;
    cart.add(_deal(1));
    cart.remove(1);
    api.onReserve = (_, __) => fresh.future;
    cart.add(_deal(1));

    stale.complete(api.hold(1, 1));
    await _settleRequests();
    expect(cart.items.single.isReserving, isTrue);
    expect(api.released, ['hold-1']);
    fresh.complete(api.hold(1, 1));
    await _settleRequests();
    expect(cart.items.single.reservations.single.id, 'hold-2');
  });

  test('checkout locks the bag and submits a reservation ID for every unit',
      () async {
    final api = ReservationApi();
    final repo = OrderRepo(api: api);
    final cart = CartService(orderRepo: repo);
    addTearDown(cart.onClose);
    cart.add(_deal(1));
    await _settleRequests();
    cart.add(_deal(1));
    await _settleRequests();
    final snapshot = cart.beginCheckout()!;
    expect(cart.add(_deal(2)), isFalse);
    cart.decrement(1);
    cart.remove(1);
    expect(cart.items.single.quantity, 2);
    await repo.checkout(snapshot);
    expect(api.submitted, [
      {'dealId': 1, 'quantity': 1, 'reservationId': 'hold-1'},
      {'dealId': 1, 'quantity': 1, 'reservationId': 'hold-2'},
    ]);
    cart.endCheckout(discardSubmittedHolds: true);
    expect(cart.items, isEmpty);
    expect(cart.isCheckingOut.value, isFalse);
    expect(api.released, ['hold-1', 'hold-2']);
  });

  testWidgets('only due units expire and the next deadline stays active',
      (tester) async {
    var now = DateTime.utc(2026, 12, 2);
    final api = ReservationApi(now: () => now);
    final notices = <String>[];
    final cart = CartService(
      orderRepo: OrderRepo(api: api),
      now: () => now,
      onReservationNotice: notices.add,
    );
    cart.add(_deal(1));
    await tester.pump();
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    cart.add(_deal(1));
    await tester.pump();
    now = now.add(const Duration(minutes: 4));
    await tester.pump(const Duration(minutes: 4));
    expect(cart.items.single.quantity, 1);
    expect(cart.items.single.reservations.single.id, 'hold-2');
    expect(notices.single, contains('expired'));
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(cart.items, isEmpty);
    expect(api.released, ['hold-1', 'hold-2']);
    cart.onClose();
  });

  testWidgets('410 during checkout clears holds and asks the user to re-add',
      (tester) async {
    var now = DateTime.now();
    final api = ReservationApi(now: () => now);
    final result = Completer<Map<String, dynamic>>();
    api.onCheckout = () => result.future;
    final repo = OrderRepo(api: api);
    final notices = <String>[];
    final cart = CartService(
      orderRepo: repo,
      now: () => now,
      onReservationNotice: notices.add,
    );
    final controller =
        Get.put(CartController(cartService: cart, orderRepo: repo));
    addTearDown(() => Get.reset());
    cart.add(_deal(1));
    await tester.pumpWidget(const GetMaterialApp(home: CartScreen()));
    await tester.pump();
    expect(find.textContaining('Hold expires in '), findsOneWidget);
    final checkout = controller.checkout();
    now = now.add(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 5));
    expect(cart.items, hasLength(1));
    expect(api.released, isEmpty);
    result.completeError(const ApiException('expired', statusCode: 410));
    await checkout;
    await tester.pump();
    expect(find.text('Your bag is empty'), findsOneWidget);
    expect(find.textContaining('Add your items again'), findsOneWidget);
    expect(cart.isCheckingOut.value, isFalse);
    expect(notices, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    cart.onClose();
  });
}
