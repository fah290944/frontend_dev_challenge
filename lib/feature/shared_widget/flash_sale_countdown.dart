import 'dart:async';

import 'package:flutter/material.dart';

/// Mounted countdowns share one timer. With no listeners, there is no timer.
class FlashSaleClock extends ChangeNotifier {
  FlashSaleClock({DateTime Function()? now}) : now = now ?? DateTime.now;

  static final shared = FlashSaleClock();
  final DateTime Function() now;
  Timer? _timer;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        notifyListeners();
        // ChangeNotifier finalizes removals made during callbacks afterward.
        _stopIfIdle();
      },
    );
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _stopIfIdle();
  }

  void _stopIfIdle() {
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

String flashSaleLabel(Duration remaining) {
  if (remaining <= Duration.zero) return 'Expired';
  final seconds = (remaining.inMicroseconds + 999999) ~/ 1000000;
  String twoDigits(int value) => value.toString().padLeft(2, '0');
  final minutesAndSeconds =
      '${twoDigits(seconds ~/ 60 % 60)}:${twoDigits(seconds % 60)}';
  return seconds >= 3600
      ? '${twoDigits(seconds ~/ 3600)}:$minutesAndSeconds'
      : minutesAndSeconds;
}

class DeadlineCountdown extends StatelessWidget {
  final DateTime endsAt;
  final TextStyle? style;
  final FlashSaleClock? clock;
  final String subject;
  final String prefix;

  const DeadlineCountdown({
    super.key,
    required this.endsAt,
    this.style,
    this.clock,
    this.subject = 'Flash sale',
    this.prefix = '',
  });

  @override
  Widget build(BuildContext context) => _FlashSaleStatus(
        endsAt: endsAt,
        clock: clock,
        rebuildEachTick: true,
        builder: (context, remaining) {
          final expired = remaining <= Duration.zero;
          final label = flashSaleLabel(remaining);
          return Text(
            expired ? label : '$prefix$label',
            style: style,
            semanticsLabel:
                expired ? '$subject expired' : '$subject ends in $label',
          );
        },
      );
}

/// Changes action availability once, when the sale expires.
class FlashSaleAvailability extends StatelessWidget {
  final DateTime? endsAt;
  final Widget Function(BuildContext context, bool expired) builder;
  final FlashSaleClock? clock;

  const FlashSaleAvailability({
    super.key,
    required this.endsAt,
    required this.builder,
    this.clock,
  });

  @override
  Widget build(BuildContext context) {
    final deadline = endsAt;
    if (deadline == null) return builder(context, false);
    return _FlashSaleStatus(
      endsAt: deadline,
      clock: clock,
      rebuildEachTick: false,
      builder: (context, remaining) =>
          builder(context, remaining <= Duration.zero),
    );
  }
}

class _FlashSaleStatus extends StatefulWidget {
  final DateTime endsAt;
  final FlashSaleClock? clock;
  final bool rebuildEachTick;
  final Widget Function(BuildContext context, Duration remaining) builder;

  const _FlashSaleStatus({
    required this.endsAt,
    required this.clock,
    required this.rebuildEachTick,
    required this.builder,
  });

  @override
  State<_FlashSaleStatus> createState() => _FlashSaleStatusState();
}

class _FlashSaleStatusState extends State<_FlashSaleStatus> {
  FlashSaleClock get _clock => widget.clock ?? FlashSaleClock.shared;
  FlashSaleClock? _subscribedClock;
  late Duration _remaining;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant _FlashSaleStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.endsAt != widget.endsAt || oldWidget.clock != widget.clock) {
      _unsubscribe();
      _subscribe();
    }
  }

  void _subscribe() {
    _remaining = widget.endsAt.difference(_clock.now());
    if (_remaining > Duration.zero) {
      _subscribedClock = _clock;
      _clock.addListener(_tick);
    }
  }

  void _unsubscribe() {
    _subscribedClock?.removeListener(_tick);
    _subscribedClock = null;
  }

  void _tick() {
    final remaining = widget.endsAt.difference(_clock.now());
    if (remaining <= Duration.zero) _unsubscribe();
    if (widget.rebuildEachTick || remaining <= Duration.zero) {
      setState(() => _remaining = remaining);
    }
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _remaining);
}
