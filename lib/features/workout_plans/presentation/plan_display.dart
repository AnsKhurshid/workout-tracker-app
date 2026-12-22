import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../models/weight_unit.dart';
import '../../profile/presentation/profile_providers.dart';

/// The signed-in user's weight unit for showing and entering weights.
final displayWeightUnitProvider = Provider.autoDispose<WeightUnit>(
  (ref) => ref.watch(currentProfileProvider).value?.weightUnit ?? WeightUnit.kg,
);

/// The user's default rest time, used when an exercise is added to a plan.
final defaultRestSecondsProvider = Provider.autoDispose<int>(
  (ref) =>
      ref.watch(currentProfileProvider).value?.defaultRestSeconds ??
      AppConstants.defaultRestSeconds,
);
