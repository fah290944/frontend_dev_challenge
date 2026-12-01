import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';

import '../../model/deal_model.dart';
import '../../repository/deal_repo.dart';
import '../../util/log_service.dart';

class HomeController extends GetxController {
  final DealRepo dealRepo;

  HomeController({required this.dealRepo});

  final deals = <DealModel>[].obs;
  final flashDeals = <DealModel>[].obs;
  final isLoading = true.obs;
  final todayOnly = false.obs;
  final showAppBarShadow = false.obs;
  final showScrollToTop = false.obs;

  final scrollController = ScrollController();
  final refreshController = RefreshController();

  int _page = 1;
  int _totalPages = 1;
  int _generation = 0;
  bool _refreshing = false;
  bool _isFetchingMore = false;

  bool get hasMore => _page < _totalPages;

  List<DealModel> get visibleDeals => todayOnly.value
      ? deals.where((d) => d.pickupWindow.isToday).toList()
      : deals.toList();

  @override
  void onInit() {
    super.onInit();
    scrollController.addListener(_onScroll);
    _initialLoad();
  }

  void _onScroll() {
    final offset = scrollController.offset;
    showAppBarShadow.value = offset > 4;
    showScrollToTop.value = offset > 800;
  }

  Future<void> _initialLoad() async {
    isLoading.value = true;
    try {
      await Future.wait([refreshDeals(), _loadFlashDeals()]);
    } catch (e) {
      LogService.error('initial load failed', e);
    }
    if (!isClosed) isLoading.value = false;
  }

  Future<void> _loadFlashDeals() async {
    final fresh = await dealRepo.fetchFlashDeals();
    if (!isClosed) flashDeals.assignAll(fresh);
  }

  Future<void> refreshDeals() async {
    if (_refreshing || isClosed) return;
    _refreshing = true;
    _generation++;
    _isFetchingMore = false;
    try {
      final res = await dealRepo.fetchDeals(page: 1);
      if (isClosed) return;
      _page = res.page;
      _totalPages = res.totalPages;
      deals.assignAll(res.items);
      refreshController.refreshCompleted();
      refreshController.loadComplete();
    } catch (e) {
      LogService.error('refresh failed', e);
      if (!isClosed) {
        refreshController.refreshFailed();
        refreshController.loadComplete();
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> loadMore() async {
    if (_refreshing || _isFetchingMore || isClosed) return;
    if (!hasMore) {
      refreshController.loadNoData();
      return;
    }
    _isFetchingMore = true;
    final generation = _generation;
    try {
      final res = await dealRepo.fetchDeals(page: _page + 1);
      if (isClosed || generation != _generation) return;
      _page = res.page;
      _totalPages = res.totalPages;
      deals.addAll(res.items);
      refreshController.loadComplete();
    } catch (e) {
      LogService.error('loadMore failed', e);
      if (!isClosed && generation == _generation) {
        refreshController.loadFailed();
      }
    } finally {
      if (generation == _generation) _isFetchingMore = false;
    }
  }

  void scrollToTop() {
    scrollController.animateTo(0,
        duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
  }

  @override
  void onClose() {
    scrollController.dispose();
    refreshController.dispose();
    super.onClose();
  }
}
