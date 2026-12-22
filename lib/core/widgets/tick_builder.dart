import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// Rebuilds once per second with a value computed from the current time,
/// but only when that value changes (so a frozen clock in tests, or a paused
/// timer, causes no rebuilds). Used for elapsed time and the rest timer.
class TickBuilder<T> extends ConsumerStatefulWidget {
  const TickBuilder({super.key, required this.compute, required this.builder});

  final T Function(DateTime now) compute;
  final Widget Function(BuildContext context, T value) builder;

  @override
  ConsumerState<TickBuilder<T>> createState() => _TickBuilderState<T>();
}

class _TickBuilderState<T> extends ConsumerState<TickBuilder<T>> {
  Timer? _timer;
  late T _value;

  T _compute() => widget.compute(ref.read(clockProvider).nowUtc());

  @override
  void initState() {
    super.initState();
    _value = _compute();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = _compute();
      if (next != _value) setState(() => _value = next);
    });
  }

  @override
  void didUpdateWidget(covariant TickBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _value = _compute();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
