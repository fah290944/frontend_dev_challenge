import 'package:get/get.dart';

import '../../model/deal_model.dart';
import '../../repository/deal_repo.dart';
import '../../service/analytics_service.dart';
import '../../service/cart_service.dart';
import '../../util/log_service.dart';

class DealDetailsController extends GetxController {
  final DealRepo dealRepo;
  final CartService cartService;
  final AnalyticsService analytics;
  final int? dealId;
  final String source;
  final DealModel? initialDeal;

  DealDetailsController({
    required this.dealRepo,
    required this.cartService,
    required this.analytics,
    required this.dealId,
    required this.source,
    this.initialDeal,
  });

  final _deal = Rxn<DealModel>();
  DealModel? get deal => _deal.value;
  final isLoading = false.obs;
  final _quantityLeft = RxnInt();
  int? get quantityLeft => _quantityLeft.value;
  Worker? _cartWorker;
  int _availabilityRequest = 0;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    final id = dealId;
    if (id == null || deal != null || isLoading.value || isClosed) return;
    isLoading.value = true;
    try {
      final loaded =
          initialDeal?.id == id ? initialDeal! : await dealRepo.fetchById(id);
      if (isClosed) return;
      _quantityLeft.value = loaded.quantityLeft;
      _deal.value = loaded;
      _trackDeal(loaded);
    } catch (e) {
      LogService.error('loading deal $id failed', e);
    } finally {
      if (!isClosed) isLoading.value = false;
    }
  }

  void _trackDeal(DealModel loaded) {
    analytics.logEvent('deal_details_view', {
      'deal_id': loaded.id,
      'source': source,
    });
    _cartWorker = ever(cartService.itemCount, (_) {
      if (!isClosed) _recheckAvailability(loaded.id);
    });
  }

  Future<void> _recheckAvailability(int id) async {
    final request = ++_availabilityRequest;
    try {
      final fresh = await dealRepo.fetchById(id);
      if (!isClosed && request == _availabilityRequest) {
        _quantityLeft.value = fresh.quantityLeft;
      }
    } catch (e) {
      LogService.error('checking availability for deal $id failed', e);
    }
  }

  @override
  void onClose() {
    _cartWorker?.dispose();
    super.onClose();
  }

  void addToCart() {
    final deal = this.deal;
    if (deal == null) return;
    cartService.add(deal);
    Get.snackbar(
      'Added to bag',
      '${deal.name} — pick up ${deal.pickupWindow.label}',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 2),
    );
  }
}
