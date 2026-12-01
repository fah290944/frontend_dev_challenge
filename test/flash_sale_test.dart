import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rescu/feature/shared_widget/flash_sale_countdown.dart';
import 'package:rescu/repository/order_repo.dart';
import 'package:rescu/model/deal_model.dart';
import 'package:rescu/service/cart_service.dart';

import 'support/reservation_api.dart';

DealModel _deal(int id, {DateTime? expires}) => DealModel.fromJson({
      'id': id,
      'name': 'Deal $id',
      'quantityLeft': 3,
      'flashSaleEndsAt': expires?.toIso8601String(),
      'pickupWindow': {
        'start': '2026-12-02T05:00:00Z',
        'end': '2026-12-02T08:00:00Z',
      },
    });

void main() {
  test('formats hours, minutes, and seconds without showing 00:00 early', () {
    expect(flashSaleLabel(const Duration(hours: 2, minutes: 3, seconds: 4)),
        '02:03:04');
    expect(flashSaleLabel(const Duration(minutes: 12, seconds: 7)), '12:07');
    expect(flashSaleLabel(const Duration(milliseconds: 1)), '00:01');
    expect(flashSaleLabel(Duration.zero), 'Expired');
    expect(flashSaleLabel(const Duration(seconds: -1)), 'Expired');
  });

  test('cart rejects flash deals at or after the deadline', () async {
    final now = DateTime.utc(2026, 12, 2, 3);
    final cart = CartService(
      orderRepo: OrderRepo(api: ReservationApi(now: () => now)),
      now: () => now,
    );
    expect(cart.add(_deal(1, expires: now)), isFalse);
    expect(
        cart.add(_deal(2, expires: now.subtract(const Duration(seconds: 1)))),
        isFalse);
    expect(cart.add(_deal(3)), isTrue);
    expect(cart.items.single.deal.id, 3);
    expect(cart.itemCount.value, 1);
    await Future<void>.delayed(Duration.zero);
    cart.onClose();
  });

  testWidgets('cart removes due items and sends a notice at each deadline',
      (tester) async {
    var now = DateTime.utc(2026, 12, 2, 3);
    final notices = <List<int>>[];
    final cart = CartService(
      orderRepo: OrderRepo(api: ReservationApi(now: () => now)),
      now: () => now,
      onFlashDealsExpired: (deals) {
        notices.add(deals.map((deal) => deal.id).toList());
      },
    );
    addTearDown(cart.onClose);
    final first = _deal(1, expires: now.add(const Duration(seconds: 1)));
    final second = _deal(2, expires: now.add(const Duration(seconds: 2)));
    expect(cart.add(first), isTrue);
    await tester.pump();
    expect(cart.add(first), isTrue);
    expect(cart.add(second), isTrue);
    expect(cart.add(_deal(3)), isTrue);
    expect(cart.itemCount.value, 4);

    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(cart.items.map((item) => item.deal.id), [2, 3]);
    expect(cart.itemCount.value, 2);
    expect(notices, [
      [1]
    ]);

    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(cart.items.single.deal.id, 3);
    expect(cart.itemCount.value, 1);
    expect(notices, [
      [1],
      [2],
    ]);
    cart.onClose();
  });

  testWidgets('100 countdown labels update without rebuilding card content',
      (tester) async {
    var now = DateTime.utc(2026, 12, 2, 3);
    final deadline = now.add(const Duration(seconds: 2));
    final clock = FlashSaleClock(now: () => now);
    addTearDown(clock.dispose);
    var cardBuilds = 0;
    await tester.pumpWidget(MaterialApp(
      home: Material(
        child: Stack(
          children: List.generate(
            100,
            (index) => FlashSaleAvailability(
              endsAt: deadline,
              clock: clock,
              builder: (context, expired) {
                cardBuilds++;
                return InkWell(
                  onTap: expired ? null : () {},
                  child: DeadlineCountdown(endsAt: deadline, clock: clock),
                );
              },
            ),
          ),
        ),
      ),
    ));
    expect(find.text('00:02'), findsNWidgets(100));
    expect(cardBuilds, 100);

    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:01'), findsNWidgets(100));
    expect(cardBuilds, 100);

    now = deadline;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Expired'), findsNWidgets(100));
    expect(cardBuilds, 200);
    expect(
        tester
            .widgetList<InkWell>(find.byType(InkWell))
            .every((inkWell) => inkWell.onTap == null),
        isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
