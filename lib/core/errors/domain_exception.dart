/// A business-rule outcome that callers handle themselves (e.g. "a workout
/// is already in progress"). Storage error wrapping lets it through unchanged.
abstract interface class DomainException implements Exception {}
