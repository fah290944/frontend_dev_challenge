import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:rescu/feature/analytics_debug/analytics_debug_screen.dart';
import 'package:rescu/feature/shared_widget/deal_impression.dart';
import 'package:rescu/service/analytics_service.dart';
import 'package:visibility_detector/visibility_detector.dart';

void _track(AnalyticsService service, int id) {
  service.trackDealImpression(dealId: id, source: 'home_feed', position: id);
}

void main() {
  test('an impression is recorded once across sources for each app session',
      () {
    final analytics = AnalyticsService();
    _track(analytics, 4);
    analytics.trackDealImpression(dealId: 4, source: 'search', position: 0);
    expect(analytics.events.single.properties, {
      'deal_id': 4,
      'source': 'home_feed',
      'position': 4,
    });
    final nextSession = AnalyticsService();
    _track(nextSession, 4);
    expect(nextSession.events.single.name, 'deal_impression');
  });

  testWidgets('10 impressions send immediately as one batch', (tester) async {
    final batches = <List<Map<String, dynamic>>>[];
    final analytics = AnalyticsService(sendBatch: (batch) async {
      batches.add(batch);
    });
    for (var id = 0; id < 9; id++) {
      _track(analytics, id);
    }
    await tester.pump(const Duration(seconds: 2));
    expect(batches, isEmpty);
    _track(analytics, 9);
    expect(batches.single, hasLength(10));
    expect(batches.single.first['name'], 'deal_impression');
    await tester.pump(const Duration(seconds: 15));
    expect(batches, hasLength(1));
    analytics.onClose();
  });

  testWidgets('the first unsent event sets the 15-second deadline',
      (tester) async {
    final batches = <List<Map<String, dynamic>>>[];
    final analytics = AnalyticsService(sendBatch: (batch) async {
      batches.add(batch);
    });
    _track(analytics, 1);
    await tester.pump(const Duration(seconds: 14));
    _track(analytics, 2);
    expect(batches, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(batches.single, hasLength(2));
    analytics.onClose();
  });

  testWidgets('in-flight batches preserve deadlines and retry after failure',
      (tester) async {
    final attempts = <List<Map<String, dynamic>>>[];
    final first = Completer<void>();
    final analytics = AnalyticsService(sendBatch: (batch) async {
      attempts.add(batch);
      if (attempts.length == 1) await first.future;
    });
    for (var id = 0; id < 10; id++) {
      _track(analytics, id);
    }
    _track(analytics, 10);
    await tester.pump(const Duration(seconds: 15));
    expect(attempts, hasLength(1));
    _track(analytics, 11);
    first.completeError(StateError('temporary transport failure'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(attempts.map((batch) => batch.length), [10, 10, 2]);
    expect(attempts[1], attempts[0]);
    await tester.pump(const Duration(seconds: 15));
    expect(attempts, hasLength(3));
    expect(analytics.events, hasLength(12));
    analytics.onClose();
  });

  testWidgets('half-visible dwell must be continuous and appears in debug',
      (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final previousInterval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = previousInterval);
    addTearDown(() => Get.reset());
    final analytics = Get.put(AnalyticsService());
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: 200,
            width: 200,
            child: ListView(
              controller: scroll,
              children: const [
                DealImpression(
                  dealId: 42,
                  source: DealImpressionSource.flashRail,
                  position: 3,
                  child: SizedBox(height: 100),
                ),
                SizedBox(height: 400),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    scroll.jumpTo(51);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(analytics.events, isEmpty);

    scroll.jumpTo(50);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 999));
    expect(analytics.events, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(analytics.events.single.properties, {
      'deal_id': 42,
      'source': 'flash_rail',
      'position': 3,
    });

    unawaited(navigator.currentState!.push<void>(
      MaterialPageRoute<void>(builder: (_) => const AnalyticsDebugScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('deal_impression'), findsOneWidget);
    expect(find.textContaining('flash_rail'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('covering the route resets a pending impression', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final previousInterval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = previousInterval);
    addTearDown(() => Get.reset());
    final analytics = Get.put(AnalyticsService());
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      home: const Center(
        child: DealImpression(
          dealId: 17,
          source: DealImpressionSource.search,
          position: 1,
          child: SizedBox(width: 100, height: 100),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    unawaited(navigator.currentState!.push<void>(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => const SizedBox.shrink(),
    )));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(analytics.events, isEmpty);

    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 999));
    expect(analytics.events, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(analytics.events.single.properties['source'], 'search');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
