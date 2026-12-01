import 'package:get/get.dart';

import '../../repository/order_repo.dart';
import '../../service/api_exception.dart';
import '../../service/cart_service.dart';
import '../../util/log_service.dart';

class CartController extends GetxController {
  final CartService cartService;
  final OrderRepo orderRepo;

  CartController({required this.cartService, required this.orderRepo});

  Future<void> checkout() async {
    final snapshot = cartService.beginCheckout();
    if (snapshot == null) return;
    var discardSubmittedHolds = false;
    try {
      final order = await orderRepo.checkout(snapshot);
      discardSubmittedHolds = true;
      Get.snackbar(
        'Order confirmed',
        'Order #${order.id} — pick up soon!',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      LogService.error('checkout failed', e);
      discardSubmittedHolds = e is ApiException && e.statusCode == 410;
      final message = discardSubmittedHolds
          ? 'A stock hold expired. Add your items again to place a new order.'
          : e is ApiException
              ? e.message
              : 'We could not place your order. Please try again.';
      Get.snackbar(
        'Checkout failed',
        message,
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      cartService.endCheckout(discardSubmittedHolds: discardSubmittedHolds);
    }
  }
}
