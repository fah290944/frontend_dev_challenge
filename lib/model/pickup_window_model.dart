import 'package:intl/intl.dart';

/// A store's pickup window. The API sends instants as ISO-8601 UTC strings.
class PickupWindowModel {
  // The market uses Bangkok time (UTC+07:00 year-round).
  static const _marketOffset = Duration(hours: 7);

  final DateTime start;
  final DateTime end;

  const PickupWindowModel({required this.start, required this.end});

  factory PickupWindowModel.fromJson(Map<String, dynamic> json) {
    return PickupWindowModel(
      start: DateTime.parse(json['start'] as String? ?? ''),
      end: DateTime.parse(json['end'] as String? ?? ''),
    );
  }

  /// Human readable label, e.g. "17:30 – 21:00".
  String get label => '${DateFormat('HH:mm').format(_marketTime(start))} – '
      '${DateFormat('HH:mm').format(_marketTime(end))}';

  /// Whether pickup starts today.
  bool get isToday => startsOnMarketDate(DateTime.now());

  bool startsOnMarketDate(DateTime instant) {
    final pickup = _marketTime(start);
    final day = _marketTime(instant);
    return pickup.year == day.year &&
        pickup.month == day.month &&
        pickup.day == day.day;
  }

  static DateTime _marketTime(DateTime instant) =>
      instant.toUtc().add(_marketOffset);

  /// Whether the store is currently accepting pickups.
  bool get isOpenNow {
    final now = DateTime.now();
    return !now.isBefore(start) && now.isBefore(end);
  }

  Duration get untilStart => start.difference(DateTime.now());
}
