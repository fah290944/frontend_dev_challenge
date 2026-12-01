import 'dart:async';

import 'package:get/get.dart';

import '../util/log_service.dart';

class AnalyticsEvent {
  final String name;
  final Map<String, dynamic> properties;
  final DateTime at;

  AnalyticsEvent(this.name, this.properties) : at = DateTime.now();

  Map<String, dynamic> toJson() => {
        'name': name,
        'properties': properties,
        'at': at.toIso8601String(),
      };
}

/// In-memory analytics sink. Events are visible on the debug screen
/// (overflow menu on Home -> "Analytics debug") and in the console.
class AnalyticsService extends GetxService {
  AnalyticsService({
    Future<void> Function(List<Map<String, dynamic>>)? sendBatch,
  }) : _sendBatch = sendBatch;

  static const _batchSize = 10;
  static const _batchWindow = Duration(seconds: 15);
  final Future<void> Function(List<Map<String, dynamic>>)? _sendBatch;
  final events = <AnalyticsEvent>[].obs;
  final _seenDeals = <int>{};
  List<AnalyticsEvent> _pending = [];
  List<AnalyticsEvent>? _failedBatch;
  Timer? _deadline;
  Timer? _retry;
  bool _ready = false;
  bool _sending = false;

  bool hasDealImpression(int dealId) => _seenDeals.contains(dealId);

  void logEvent(String name, [Map<String, dynamic> properties = const {}]) {
    _record(AnalyticsEvent(name, properties));
  }

  void trackDealImpression({
    required int dealId,
    required String source,
    required int position,
  }) {
    if (isClosed || !_seenDeals.add(dealId)) return;
    final event = AnalyticsEvent('deal_impression', {
      'deal_id': dealId,
      'source': source,
      'position': position,
    });
    _record(event);
    if (_sendBatch == null) return;
    _pending.add(event);
    if (_ready) return;
    _deadline ??= Timer(_batchWindow, _markReady);
    if (_pending.length >= _batchSize) _markReady();
  }

  void _record(AnalyticsEvent event) {
    events.add(event);
    LogService.log('analytics: ${event.name} ${event.properties}');
  }

  void _markReady() {
    _deadline?.cancel();
    _deadline = null;
    _ready = true;
    _flush();
  }

  Future<void> _flush() async {
    if (_sending || _retry != null || isClosed) return;
    final failed = _failedBatch;
    if (failed == null && !_ready) return;
    final batch = failed ?? _pending;
    if (failed == null) {
      _pending = [];
      _ready = false;
    }
    _sending = true;
    try {
      await _sendBatch!(batch.map((event) => event.toJson()).toList());
      _failedBatch = null;
    } catch (error) {
      LogService.error('sending impression batch failed', error);
      if (!isClosed) {
        _failedBatch = batch;
        _retry = Timer(_batchWindow, () {
          _retry = null;
          _flush();
        });
      }
    } finally {
      _sending = false;
    }
    if (_ready && _retry == null) _flush();
  }

  @override
  void onClose() {
    _deadline?.cancel();
    _retry?.cancel();
    super.onClose();
  }
}
