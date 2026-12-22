import 'dart:async';

import 'package:drift/drift.dart';

/// Emits [load]'s result now and again whenever any of [tables] changes.
///
/// For screens that combine several tables (a plan with its exercises and
/// sets) where one Drift query would be awkward. Updates that arrive while a
/// load is running are coalesced into one more load, so the last emission
/// always reflects the latest data.
Stream<T> watchQuery<T>(
  DatabaseConnectionUser db,
  Iterable<TableInfo<Table, Object?>> tables,
  Future<T> Function() load,
) {
  late final StreamController<T> controller;
  StreamSubscription<Object?>? subscription;
  var running = false;
  var dirty = false;

  Future<void> run() async {
    if (running) {
      dirty = true;
      return;
    }
    running = true;
    do {
      dirty = false;
      try {
        final value = await load();
        if (!controller.isClosed) controller.add(value);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    } while (dirty && !controller.isClosed);
    running = false;
  }

  controller = StreamController<T>(
    onListen: () {
      subscription = db
          .tableUpdates(TableUpdateQuery.onAllTables(tables))
          .listen((_) => unawaited(run()));
      unawaited(run());
    },
    onCancel: () async {
      await subscription?.cancel();
      await controller.close();
    },
  );
  return controller.stream;
}
