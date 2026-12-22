/// Outcome of a user action: a value on success, or a message that is safe
/// to show on screen.
sealed class ActionResult<T> {
  const ActionResult();

  bool get isSuccess => this is ActionSuccess<T>;

  /// The user-facing error, or null on success.
  String? get error => switch (this) {
    ActionSuccess<T>() => null,
    ActionError<T>(:final message) => message,
  };
}

final class ActionSuccess<T> extends ActionResult<T> {
  const ActionSuccess(this.value);

  final T value;
}

final class ActionError<T> extends ActionResult<T> {
  const ActionError(this.message);

  final String message;
}
