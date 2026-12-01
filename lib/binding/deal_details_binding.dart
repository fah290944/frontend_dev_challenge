import 'package:get/get.dart';

import '../feature/deal/deal_details_controller.dart';
import '../feature/deal/deal_details_screen.dart';
import '../model/deal_model.dart';

/// Gives each details route its own controller, even when a link opens over
/// another details page.
class DealDetailsRouteScope extends GetMiddleware {
  int _nextTag = 0;

  @override
  GetPage? onPageCalled(GetPage? page) {
    if (page == null) return null;
    final tag = 'deal-details-${_nextTag++}';
    return page.copy(
      binding: DealDetailsBinding(tag, page.parameters ?? const {}),
      page: () => DealDetailsScreen(tag: tag),
    );
  }
}

class DealDetailsBinding extends Bindings {
  final String tag;
  final Map<String, String> parameters;

  DealDetailsBinding(this.tag, this.parameters);

  @override
  void dependencies() {
    final arguments = Get.arguments;
    final initialDeal = arguments is DealModel ? arguments : null;
    final id = parameters['id'];
    Get.lazyPut(
      () => DealDetailsController(
        dealRepo: Get.find(),
        cartService: Get.find(),
        analytics: Get.find(),
        dealId: id == null ? initialDeal?.id : int.tryParse(id),
        source: parameters['source'] ?? 'unknown',
        initialDeal: initialDeal,
      ),
      tag: tag,
    );
  }
}
