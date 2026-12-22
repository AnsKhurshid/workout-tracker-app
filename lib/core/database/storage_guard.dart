import '../errors/app_failure.dart';
import '../errors/domain_exception.dart';
import '../logging/app_logger.dart';

/// Runs a local database operation, turning unexpected errors into a
/// [StorageFailure] (logged) and letting [AppFailure]s such as validation
/// errors through unchanged.
Future<T> guardStorage<T>(AppLogger logger, String operation, Future<T> Function() body) async {
  try {
    return await body();
  } on AppFailure {
    rethrow;
  } on DomainException {
    rethrow;
  } catch (e, st) {
    logger.error('Storage error: $operation', e, st);
    throw StorageFailure(debugMessage: '$operation: $e', cause: e);
  }
}
