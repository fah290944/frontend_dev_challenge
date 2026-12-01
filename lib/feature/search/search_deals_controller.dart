import 'package:get/get.dart';

import '../../model/deal_model.dart';
import '../../repository/deal_repo.dart';
import '../../util/log_service.dart';

class SearchDealsController extends GetxController {
  final DealRepo dealRepo;

  SearchDealsController({required this.dealRepo});

  final results = <DealModel>[].obs;
  final isLoading = false.obs;
  final hasSearched = false.obs;

  int _request = 0;

  Future<void> onQueryChanged(String query) async {
    final request = ++_request;
    if (query.trim().isEmpty) {
      results.clear();
      hasSearched.value = false;
      isLoading.value = false;
      return;
    }
    isLoading.value = true;
    hasSearched.value = true;
    try {
      final found = await dealRepo.search(query);
      if (!isClosed && request == _request) results.assignAll(found);
    } catch (e) {
      LogService.error('search failed', e);
    } finally {
      if (!isClosed && request == _request) isLoading.value = false;
    }
  }
}
