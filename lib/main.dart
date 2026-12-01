import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'app_config.dart';
import 'repository/deal_repo.dart';
import 'repository/order_repo.dart';
import 'repository/store_repo.dart';
import 'routes/routes.dart';
import 'service/analytics_service.dart';
import 'service/cart_service.dart';
import 'service/fake_api_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initDependencies();
  runApp(const RescuApp());
}

Future<void> initDependencies() async {
  final api =
      await Get.putAsync(() => FakeApiService().init(), permanent: true);
  VisibilityDetectorController.instance.updateInterval = Duration.zero;
  Get.put(AnalyticsService(sendBatch: api.sendAnalyticsBatch), permanent: true);
  final orderRepo = Get.put(OrderRepo(api: api), permanent: true);
  Get.put(
    CartService(
      orderRepo: orderRepo,
      onReservationNotice: (message) => Get.snackbar(
        'Stock hold',
        message,
        snackPosition: SnackPosition.BOTTOM,
      ),
      onFlashDealsExpired: (deals) {
        final message = deals.length == 1
            ? '${deals.single.name} was removed from your bag.'
            : '${deals.length} expired deals were removed from your bag.';
        Get.snackbar(
          'Flash sale expired',
          message,
          snackPosition: SnackPosition.BOTTOM,
        );
      },
    ),
    permanent: true,
  );
  Get.lazyPut(() => DealRepo(api: Get.find()), fenix: true);
  Get.lazyPut(() => StoreRepo(api: Get.find()), fenix: true);
}

class RescuApp extends StatelessWidget {
  const RescuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppConfig.theme,
      initialRoute: Routes.home,
      getPages: Routes.pages,
    );
  }
}
