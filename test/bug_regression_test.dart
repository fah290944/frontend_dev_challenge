import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:rescu/feature/deal/deal_details_controller.dart';
import 'package:rescu/feature/home/home_controller.dart';
import 'package:rescu/feature/home/home_screen.dart';
import 'package:rescu/feature/order/widget/pickup_countdown.dart';
import 'package:rescu/feature/search/search_deals_controller.dart';
import 'package:rescu/feature/shared_widget/deal_card.dart';
import 'package:rescu/main.dart';
import 'package:rescu/model/deal_model.dart';
import 'package:rescu/model/paged_response_model.dart';
import 'package:rescu/model/pickup_window_model.dart';
import 'package:rescu/repository/deal_repo.dart';
import 'package:rescu/repository/order_repo.dart';
import 'package:rescu/routes/routes.dart';
import 'package:rescu/service/analytics_service.dart';
import 'package:rescu/service/cart_service.dart';
import 'package:rescu/service/fake_api_service.dart';

import 'support/reservation_api.dart';

CartService _cart() => CartService(orderRepo: OrderRepo(api: ReservationApi()));

class _DealRepo extends DealRepo {
  _DealRepo() : super(api: FakeApiService());

  final searches = <String, Completer<List<DealModel>>>{};
  final pages = <int, List<Completer<PagedResponseModel<DealModel>>>>{};
  final requestedIds = <int>[];
  Future<DealModel> Function(int) details = (id) async => _deal(id);

  @override
  Future<List<DealModel>> search(String query) =>
      (searches[query] = Completer<List<DealModel>>()).future;

  @override
  Future<PagedResponseModel<DealModel>> fetchDeals({int page = 1}) {
    final request = Completer<PagedResponseModel<DealModel>>();
    pages.putIfAbsent(page, () => []).add(request);
    return request.future;
  }

  @override
  Future<List<DealModel>> fetchFlashDeals() async => [];

  @override
  Future<DealModel> fetchById(int id) {
    requestedIds.add(id);
    return details(id);
  }
}

DealModel _deal(int id, {int quantity = 3}) => DealModel.fromJson({
      'id': id,
      'name': 'Deal $id',
      'quantityLeft': quantity,
      'imageUrl': 'https://example.invalid/$id.jpg',
      'pickupWindow': {
        'start': '2026-01-31T23:00:00Z',
        'end': '2026-02-01T02:30:00Z',
      },
    });

PagedResponseModel<DealModel> _page(int page, List<int> ids) =>
    PagedResponseModel(
      items: ids.map((id) => _deal(id)).toList(),
      page: page,
      totalPages: 3,
    );

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  test('RES-101 only the current query can change results or loading',
      () async {
    final repo = _DealRepo();
    final controller = SearchDealsController(dealRepo: repo);
    final older = controller.onQueryChanged('su');
    final latest = controller.onQueryChanged('sushi');
    repo.searches['sushi']!.complete([_deal(2)]);
    await latest;
    repo.searches['su']!.complete([_deal(1)]);
    await older;
    expect(controller.results.map((deal) => deal.id), [2]);
    expect(controller.isLoading.value, isFalse);

    final pending = controller.onQueryChanged('cake');
    await controller.onQueryChanged(' ');
    repo.searches['cake']!.complete([_deal(3)]);
    await pending;
    expect(controller.results, isEmpty);
    expect(controller.hasSearched.value, isFalse);
    expect(controller.isLoading.value, isFalse);
  });

  testWidgets('RES-102 removing a countdown cancels its timer', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PickupCountdown(
          pickupStart: DateTime.now().add(const Duration(minutes: 5)),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Opens in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('RES-103 closed details stop watching cart changes',
      (tester) async {
    final repo = _DealRepo();
    final cart = _cart();
    final analytics = AnalyticsService();
    final first = Get.put(
      DealDetailsController(
        dealRepo: repo,
        cartService: cart,
        analytics: analytics,
        dealId: 1,
        source: 'home',
        initialDeal: _deal(1),
      ),
      tag: 'first',
    );
    final second = Get.put(
      DealDetailsController(
        dealRepo: repo,
        cartService: cart,
        analytics: analytics,
        dealId: 2,
        source: 'home',
        initialDeal: _deal(2),
      ),
      tag: 'second',
    );
    final availability = Completer<DealModel>();
    repo.details = (_) => availability.future;
    Get.delete<DealDetailsController>(tag: 'first');
    cart.add(_deal(2));
    await tester.pump();
    expect(repo.requestedIds, [2]);
    expect(first.quantityLeft, 3);
    Get.delete<DealDetailsController>(tag: 'second');
    availability.complete(_deal(2, quantity: 1));
    await tester.pump();
    expect(second.quantityLeft, 3);
    cart.onClose();
  });

  testWidgets('RES-104 refresh invalidates an in-flight page', (tester) async {
    final repo = _DealRepo();
    final controller = Get.put(HomeController(dealRepo: repo));
    repo.pages[1]!.first.complete(_page(1, [1]));
    await tester.pump();

    final oldLoad = controller.loadMore();
    final refresh = controller.refreshDeals();
    await controller.loadMore();
    expect(repo.pages[2], hasLength(1));
    repo.pages[1]!.last.complete(_page(1, [1]));
    await refresh;

    final newLoad = controller.loadMore();
    repo.pages[2]!.last.complete(_page(2, [2]));
    await newLoad;
    repo.pages[2]!.first.complete(_page(2, [2]));
    await oldLoad;
    expect(controller.deals.map((deal) => deal.id), [1, 2]);
    final third = controller.loadMore();
    repo.pages[3]!.single.complete(_page(3, [3]));
    await third;
    expect(controller.hasMore, isFalse);
    expect(controller.deals.map((deal) => deal.id), [1, 2, 3]);
    await tester.pump();
  });

  testWidgets('RES-105 feed builds lazily and scroll preserves visible cards',
      (tester) async {
    Get.put(AnalyticsService());
    final repo = _DealRepo();
    final controller = Get.put(HomeController(dealRepo: repo));
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    repo.pages[1]!.first.complete(_page(1, List.generate(100, (i) => i)));
    await tester.pump();
    await tester.pump();

    final cards = find.byType(DealCard);
    expect(cards.evaluate().length, inInclusiveRange(1, 10));
    final firstCard = tester.widget<DealCard>(cards.first);
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage).first,
    );
    expect(image.memCacheWidth, isNotNull);
    controller.scrollController.jumpTo(8);
    await tester.pump();
    expect(tester.widget<DealCard>(cards.first), same(firstCard));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('RES-106 formats and compares full calendar dates in Bangkok', () {
    final window = _deal(1).pickupWindow;
    expect(window.label, '06:00 – 09:30');
    expect(window.startsOnMarketDate(DateTime.utc(2026, 1, 31, 18)), isTrue);
    expect(window.startsOnMarketDate(DateTime.utc(2026, 2, 1, 18)), isFalse);
    expect(window.startsOnMarketDate(DateTime.utc(2026, 3, 1, 4)), isFalse);
    expect(window.startsOnMarketDate(DateTime.utc(2027, 2, 1, 4)), isFalse);

    final overnight = PickupWindowModel(
      start: DateTime.utc(2026, 12, 31, 15),
      end: DateTime.utc(2026, 12, 31, 18),
    );
    expect(overnight.label, '22:00 – 01:00');
    expect(
        overnight.startsOnMarketDate(DateTime.utc(2026, 12, 31, 17)), isFalse);
  });

  test('RES-107 deep links load by ID and retry a failed lookup', () async {
    final link = Uri.parse('rescu://open/deal?id=42&source=push');
    final route = Uri.parse(Routes.dealDeepLink(link)!);
    expect(route.path, '/deal');
    final repo = _DealRepo();
    final analytics = AnalyticsService();
    final controller = DealDetailsController(
      dealRepo: repo,
      cartService: _cart(),
      analytics: analytics,
      dealId: int.tryParse(route.queryParameters['id']!),
      source: route.queryParameters['source']!,
    );
    repo.details = (_) async => throw StateError('temporary error');
    await controller.load();
    expect(controller.deal, isNull);
    expect(controller.isLoading.value, isFalse);
    repo.details = (id) async => _deal(id);
    await controller.load();
    expect(repo.requestedIds, [42, 42]);
    expect(controller.deal?.id, 42);
    expect(controller.quantityLeft, 3);
    expect(
        analytics.events.single.properties, {'deal_id': 42, 'source': 'push'});
    expect(Routes.dealDeepLink(Uri.parse('rescu://other/deal?id=42')), isNull);
    controller.onClose();
  });

  testWidgets('RES-107 a cold platform link opens a usable details screen',
      (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.defaultRouteNameTestValue =
        'rescu://open/deal?id=42&source=push';
    addTearDown(dispatcher.clearDefaultRouteNameTestValue);
    final repo = _DealRepo();
    Get.put<DealRepo>(repo);
    final cart = Get.put(_cart());
    final analytics = Get.put(AnalyticsService());
    await tester.pumpWidget(const RescuApp());
    await tester.pump();
    expect(repo.requestedIds, [42]);
    expect(find.text('Deal 42'), findsOneWidget);
    expect(analytics.events.last.properties['source'], 'push');
    await tester.tap(find.text('Add to bag'));
    await tester.pump();
    expect(cart.items.single.deal.id, 42);
    await tester.pump(const Duration(seconds: 3));

    await tester.binding.handlePushRoute('/deal?id=43&source=push');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Deal 43'), findsOneWidget);
    expect(repo.requestedIds.last, 43);
    Get.back<void>();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Deal 42'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    cart.onClose();
  });
}
