import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../service/analytics_service.dart';

enum DealImpressionSource { homeFeed, flashRail, search }

class DealImpression extends StatefulWidget {
  final int dealId;
  final DealImpressionSource source;
  final int position;
  final Widget child;

  const DealImpression({
    super.key,
    required this.dealId,
    required this.source,
    required this.position,
    required this.child,
  });

  @override
  State<DealImpression> createState() => _DealImpressionState();
}

class _DealImpressionState extends State<DealImpression>
    with WidgetsBindingObserver {
  final _detectorKey = UniqueKey();
  late final AnalyticsService _analytics;
  Timer? _dwell;
  bool _visibleEnough = false;
  bool _routeIsCurrent = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _analytics = Get.find<AnalyticsService>();
    final binding = WidgetsBinding.instance;
    final lifecycle = binding.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    binding.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _updateDwell();
  }

  @override
  void didUpdateWidget(covariant DealImpression oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dealId != widget.dealId ||
        oldWidget.source != widget.source) {
      _cancelDwell();
      _updateDwell();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateDwell();
  }

  bool get _canTrack =>
      _visibleEnough &&
      _routeIsCurrent &&
      _foreground &&
      !_analytics.hasDealImpression(widget.dealId);

  void _onVisibilityChanged(VisibilityInfo info) {
    _visibleEnough = info.visibleFraction >= 0.5;
    _updateDwell();
  }

  void _updateDwell() {
    if (!_canTrack) {
      _cancelDwell();
      return;
    }
    _dwell ??= Timer(const Duration(seconds: 1), _recordImpression);
  }

  void _recordImpression() {
    _dwell = null;
    if (!_canTrack) return;
    _analytics.trackDealImpression(
      dealId: widget.dealId,
      source: switch (widget.source) {
        DealImpressionSource.homeFeed => 'home_feed',
        DealImpressionSource.flashRail => 'flash_rail',
        DealImpressionSource.search => 'search',
      },
      position: widget.position,
    );
    // Keep the card mounted while disabling visibility work for this copy.
    setState(() {});
  }

  void _cancelDwell() {
    _dwell?.cancel();
    _dwell = null;
  }

  @override
  void dispose() {
    _cancelDwell();
    WidgetsBinding.instance.removeObserver(this);
    VisibilityDetectorController.instance.forget(_detectorKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
        key: _detectorKey,
        onVisibilityChanged: _analytics.hasDealImpression(widget.dealId)
            ? null
            : _onVisibilityChanged,
        child: widget.child,
      );
}
